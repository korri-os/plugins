"""korrid's side of the player treaty, for the bench on aka (from the player
spike). It binds the socket, starts the player as a user unit with the socket
path as its first argument, finds the player's PipeWire node through the
unit's cgroup and sets the level before `play`. It records the Dummy sink's
monitor to measure seams.

Run inside the bench shell:  python3 controller.py <scenario> [args]
PLAYER names the player binary; BASE the media server."""
import json, os, queue, signal, socket, subprocess, sys, threading, time
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
PLAYER = os.environ["PLAYER"]
MEDIA = Path(os.environ.get("MEDIA", HERE / "media"))
BASE = os.environ.get("BASE", "http://127.0.0.1:8765")
RUN = Path(os.environ["XDG_RUNTIME_DIR"]) / "korri-player-bench"
SPLIT = 150001
VOL = 0.25


def sh(*args, check=True, timeout=10):
    return subprocess.run(args, check=check, capture_output=True, text=True,
                          stdin=subprocess.DEVNULL, timeout=timeout).stdout


# ---- korrid's socket and the unit --------------------------------------------
class Player:
    """Binds the socket, starts the unit, accepts its one connection."""

    def __init__(self, unit, extra_env=()):
        self.unit = unit
        RUN.mkdir(parents=True, exist_ok=True)
        path = RUN / f"{unit}.sock"
        path.unlink(missing_ok=True)
        server = socket.socket(socket.AF_UNIX)
        server.bind(str(path)); server.listen(1); server.settimeout(10)
        stop_unit(unit)
        env = [f"--setenv=GST_PLUGIN_SYSTEM_PATH_1_0={os.environ.get('GST_PLUGIN_SYSTEM_PATH_1_0', '')}",
               f"--setenv=GIO_EXTRA_MODULES={os.environ.get('GIO_EXTRA_MODULES', '')}",
               *[f"--setenv={e}" for e in extra_env],
               *[f"--setenv={e}" for e in os.environ.get("PLAYER_ENV", "").split(";") if e]]
        self.t0 = time.monotonic()
        sh("systemd-run", "--user", "--collect", f"--unit={unit}", "-p", "RuntimeMaxSec=300",
           *env, PLAYER, str(path))
        self.s, _ = server.accept()
        server.close(); path.unlink(missing_ok=True)
        self.q, self.log = queue.Queue(), []
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.s.makefile():
            ev = json.loads(line); ev["t"] = round(time.monotonic() - self.t0, 3)
            self.log.append(ev); self.q.put(ev)
        self.log.append({"closed": True, "t": round(time.monotonic() - self.t0, 3)})

    def send(self, **cmd):
        self.log.append({"sent": cmd["cmd"], "t": round(time.monotonic() - self.t0, 3)})
        self.s.sendall((json.dumps(cmd) + "\n").encode())

    def wait(self, *names, timeout=10):
        end = time.monotonic() + timeout
        while (left := end - time.monotonic()) > 0:
            try:
                ev = self.q.get(timeout=left)
            except queue.Empty:
                break
            if ev.get("event") in names:
                return ev
        return None

    def events(self):
        return [e for e in self.log if e.get("event") != "position"]

    def close(self):
        try:
            self.send(cmd="quit")
        except OSError:
            pass
        time.sleep(0.3); stop_unit(self.unit)


def stop_unit(unit):
    sh("systemctl", "--user", "stop", f"{unit}.service", check=False)


def journal(unit, n=15):
    return sh("journalctl", "--user", "-u", f"{unit}.service", "-o", "cat", "--since", "-120s",
              check=False).splitlines()[-n:]


# ---- PipeWire: find the stream by cgroup, set its level ----------------------
def find_stream(unit, timeout=3.0):
    """The Stream/Output/Audio node whose client's pipewire.sec.pid is in the unit's cgroup."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        objs = json.loads(sh("pw-dump"))
        clients = {o["id"]: ((o.get("info") or {}).get("props") or {}) for o in objs
                   if o.get("type") == "PipeWire:Interface:Client"}
        for o in objs:
            info = o.get("info") or {}
            props = info.get("props") or {}
            if o.get("type") != "PipeWire:Interface:Node" or props.get("media.class") != "Stream/Output/Audio":
                continue
            pid = clients.get(props.get("client.id"), {}).get("pipewire.sec.pid")
            try:
                cgroup = Path(f"/proc/{pid}/cgroup").read_text()
            except OSError:
                continue
            if f"/{unit}.service" in cgroup:
                p = ((info.get("params") or {}).get("Props") or [{}])[0]
                return {"id": o["id"], "channelVolumes": p.get("channelVolumes"),
                        "restore": props.get("state.restore-props"), "state": info.get("state"),
                        "name": props.get("node.name")}
        time.sleep(0.05)
    return None


def set_volume(node, v):
    n = len(node.get("channelVolumes") or [1, 1])
    t0 = time.monotonic()
    sh("pw-cli", "set-param", str(node["id"]), "Props",
       "{ channelVolumes: [ " + ", ".join([str(v)] * n) + " ] }", timeout=5)
    return round((time.monotonic() - t0) * 1000)


# ---- recording and analysis (from the spike) ---------------------------------
class Recorder:
    def __init__(self, path):
        self.path = path
        self.p = subprocess.Popen(["pw-record", "--target", "auto_null", "-P", "{ stream.capture.sink = true }",
                                   "--rate", "48000", "--channels", "2", "--format", "f32", str(path)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.5)

    def stop(self):
        self.p.send_signal(signal.SIGINT); self.p.wait(5)
        return read_wav_f32(self.path)


def read_wav_f32(path):
    b = Path(path).read_bytes(); i = 12
    while i < len(b):
        cid, size = b[i:i + 4], int.from_bytes(b[i + 4:i + 8], "little")
        if cid == b"data":
            d = np.frombuffer(b[i + 8:i + 8 + size - size % 8], dtype="<f4")
            return d.reshape(-1, 2)[:, 0]
        i += 8 + size + (size & 1)
    raise ValueError("no data chunk")


def locate(rec, w):
    n = 1 << int(np.ceil(np.log2(len(rec) + len(w))))
    c = np.fft.irfft(np.fft.rfft(rec, n) * np.conj(np.fft.rfft(w, n)), n)[:len(rec)]
    lag = int(np.argmax(c))
    seg = rec[lag:lag + len(w)]
    return lag, round(float(c[lag] / (np.linalg.norm(w) * np.linalg.norm(seg) + 1e-12)), 4)


def analyze_seam(rec, x):
    """gap_samples: 0 means b's audio follows a's at exactly the right sample."""
    b0, b1 = SPLIT - 24000, SPLIT - 2400
    a0, a1 = SPLIT + 2400, SPLIT + 24000
    lag1, n1 = locate(rec, x[b0:b1]); lag2, n2 = locate(rec, x[a0:a1])
    off1, off2 = lag1 - b0, lag2 - a0
    seam = off1 + SPLIT
    run = best = 0
    for v in np.abs(rec[seam - 4800:seam + 4800]) < 1e-4:
        run = run + 1 if v else 0; best = max(best, run)
    seg, ref = rec[off1 + b0:off1 + b1], x[b0:b1]
    g = float(seg @ ref / (ref @ ref))
    onset = int(np.argmax(np.abs(rec) > 1e-3))
    return {"gap_samples": off2 - off1, "corr_before": n1, "corr_after": n2,
            "longest_silence_near_seam": best, "gain": round(g, 4),
            "first_10ms_peak": round(float(np.abs(rec[onset:onset + 480]).max()), 4),
            "steady_peak": round(float(np.abs(seg).max()), 4)}


def coverage(rec, x, start, stop):
    """Where x[start:stop] (the whole of item a) sits in the recording, and how much of it is there."""
    head, tail = x[start:start + 9600], x[stop - 9600:stop]
    (lh, nh), (lt, nt) = locate(rec, head), locate(rec, tail)
    return {"head_corr": nh, "tail_corr": nt, "span_samples": (lt + 9600) - lh, "expected": stop - start}


# ---- scenarios ----------------------------------------------------------------
def seam(fmt, nxt=None):
    """a.fmt then b.fmt: level set while paused, before play; the seam measured."""
    unit = f"korri-player-bench-{fmt}"
    p = Player(unit)
    r = {"fmt": fmt}
    try:
        node = find_stream(unit)
        r["node_before_load"] = node
        p.send(cmd="load_current", url=f"{BASE}/a.{fmt}", id="a")
        r["loaded"] = p.wait("loaded", "error")
        r["set_ms"] = set_volume(node, VOL)
        r["node_after_set"] = find_stream(unit)
        rec = Recorder(MEDIA / f"rec-{fmt}.wav")
        p.send(cmd="play")
        p.send(cmd="load_next", url=f"{BASE}/{nxt or 'b.' + fmt}", id="b")
        r["started"] = p.wait("started", "error")
        r["switched"] = p.wait("switched", "error", timeout=10)
        r["ended"] = p.wait("ended", "error", timeout=15)
        time.sleep(0.4)
        wav = rec.stop()
        r["seam"] = analyze_seam(wav, np.load(MEDIA / "source.npy"))
    finally:
        r["events"] = p.events()
        p.close()
        r["journal"] = journal(unit)
    return r


def badnext(kind="404"):
    """A next item that fails must leave the current one playing to its end."""
    unit = f"korri-player-bench-badnext-{kind}"
    url = {"404": f"{BASE}/missing.flac", "notaudio": f"{BASE}/notaudio.mp3",
           "refused": "http://127.0.0.1:1/x.flac"}[kind]
    p = Player(unit)
    r = {"kind": kind}
    try:
        node = find_stream(unit)
        p.send(cmd="load_current", url=f"{BASE}/a.flac", id="a")
        r["loaded"] = p.wait("loaded", "error")
        set_volume(node, VOL)
        rec = Recorder(MEDIA / f"rec-badnext-{kind}.wav")
        p.send(cmd="play")
        p.send(cmd="load_next", url=url, id="bad")
        r["ended"] = p.wait("ended", timeout=15)
        time.sleep(0.4)
        wav = rec.stop()
        r["coverage_of_a"] = coverage(wav, np.load(MEDIA / "source.npy"), 0, SPLIT)
    finally:
        r["events"] = p.events()
        p.close()
    return r


def seekflush(fmt="flac"):
    """Seek while playing: how soon the new position is heard (the ring holds about 250 ms)."""
    unit = "korri-player-bench-seek"
    p = Player(unit)
    r = {}
    try:
        node = find_stream(unit)
        p.send(cmd="load_current", url=f"{BASE}/a.{fmt}", id="a"); r["loaded"] = p.wait("loaded", "error")
        set_volume(node, VOL)
        rec = Recorder(MEDIA / "rec-seek.wav")
        rec_t0 = time.monotonic()
        p.send(cmd="play"); p.wait("started")
        time.sleep(1.0)
        t_seek = time.monotonic() - rec_t0
        p.send(cmd="seek", pos=0.2)
        time.sleep(1.5)
        wav = rec.stop()
        x = np.load(MEDIA / "source.npy")
        # Window from 0.2 s in the source: where it first appears after the seek.
        w = x[int(0.2 * 48000) + 2400:int(0.2 * 48000) + 7200]
        i0 = int((t_seek + 0.5) * 48000)  # the recorder started ~0.5 s before rec_t0
        lag, corr = locate(wav[i0:], w)
        r["seek_heard_after_ms"] = round((lag - 2400) / 48, 1)
        r["corr"] = corr
    finally:
        r["events"] = p.events()
        p.close()
    return r


def jump(fmt="flac"):
    """A jump while playing (load_current, play): a stops at once and b's start follows."""
    unit = "korri-player-bench-jump"
    p = Player(unit)
    r = {}
    try:
        node = find_stream(unit)
        p.send(cmd="load_current", url=f"{BASE}/a.{fmt}", id="a"); r["loaded"] = p.wait("loaded", "error")
        set_volume(node, VOL)
        rec = Recorder(MEDIA / "rec-jump.wav")
        rec_t0 = time.monotonic()
        p.send(cmd="play"); p.wait("started")
        time.sleep(1.0)
        t_jump = time.monotonic() - rec_t0
        p.send(cmd="load_current", url=f"{BASE}/b.{fmt}", id="b")
        p.send(cmd="play")
        r["started_b"] = p.wait("started", "error")
        time.sleep(1.0)
        wav = rec.stop()
        x = np.load(MEDIA / "source.npy")
        i0 = int((t_jump + 0.5) * 48000)
        lag, corr = locate(wav[i0:], x[SPLIT:SPLIT + 4800])
        r["b_heard_after_ms"] = round(lag / 48, 1)
        r["corr"] = corr
        # Any of a's sound between the jump and b's first sample is stale audio.
        r["peak_between"] = round(float(np.abs(wav[i0 + 480:i0 + lag]).max()) if lag > 480 else 0.0, 4)
    finally:
        r["events"] = p.events()
        p.close()
    return r


def stream(url, seek_to=30.0, play_s=8):
    """A long item over the network: load, play, seek, pause, play."""
    unit = "korri-player-bench-stream"
    p = Player(unit)
    r = {"url": url}
    try:
        node = find_stream(unit)
        p.send(cmd="load_current", url=url, id="s")
        r["loaded"] = p.wait("loaded", "error", timeout=60)
        if node:
            set_volume(node, VOL)
        p.send(cmd="play"); r["started"] = p.wait("started", "error", timeout=30)
        time.sleep(play_s)
        ts = time.monotonic(); p.send(cmd="seek", pos=seek_to)
        while (ev := p.wait("position", "error", timeout=10)) and ev.get("pos") is not None and ev["pos"] < seek_to - 1:
            pass
        r["seek"] = {"to": seek_to, "first_pos_after": ev, "s": round(time.monotonic() - ts, 3)}
        p.send(cmd="pause"); time.sleep(1.5); p.send(cmd="play"); time.sleep(2.5)
        r["positions"] = [(e["t"], e.get("pos")) for e in p.log if e.get("event") == "position"][-6:]
    finally:
        r["events"] = p.events()[:30]
        p.close()
        r["journal"] = journal(unit, 8)
    return r


def single(url):
    """One item to its end: how long it was heard against its duration."""
    unit = "korri-player-bench-single"
    p = Player(unit)
    r = {"url": url}
    try:
        p.send(cmd="load_current", url=url, id="s")
        r["loaded"] = p.wait("loaded", "error", timeout=30)
        p.send(cmd="play")
        started = p.wait("started", "error", timeout=30)
        ended = p.wait("ended", "error", timeout=120)
        if started and ended:
            r["heard_s"] = round(ended["t"] - started["t"], 3)
    finally:
        r["events"] = p.events()[:20]
        p.close()
        r["journal"] = journal(unit, 30)
    return r


def disconnect():
    """korrid goes away: the player exits."""
    unit = "korri-player-bench-disconnect"
    p = Player(unit)
    # makefile() holds the socket open; shutdown really ends the connection.
    p.s.shutdown(socket.SHUT_RDWR); p.s.close()
    time.sleep(1.0)
    state = sh("systemctl", "--user", "show", "-p", "ActiveState", "-p", "Result", f"{unit}.service",
               check=False).split()
    stop_unit(unit)
    return {"after_close": state, "journal": journal(unit, 4)}


if __name__ == "__main__":
    fn = {"seam": seam, "badnext": badnext, "seekflush": seekflush, "stream": stream,
          "disconnect": disconnect, "single": single, "jump": jump}[sys.argv[1]]
    print(json.dumps(fn(*sys.argv[2:]), indent=1, default=str))
