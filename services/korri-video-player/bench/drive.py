"""korrid's side of the treaty for the video player's proof (ADR 0123).

Usage: drive.py PLAYER BASE SECRET_FILE

Run it inside the unit that should hold the player (on the device: a unit of
the runtime user with DISPLAY=:0). It binds the socket, starts PLAYER as a
child with the socket's path, places its window as korrid does (swaymsg, by
the child's PID), and walks the treaty: three bad loads (404, a redirect, a
refused connection), then load, play, started, position, seek, pause,
resume, ended and quit against BASE/movie.mp4 with the header from
SECRET_FILE. It prints one JSON report. The header value never appears in
it; the report says whether the player's own output held it.
"""
import glob
import json
import os
import queue
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

PLAYER, BASE, SECRET_FILE = sys.argv[1:4]
SECRET = open(SECRET_FILE).read().splitlines()[0]
HEADERS = {"Authorization": SECRET}
REPORT = {"checks": {}}
T0 = time.monotonic()


def now():
    return round(time.monotonic() - T0, 3)


def check(name, ok, **detail):
    REPORT["checks"][name] = {"ok": bool(ok), **detail}


class Player:
    def __init__(self):
        self.dir = tempfile.mkdtemp(prefix="korri-video-bench-")
        path = os.path.join(self.dir, "player.sock")
        server = socket.socket(socket.AF_UNIX)
        server.bind(path)
        server.listen(1)
        server.settimeout(15)
        self.stderr = open(os.path.join(self.dir, "player.err"), "w+")
        self.proc = subprocess.Popen([PLAYER, path], stdin=subprocess.DEVNULL,
                                     stdout=self.stderr, stderr=self.stderr)
        self.sock, _ = server.accept()
        server.close()
        self.q, self.log = queue.Queue(), []
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.sock.makefile():
            event = json.loads(line)
            event["t"] = now()
            self.log.append(event)
            self.q.put(event)
        self.log.append({"closed": True, "t": now()})
        self.q.put({"event": "closed"})

    def send(self, **command):
        self.log.append({"sent": command["cmd"], "id": command.get("id"), "t": now()})
        self.sock.sendall((json.dumps(command) + "\n").encode())

    def wait(self, *names, timeout=15):
        end = time.monotonic() + timeout
        while (left := end - time.monotonic()) > 0:
            try:
                event = self.q.get(timeout=left)
            except queue.Empty:
                return None
            if event.get("event") in names:
                return event
        return None

    def drain(self, seconds):
        """Every event in the next `seconds`."""
        got, end = [], time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            try:
                got.append(self.q.get(timeout=left))
            except queue.Empty:
                break
        return got

    def cpu_seconds(self):
        fields = open(f"/proc/{self.proc.pid}/stat").read().rsplit(")", 1)[1].split()
        return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")


def sway(*args):
    sockets = glob.glob(f"/run/user/{os.getuid()}/sway-ipc.*.sock")
    env = dict(os.environ, SWAYSOCK=os.environ.get("SWAYSOCK") or (sockets[0] if sockets else ""))
    return subprocess.run(["swaymsg", *args], env=env, capture_output=True, text=True, timeout=10)


def find_window(pid):
    def walk(node):
        if node.get("pid") == pid:
            yield node
        for child in node.get("nodes", []) + node.get("floating_nodes", []):
            yield from walk(child)
    tree = json.loads(sway("-t", "get_tree").stdout or "{}")
    return next(walk(tree), None)


def place(player):
    """korrid's placement (compositor_focus.rs): out of the scratchpad, tiled,
    full screen."""
    node = None
    for _ in range(50):
        node = find_window(player.proc.pid)
        if node:
            break
        time.sleep(0.1)
    if not node:
        return check("window_full_screen", False, reason="no window with the player's PID")
    con = node["id"]
    sway(f"[con_id={con}] move container to workspace current; [con_id={con}] floating disable; "
         f"[con_id={con}] fullscreen enable; [con_id={con}] focus")
    time.sleep(0.5)
    node = find_window(player.proc.pid)
    check("window_full_screen", node and node.get("fullscreen_mode") == 1,
          rect=node and node["rect"], window_properties=node and node.get("window_properties"))


def stream_nodes(pid):
    """The PipeWire nodes of the player's own client, found as korrid finds
    them: the client's pipewire.sec.pid. None without pw-dump."""
    try:
        dump = json.loads(subprocess.run(["pw-dump"], capture_output=True, text=True, timeout=10).stdout)
    except (OSError, ValueError):
        return None
    props = lambda o: (o.get("info") or {}).get("props") or {}
    clients = {o["id"] for o in dump if o["type"] == "PipeWire:Interface:Client"
               and props(o).get("pipewire.sec.pid") == pid}
    return [{"id": o["id"], "role": props(o).get("media.role"),
             "restore": props(o).get("state.restore-props")}
            for o in dump if o["type"] == "PipeWire:Interface:Node" and props(o).get("client.id") in clients]


def bad_loads(player):
    cases = [("bad-404", BASE + "/missing.mp4", HEADERS),
             ("bad-redirect", BASE + "/redirect", HEADERS),
             ("bad-refused", "http://127.0.0.1:9/movie.mp4", None)]
    for id, url, headers in cases:
        command = {"cmd": "load_current", "id": id, "url": url}
        if headers:
            command["headers"] = headers
        player.send(**command)
        event = player.wait("loaded", "error", timeout=20)
        check(f"error_{id}", event and event["event"] == "error" and event.get("id") == id,
              event=event)


def play_through(player):
    player.send(cmd="load_current", id="movie", url=BASE + "/movie.mp4", headers=HEADERS)
    loaded = player.wait("loaded", "error", timeout=30)
    check("loaded", loaded and loaded["event"] == "loaded" and loaded.get("seekable"), event=loaded)
    if not loaded or loaded["event"] != "loaded":
        return
    place(player)
    dur = loaded.get("dur") or 0
    player.send(cmd="play")
    started = player.wait("started", "error", timeout=15)
    check("started", started and started["event"] == "started", event=started)
    cpu0, wall0 = player.cpu_seconds(), time.monotonic()
    first = [e for e in player.drain(4.5) if e.get("event") == "position"]
    check("position_once_a_second", len(first) >= 3 and all(
        b["pos"] > a["pos"] for a, b in zip(first, first[1:])), positions=first)
    if os.environ.get("BENCH_SHOT"):
        # A screenshot of the compositor while the movie plays.
        shot = subprocess.run(os.environ["BENCH_SHOT"].split(), capture_output=True, text=True, timeout=10)
        REPORT["screenshot"] = {"exit": shot.returncode, "stderr": shot.stderr[-300:]}
    target = max(dur - 12, 0)
    player.send(cmd="seek", pos=target)
    after = [e for e in player.drain(2.5) if e.get("event") == "position"]
    check("seek", after and target <= after[0]["pos"] < target + 2, target=target, positions=after)
    player.send(cmd="pause")
    paused = [e for e in player.drain(3) if e.get("event") == "position"]
    check("pause_stops_positions", len(paused) <= 1, positions=paused)
    player.send(cmd="play")
    resumed = [e for e in player.drain(2.5) if e.get("event") == "position"]
    last = after[-1]["pos"] if after else target
    check("resume_goes_on", resumed and last <= resumed[0]["pos"] < last + 2.5,
          positions=resumed)
    from_pos, from_wall = (resumed[0]["pos"], resumed[0]["t"]) if resumed else (target, now())
    ended = player.wait("ended", "error", timeout=dur + 20)
    check("ended", ended and ended["event"] == "ended" and ended.get("id") == "movie", event=ended)
    if ended and ended["event"] == "ended":
        # Picture and sound share the PipeWire clock: media time tracks wall time.
        media, wall = dur - from_pos, ended["t"] - from_wall
        check("clock_tracks_wall_time", abs(media - wall) < 0.5, media_s=round(media, 3), wall_s=round(wall, 3))
    cpu, wall = player.cpu_seconds() - cpu0, time.monotonic() - wall0
    REPORT["cpu_percent_of_one_core"] = round(100 * cpu / wall, 1)


def audit():
    with urllib.request.urlopen(BASE + "/audit", timeout=5) as response:
        requests = json.load(response)
    movie = [r for r in requests if r["path"] == "/movie.mp4"]
    check("header_reached_server", movie and all(r["auth_ok"] for r in movie),
          movie_requests=len(movie), ranges=[r["range"] for r in movie])
    redirect = [r for r in requests if r["path"] == "/redirect"]
    followed = [r for r in requests if r["path"] == "/redirected"]
    check("no_redirect_followed", redirect and all(r["auth_ok"] for r in redirect) and not followed,
          redirect=redirect, redirected=followed)


def main():
    player = Player()
    REPORT["player_pid"] = player.proc.pid
    try:
        before = stream_nodes(player.proc.pid)
        bad_loads(player)
        play_through(player)
        after = stream_nodes(player.proc.pid)
        if before is not None:
            check("one_stream_node_before_load_and_after", before and before == after,
                  before=before, after=after)
        player.send(cmd="quit")
        code = player.proc.wait(timeout=10)
        check("quit_exits", code == 0, exit=code)
    finally:
        if player.proc.poll() is None:
            player.proc.kill()
    audit()
    player.stderr.seek(0)
    err = player.stderr.read()
    check("header_never_in_player_output", SECRET not in err and SECRET.split()[-1] not in err)
    REPORT["player_stderr"] = err.splitlines()
    REPORT["events"] = [e for e in player.log if e.get("event") != "position"]
    REPORT["ok"] = all(c["ok"] for c in REPORT["checks"].values())
    print(json.dumps(REPORT, indent=1))
    sys.exit(0 if REPORT["ok"] else 1)


main()
