"""Check per-load HTTP policy over the real socket with two local origins.

Run in the player bench shell with PLAYER set and gen_media.py's MEDIA.
Only ephemeral values are used. The audit records matches, not headers.
"""
import json
import os
import secrets
import tempfile
import threading
import time
from contextlib import ExitStack
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import numpy as np
from controller import MEDIA, SPLIT, Player, Recorder, coverage, find_stream, journal, set_volume


def origin(stack, address, serve):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            try:
                serve(self)
            except (BrokenPipeError, ConnectionResetError):
                pass  # player seeks or probe finished

        def log_message(self, *_):
            pass

    server = ThreadingHTTPServer((address, 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    stack.callback(server.server_close)
    stack.callback(server.shutdown)
    return f"http://{address}:{server.server_port}"


def media(r, name):
    path = MEDIA / name
    size = path.stat().st_size
    byte_range = r.headers.get('Range')
    start, end = 0, size - 1
    if byte_range:
        offsets = byte_range.removeprefix('bytes=').split('-')
        start = int(offsets[0]); end = min(end, int(offsets[1])) if offsets[1] else end
    r.send_response(206 if byte_range else 200)
    if byte_range:
        r.send_header('Content-Range', f'bytes {start}-{end}/{size}')
    r.send_header('Content-Type', 'audio/flac' if name.endswith('.flac') else 'audio/wav')
    r.send_header('Accept-Ranges', 'bytes'); r.send_header('Content-Length', str(end-start+1)); r.end_headers()
    with path.open('rb') as f:
        f.seek(start); left = end-start+1
        while left:
            data = f.read(min(left, 65536)); r.wfile.write(data); left -= len(data)


def expect(p, event, id):
    got = p.wait(event, 'error', timeout=20)
    assert got and got['event'] == event and got.get('id') == id, (event, id, p.events())
    return got


def run(stack):
    a, b = ('Bearer ' + secrets.token_hex(24) for _ in range(2))
    audit, other = [], []

    def second(r):
        other.append((r.path, 'Authorization' in r.headers)); media(r, 'b.flac')

    next_host = origin(stack, '127.0.0.2', second)

    def first(r):
        expected = b if r.path == '/b' else a
        auth = r.headers.get('Authorization')
        audit.append((r.path, auth == expected, auth is None, r.headers.get('Range')))
        if auth != expected:
            r.send_error(401); return
        if r.path == '/redirect':
            r.send_response(302); r.send_header('Location', next_host + '/redirect-target'); r.end_headers(); return
        media(r, {'/a':'a.flac', '/b':'b.flac', '/long':'long.wav'}[r.path])

    base = origin(stack, '127.0.0.1', first)
    os.umask(0o077)
    p = Player('korri-player-proof-headers', extra_env=['GST_DEBUG=*:6'])
    stack.callback(p.close)
    ah, bh = {'Authorization': a}, {'Authorization': b}
    p.send(cmd='load_current', id='denied', url=base+'/deny-current'); expect(p, 'error', 'denied')
    p.send(cmd='load_current', id='redirect-current', url=base+'/redirect', headers=ah); expect(p, 'error', 'redirect-current')
    p.send(cmd='load_current', id='a', url=base+'/a', headers=ah); expect(p, 'loaded', 'a')
    set_volume(find_stream(p.unit), 0.25)
    p.send(cmd='load_next', id='redirect-next', url=base+'/redirect', headers=ah); expect(p, 'error', 'redirect-next')
    with tempfile.TemporaryDirectory() as tmp:
        rec = Recorder(Path(tmp)/'capture.wav')
        p.send(cmd='play'); expect(p, 'started', 'a')
        p.send(cmd='load_next', id='bad', url=base+'/deny-next'); expect(p, 'error', 'bad')
        expect(p, 'ended', 'a'); time.sleep(.25)
        span = coverage(rec.stop(), np.load(MEDIA/'source.npy'), 0, SPLIT)
        assert span['span_samples'] == SPLIT and min(span['head_corr'], span['tail_corr']) > .99, span
    p.send(cmd='load_current', id='a', url=base+'/a', headers=ah); expect(p, 'loaded', 'a')
    p.send(cmd='load_next', id='b', url=base+'/b', headers=bh)
    p.send(cmd='play'); expect(p, 'started', 'a'); expect(p, 'switched', 'b'); expect(p, 'ended', 'b')
    p.send(cmd='load_current', id='public', url=next_host+'/ossicle'); expect(p, 'loaded', 'public')
    p.send(cmd='play'); expect(p, 'started', 'public')
    p.send(cmd='load_current', id='long', url=base+'/long', headers=ah); expect(p, 'loaded', 'long')
    p.send(cmd='play'); expect(p, 'started', 'long'); p.send(cmd='seek', pos=40)
    pos = expect(p, 'position', 'long'); assert pos['pos'] >= 40, pos
    assert any(path == '/long' and ranged for path, _, _, ranged in audit)
    assert {path for path, ok, absent, _ in audit if not ok and absent} == {'/deny-current','/deny-next'}, audit
    assert all(ok or absent for _, ok, absent, _ in audit)
    assert sum(path == '/b' and ok for path, ok, _, _ in audit) >= 2  # Discoverer and playbin
    assert other and all(row == ('/ossicle', False) for row in other), other
    logs = json.dumps(p.log) + '\n'.join(journal(p.unit, 100000))
    assert all(value.split()[1] not in logs for value in (a,b))
    print('PASS: both GETs, next probe, seek/range, no-header refusal, both redirects refused, public follow-up clean;',
          span['span_samples'], 'current samples after bad next; journal and events clean')


if __name__ == '__main__':
    with ExitStack() as stack:
        run(stack)
