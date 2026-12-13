"""An HTTP origin that wants a header, for the video player's proof.

Usage: origin.py ROOT PORT SECRET_FILE

Serves ROOT/movie.mp4 at /movie.mp4 with byte ranges, only to a request
whose Authorization equals the first line of SECRET_FILE. /redirect answers
302 to /redirected; /redirected and every other path are counted, never
served. GET /audit (no header needed) returns every request as JSON: the
path, whether the header matched, whether one came at all, and the Range.
Header values are never stored or printed.
"""
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(sys.argv[1])
PORT = int(sys.argv[2])
SECRET = Path(sys.argv[3]).read_text().splitlines()[0]
AUDIT = []
LOCK = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def reply(self, status, body=b"", headers=()):
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        try:
            self.serve()
        except (BrokenPipeError, ConnectionResetError):
            pass  # a seek or a stop closed the connection

    def serve(self):
        if self.path == "/audit":
            with LOCK:
                body = json.dumps(AUDIT).encode()
            return self.reply(200, body, [("Content-Type", "application/json")])
        auth = self.headers.get("Authorization")
        with LOCK:
            AUDIT.append({"path": self.path, "auth_ok": auth == SECRET,
                          "auth_present": auth is not None,
                          "range": self.headers.get("Range")})
        if auth != SECRET:
            return self.reply(401)
        if self.path == "/redirect":
            target = f"http://{self.headers.get('Host')}/redirected"
            return self.reply(302, headers=[("Location", target)])
        if self.path != "/movie.mp4":
            return self.reply(404)
        self.movie(ROOT / "movie.mp4")

    def movie(self, path):
        size = path.stat().st_size
        start, end = 0, size - 1
        byte_range = self.headers.get("Range")
        if byte_range:
            first, _, last = byte_range.removeprefix("bytes=").partition("-")
            start = int(first or 0)
            end = min(end, int(last)) if last else end
        self.send_response(206 if byte_range else 200)
        if byte_range:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Type", "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        with path.open("rb") as f:
            f.seek(start)
            left = end - start + 1
            while left:
                data = f.read(min(left, 1 << 16))
                if not data:
                    return
                self.wfile.write(data)
                left -= len(data)


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
