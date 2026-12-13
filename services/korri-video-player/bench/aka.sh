#!/usr/bin/env bash
# The video player's proof on aka (run inside bench/flake.nix's shell):
# a headless Sway with Xwayland, a 30 s 1080p H.264+AAC file behind an
# origin that wants a header, and korrid's side of the treaty in a user unit
# with DISPLAY set, as korri-watching-player.service has it.
#
# Usage: bench/aka.sh PLAYER   (the Nix build's bin/korri-video-player)
# GST_PLUGIN_FEATURE_RANK=vah264dec:NONE measures software decode.
# Writes results/aka${BENCH_TAG}.json and results/aka${BENCH_TAG}.png.
set -euo pipefail
player=$1
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/.."
mkdir -p bench/media results
media=bench/media/movie.mp4
if [[ ! -f $media ]]; then
  timeout 600 ffmpeg -loglevel error -y \
    -f lavfi -i testsrc2=size=1920x1080:rate=30 \
    -f lavfi -i sine=frequency=440:beep_factor=4:sample_rate=48000 \
    -t 30 -c:v libx264 -profile:v high -pix_fmt yuv420p -g 60 \
    -c:a aac -b:a 128k -ac 2 -movflags +faststart "$media"
fi
secret=$PWD/results/secret
units=(korri-video-bench-sway korri-video-bench-origin korri-watching-player)
cleanup() {
  for unit in "${units[@]}"; do systemctl --user stop "$unit" 2>/dev/null || true; done
  rm -f "$secret"
}
trap cleanup EXIT
cleanup
# A random value for this run only.
install -m 600 /dev/null "$secret"
printf 'Bearer %s\n' "$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')" > "$secret"
rm -f "$XDG_RUNTIME_DIR/korri-video-bench.display"
systemd-run --user --collect --unit=korri-video-bench-sway -p RuntimeMaxSec=600 \
  --setenv=WLR_BACKENDS=headless --setenv=WLR_LIBINPUT_NO_DEVICES=1 \
  --setenv=PATH="$PATH" "$(command -v sway)" --config "$here/sway.conf"
for _ in $(seq 100); do [[ -s $XDG_RUNTIME_DIR/korri-video-bench.display ]] && break; sleep 0.1; done
read -r display wayland < "$XDG_RUNTIME_DIR/korri-video-bench.display"
pid=$(systemctl --user show -p MainPID --value korri-video-bench-sway)
swaysock=$XDG_RUNTIME_DIR/sway-ipc.$(id -u).$pid.sock
systemd-run --user --collect --unit=korri-video-bench-origin -p RuntimeMaxSec=600 \
  "$(command -v python3)" "$here/origin.py" "$PWD/bench/media" 8771 "$secret"
for _ in $(seq 50); do curl -s -o /dev/null http://127.0.0.1:8771/audit && break; sleep 0.1; done
echo "sway pid $pid display $display wayland $wayland" >&2
set +e
timeout 300 systemd-run --user --wait --pipe --collect --unit=korri-watching-player -p RuntimeMaxSec=240 \
  --setenv=DISPLAY="$display" --setenv=SWAYSOCK="$swaysock" \
  --setenv=PIPEWIRE_PROPS='{ state.restore-props = false }' \
  --setenv=PATH="$PATH" --setenv=GST_PLUGIN_SYSTEM_PATH_1_0="${GST_PLUGIN_SYSTEM_PATH_1_0:-}" \
  --setenv=GST_PLUGIN_FEATURE_RANK="${GST_PLUGIN_FEATURE_RANK:-}" \
  --setenv=BENCH_SHOT="grim -s 0.5 $PWD/results/aka${BENCH_TAG:-}.png" --setenv=WAYLAND_DISPLAY="$wayland" \
  "$(command -v python3)" "$here/drive.py" "$player" http://127.0.0.1:8771 "$secret" > "results/aka${BENCH_TAG:-}.json"
status=$?
set -e
echo "drive exit $status" >&2
exit $status
