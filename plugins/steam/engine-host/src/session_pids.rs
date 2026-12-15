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
/// The cgroup of the session lock's holder (the game unit), while held.
/// The engine's threads call `kill`; the main loop sets this at each probe.
pub(crate) static SESSION_CGROUP: Mutex<Option<String>> = Mutex::new(None);
/// Translations made: (session pid, host pid), first use order, for the JSON report.
pub(crate) static SESSION_PIDS: Mutex<Vec<(i32, i32)>> = Mutex::new(Vec::new());
#[no_mangle]
pub extern "C" fn kill(pid: c_int, sig: c_int) -> c_int {
    let cgroup = SESSION_CGROUP.lock().ok().and_then(|c| c.clone());
    let target = match cgroup.and_then(|c| session_pid(&c, pid)) {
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
    unsafe { syscall(SYS_KILL, target as c_long, sig as c_long) as c_int }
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
    fn kill_without_a_session_passes_the_pid_through() {
        // No session: kill(own pid, 0) is the plain system call.
        assert_eq!(kill(std::process::id() as c_int, 0), 0);
        assert_eq!(session_pid("/no.slice/none.service", 1), None);
        assert_eq!(session_pid("/", 0), None);
    }
}
