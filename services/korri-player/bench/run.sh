#!/usr/bin/env -S nix develop /home/simon/korri-player-bench/bench --command bash
# The player bench, on aka only, in a copy of services/korri-player at
# ~/korri-player-bench (bench/sync.sh puts it there).
#
# Usage: bench/run.sh <scenario> [args]
#   seam FMT            a.FMT -> b.FMT through PipeWire; level set before play
#   badnext 404|notaudio|refused
#   seekflush | stream URL | disconnect | test (cargo test) | build
#
# PLAYER=/nix/store/...-korri-player/bin/korri-player measures a Nix build;
# without it the script builds with cargo here.
set -euo pipefail
cd /home/simon/korri-player-bench
if [[ -z "${PLAYER:-}" || "$1" == build || "$1" == test ]]; then
  if [[ "$1" == test ]]; then
    timeout 900 cargo test --release 2>&1 | tail -25
    exit
  fi
  timeout 900 cargo build --release 2>&1 | grep -E '^(warning|error)|-->' | head -40 || true
  [[ "$1" == build ]] && { ls -la target/release/korri-player; exit; }
  export PLAYER=$PWD/target/release/korri-player
fi
[[ -f bench/media/source.npy ]] || timeout 300 python3 bench/gen_media.py bench/media >&2
cleanup() {
  for u in $(systemctl --user list-units --all --plain --no-legend 'korri-player-bench*' | awk '{print $1}'); do
    systemctl --user stop "$u" 2>/dev/null || true
  done
}
trap cleanup EXIT
cleanup
systemd-run --user --collect --unit=korri-player-bench-http -p RuntimeMaxSec=900 \
  "$(command -v caddy)" file-server --listen 127.0.0.1:8765 --root "$PWD/bench/media" >/dev/null
for _ in $(seq 50); do curl -s -o /dev/null http://127.0.0.1:8765/a.wav && break; sleep 0.1; done
MEDIA=$PWD/bench/media timeout -s ABRT "${BENCH_TIMEOUT:-240}" python3 -X faulthandler bench/controller.py "$@"
