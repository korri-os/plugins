#!/usr/bin/env bash
# The video player's proof on the AYN Thor, from the workstation. Nothing
# builds here or on the device: PLAYER and DRIVE are aarch64 store paths
# that the remote builders made, already in this machine's store:
#
#   nix build --print-out-paths .#packages.aarch64-linux.korri-video-player \
#     "git+file://$PWD?dir=services/korri-video-player/bench#packages.aarch64-linux.drive"
#
# MOVIE is the H.264 + AAC file to serve (bench/aka.sh's recipe; the Thor
# run used 8 Mb/s, `-b:v 8M -maxrate 10M -bufsize 16M`).
#
# Usage: services/korri-video-player/bench/thor.sh PLAYER DRIVE MOVIE [HOST] [PORT]
# Writes services/korri-video-player/results/thor.json and removes from the
# device everything it copied and started, whatever the result.
set -euo pipefail
player=$1
drive=$2
movie=$3
host=${4:-192.168.1.236}
port=${5:-2222}
here=$(cd "$(dirname "$0")" && pwd)
results=$here/../results
mkdir -p "$results"
target=root@$host
remote=/tmp/korri-video-bench
clean() {
  timeout 600 ssh -p "$port" "$target" sh "$remote.sh" --clean "$player" "$drive" || true
  timeout 60 ssh -p "$port" "$target" rm -f "$remote.sh" || true
}
trap clean EXIT
NIX_SSHOPTS="-p $port" timeout 1800 nix copy --to "ssh-ng://$target" "$player" "$drive"
timeout 30 scp -q -P "$port" "$here/thor-device.sh" "$target:$remote.sh"
timeout 60 ssh -p "$port" "$target" mkdir -p "$remote"
timeout 600 scp -q -P "$port" "$movie" "$target:$remote/movie.mp4"
set +e
timeout 600 ssh -p "$port" "$target" sh "$remote.sh" "$player" "$drive" > "$results/thor.json"
status=$?
set -e
echo "device run exit $status"
jq -r '"ok=\(.ok) cpu=\(.cpu_percent_of_one_core)% of one core"' "$results/thor.json" || true
jq -r '.player_stderr[]' "$results/thor.json" || true
exit "$status"
