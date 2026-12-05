# steam-runtime-unpack <work-dir> <SteamLinuxRuntime_4*.tar.xz>
#
# Unpack Valve's verified Steam Linux Runtime image (plugin.ts
# `steam-runtime`) into korrid's work directory. korrid owns the download,
# the hash check, the work directory, the read-only flip and the rename to the
# ready directory; this program writes only under <work-dir>. The engine
# session copies the ready directory into the person's engine folder before a
# launch, because pressure-vessel writes beside the runtime it runs.
#
# Exit status: 0 ready, 1 failed. Diagnostics go to stderr.
set -Eeuo pipefail
umask 022

say() { printf 'steam-runtime-unpack: %s\n' "$*" >&2; }
fail() { say "$*"; exit 1; }
trap 'fail "failed at line $LINENO (status $?)"' ERR
trap 'exit 130' INT
trap 'exit 143' TERM

(( $# == 2 )) || fail 'usage: steam-runtime-unpack <work-dir> <runtime.tar.xz>'
work="$1"
image="$2"
[[ "$work" == /* && -d "$work" ]] || fail "work directory is not an absolute directory: $work"
[[ -f "$image" ]] || fail "not a file: $image"

# The image has one top-level folder (SteamLinuxRuntime_4 or
# SteamLinuxRuntime_4-arm64), the folder Steam installs as the tool.
mapfile -t tops < <(tar --xz -tf "$image" | sed -n 's#^\./##; s#/.*##p' | sort -u)
(( ${#tops[@]} == 1 )) && [[ "${tops[0]}" == SteamLinuxRuntime_* ]] ||
  fail "the image does not hold exactly one SteamLinuxRuntime_* folder: ${tops[*]}"

say "unpacking ${tops[0]} into $work"
tar --xz --no-same-owner --no-same-permissions --strip-components=1 -xf "$image" -C "$work"
for name in _v2-entry-point run toolmanifest.vdf VERSIONS.txt pressure-vessel; do
  [[ -e "$work/$name" ]] || fail "the runtime has no $name"
done
platforms=("$work"/steamrt*_platform_*/files)
[[ -d "${platforms[0]}" ]] || fail 'the runtime has no steamrt*_platform_*/files folder'
# Steam's own state: pressure-vessel writes it beside the runtime; never ship one.
rm -rf -- "${work:?}/var"
say "ready: $(head -n 1 "$work/VERSIONS.txt" 2>/dev/null || true)"
