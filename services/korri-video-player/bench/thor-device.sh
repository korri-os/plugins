#!/bin/sh
# The video player's proof on the AYN Thor, run there as root by
# bench/thor.sh. It changes no configuration: two transient units, files
# under /tmp/korri-video-bench, and the store paths thor.sh copied.
#
# Usage: run.sh PLAYER DRIVE         prints drive.py's JSON report
#        run.sh --clean PLAYER DRIVE stops the units, removes the files and
#                                    every copied store path nothing else uses
#
# The player runs as the runtime user (the owner of the compositor's IPC
# socket), with DISPLAY=:0, the runtime user's PipeWire and the Sway socket,
# in a unit named korri-video-bench-player (not korri-watching-player, which
# a korrid with watching would own).
set -u
dir=/tmp/korri-video-bench
units="korri-video-bench-player korri-video-bench-origin"
sway_socket=/run/korri-compositor/sway-ipc.sock
if [ "$1" = --clean ]; then
  for unit in $units; do systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null; done
  rm -rf "$dir"
  # Referrers before their references; a path that is still alive stays.
  for path in $(nix-store -qR "$2" "$3" | tac); do
    nix-store --delete "$path" >/dev/null 2>&1
  done
  for path in "$2" "$3"; do
    [ -e "$path" ] && echo "still present: $path" >&2
  done
  exit 0
fi
player=$1
drive=$2
user=$(stat -c %U "$sway_socket")
uid=$(id -u "$user")
echo "runtime user $user ($uid)" >&2
for node in /sys/class/video4linux/video*; do echo "$node: $(cat "$node/name")" >&2; done
mkdir -p "$dir"
secret=$dir/secret
install -m 600 -o "$user" /dev/null "$secret"
printf 'Bearer %s\n' "$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')" > "$secret"
chown "$user" "$dir" "$dir/movie.mp4"
for unit in $units; do systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null; done
systemd-run --quiet --unit=korri-video-bench-origin --uid="$user" -p RuntimeMaxSec=900 \
  "$drive/bin/korri-video-origin" "$dir" 8771 "$secret"
sleep 2
swaymsg=$(command -v swaymsg || echo /run/current-system/sw/bin/swaymsg)
timeout 300 systemd-run --quiet --wait --pipe --unit=korri-video-bench-player --uid="$user" \
  -p RuntimeMaxSec=240 -p SupplementaryGroups="video render" \
  --setenv=DISPLAY=:0 --setenv=XDG_RUNTIME_DIR="/run/user/$uid" \
  --setenv=SWAYSOCK="$sway_socket" \
  --setenv=PIPEWIRE_PROPS='{ state.restore-props = false }' \
  --setenv=PATH="$drive/bin:$(dirname "$swaymsg"):/run/current-system/sw/bin" \
  "$drive/bin/korri-video-drive" "$player/bin/korri-video-player" http://127.0.0.1:8771 "$secret"
status=$?
systemctl stop korri-video-bench-origin 2>/dev/null
exit $status
