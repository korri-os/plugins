//! The engine's game-process check across PID namespaces (spike v7,
//! FINDINGS.md section 10): the host exports `kill`, and the session's cgroup
//! translates the game unit's pids to this namespace.
use std::{
    ffi::{c_int, c_long},
    sync::Mutex,
};

unsafe extern "C" {
    fn syscall(number: c_long, ...) -> c_long;
}
#[cfg(target_arch = "aarch64")]
const SYS_KILL: c_long = 129;
#[cfg(target_arch = "x86_64")]
const SYS_KILL: c_long = 62;

// v7, host outside the game unit: the game runs in the game unit's PID
// namespace (PrivatePIDs=yes); the host runs in the user manager's. The engine
// checks each game process it tracks with kill(pid, 0) and then waitid
// (0x18c8ce0, called from 0xc67924, which logs "no longer tracking PID"), using
// the pid the game reported over IPC. Without help that pid names no process
// here, the engine drops the game at once and the game stops with "stalled
// cross-thread pipe (pipe is disconnected)". The build exports `kill` from this
// executable (build.rs), so the engine's kill@plt binds to the function below,
// which first translates a pid of the session to this PID namespace.
// The session is the game unit's cgroup: its cgroup.procs lists the unit's
// processes with pids of this namespace, and each /proc/PID/status NSpid line
// ends with the pid inside the unit. Both files are world-readable; the host's
// bwrap user namespace cannot read another process's /proc/PID/ns links.
//
// Nested Korri (ADR 0100) starts the host unit with PrivatePIDs=yes too, so
// the host and the game sit in two sibling PID namespaces: no game process
// is visible here, cgroup.procs lists each of them as 0, and no translation
// is possible. The engine then dropped the game a moment after it started
// and the game quit with that pipe error (asama, 2026-12-14). There the
// session lock is the game's liveness: while the game unit holds it, a
// kill(pid, 0) the host cannot translate and that names no process here
// answers "alive". Once the lock is free the session cgroup is cleared and
// kill is the plain system call again.
/// The cgroup of the session lock's holder (the game unit), while held.
/// The engine's threads call `kill`; the main loop sets this at each probe.
pub(crate) static SESSION_CGROUP: Mutex<Option<String>> = Mutex::new(None);
/// Translations made: (session pid, host pid), first use order, for the JSON report.
pub(crate) static SESSION_PIDS: Mutex<Vec<(i32, i32)>> = Mutex::new(Vec::new());
#[no_mangle]
pub extern "C" fn kill(pid: c_int, sig: c_int) -> c_int {
    let cgroup = SESSION_CGROUP.lock().ok().and_then(|c| c.clone());
    let translated = cgroup.as_deref().and_then(|c| session_pid(c, pid));
    let target = match translated {
        Some(host_pid) => {
            if let Ok(mut seen) = SESSION_PIDS.lock() {
                if !seen.contains(&(pid, host_pid)) {
                    seen.push((pid, host_pid));
                }
            }
            host_pid
        }
        None => pid,
    };
    // SAFETY: the kill system call with plain integer arguments; errno is set
    // by the libc syscall wrapper as kill(2) would set it.
    let result = unsafe { syscall(SYS_KILL, target as c_long, sig as c_long) as c_int };
    let no_such_process =
        result != 0 && std::io::Error::last_os_error().raw_os_error() == Some(ESRCH);
    if assume_alive(translated, no_such_process, sig, pid)
        && cgroup.as_deref().is_some_and(session_hidden)
    {
        if let Ok(mut assumed) = SESSION_ASSUMED.lock() {
            if !assumed.contains(&pid) {
                assumed.push(pid);
            }
        }
        return 0;
    }
    result
}
/// Only the liveness probe (signal 0) of a pid no process here has, that the
/// session did not translate; the caller then checks that the session is hidden.
fn assume_alive(translated: Option<c_int>, no_such_process: bool, sig: c_int, pid: c_int) -> bool {
    translated.is_none() && no_such_process && sig == 0 && pid > 0
}
const ESRCH: i32 = 3;
/// Session pids `kill` answered "alive" for without seeing them (nested
/// mode), first use order, for the JSON report.
pub(crate) static SESSION_ASSUMED: Mutex<Vec<i32>> = Mutex::new(Vec::new());
/// The session's processes are in a PID namespace this host cannot see.
fn session_hidden(cgroup: &str) -> bool {
    std::fs::read_to_string(format!("/sys/fs/cgroup{cgroup}/cgroup.procs"))
        .is_ok_and(|procs| procs_hidden(&procs))
}
/// cgroup.procs read from outside a process's PID namespace lists it as 0.
fn procs_hidden(procs: &str) -> bool {
    procs.lines().any(|pid| pid.trim() == "0")
}
/// The pid, in this PID namespace, of the process in `cgroup` whose innermost
/// pid is `pid`.
fn session_pid(cgroup: &str, pid: c_int) -> Option<c_int> {
    if pid <= 0 {
        return None;
    }
    let procs = std::fs::read_to_string(format!("/sys/fs/cgroup{cgroup}/cgroup.procs")).ok()?;
    procs.lines().find_map(|host_pid| {
        let status = std::fs::read_to_string(format!("/proc/{}/status", host_pid.trim())).ok()?;
        nspid_match(&status, pid)
    })
}
/// From /proc/PID/status: the first NSpid entry (this namespace) when the last
/// (innermost) entry is `pid` and the process is in a nested namespace.
fn nspid_match(status: &str, pid: c_int) -> Option<c_int> {
    let line = status.lines().find_map(|l| l.strip_prefix("NSpid:"))?;
    let pids: Vec<c_int> = line
        .split_ascii_whitespace()
        .map(str::parse)
        .collect::<Result<_, _>>()
        .ok()?;
    match pids[..] {
        [first, .., last] if last == pid => Some(first),
        _ => None,
    }
}
/// The session's cgroup, as the shim writes it into the session lock file
/// after it took the lock (the path of its "0::" line in /proc/self/cgroup).
/// /proc/locks cannot name the holder: it keeps the pid of the flock(1)
/// process that took the lock for the shim's descriptor, which has exited.
pub(crate) fn session_cgroup_from(content: &str) -> Option<String> {
    let line = content.lines().next()?.trim();
    let valid = line.starts_with('/')
        && line.len() > 1
        && !line.split('/').any(|part| part == "..")
        && line
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"/-_.@:".contains(&b));
    valid.then(|| line.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn nspid_match_finds_the_host_pid_of_a_session_pid() {
        let status =
            "Name:\twine64-preloade\nTgid:\t135636\nPid:\t135636\nNSpid:\t135636\t459\nNSsid:\t1\n";
        assert_eq!(nspid_match(status, 459), Some(135636));
        assert_eq!(nspid_match(status, 135636), None);
        assert_eq!(nspid_match(status, 460), None);
        // A process of this namespace only (one entry) is never translated.
        assert_eq!(nspid_match("NSpid:\t459\n", 459), None);
        assert_eq!(nspid_match("Pid:\t459\n", 459), None);
        assert_eq!(nspid_match("NSpid:\t1\tx\n", 1), None);
    }
    #[test]
    fn session_cgroup_is_read_from_the_lock_file() {
        let unit =
            "/korri.slice/korri-games.slice/korri-game-3b5f66b2443d10168c042b1ee393d214.service";
        assert_eq!(session_cgroup_from(&format!("{unit}\n")), Some(unit.into()));
        for bad in [
            "",
            "\n",
            "/",
            "korri.slice/x.service",
            "/a/../b",
            "/a b",
            "/a\"b",
        ] {
            assert_eq!(session_cgroup_from(bad), None, "{bad:?}");
        }
    }
    #[test]
    fn a_session_is_hidden_when_cgroup_procs_lists_a_process_as_0() {
        // Read from the host's own PID namespace (nested mode, asama).
        assert!(procs_hidden("0\n0\n0\n"));
        assert!(procs_hidden("0\n"));
        // Read from the namespace that holds the game unit's (aka).
        assert!(!procs_hidden("180128\n180142\n182568\n"));
        assert!(!procs_hidden(""));
        assert!(!session_hidden("/no.slice/none.service"));
    }
    #[test]
    fn only_the_probe_of_an_unknown_untranslated_pid_is_assumed_alive() {
        assert!(assume_alive(None, true, 0, 473));
        // Translated (aka): the real answer, even "no such process".
        assert!(!assume_alive(Some(182568), true, 0, 473));
        // A process of this namespace has that pid: the real answer.
        assert!(!assume_alive(None, false, 0, 473));
        // A real signal is never answered for the game.
        assert!(!assume_alive(None, true, 9, 473));
        assert!(!assume_alive(None, true, 0, 0));
        assert!(!assume_alive(None, true, 0, -473));
    }
    #[test]
    fn kill_without_a_session_passes_the_pid_through() {
        // No session: kill(own pid, 0) is the plain system call.
        assert_eq!(kill(std::process::id() as c_int, 0), 0);
        assert_eq!(session_pid("/no.slice/none.service", 1), None);
        assert_eq!(session_pid("/", 0), None);
    }
}
