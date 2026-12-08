#!/usr/bin/env bash
# DEV-ONLY (Korri plugin-model sketch, dev_plugins): write the generated
# libretro core plugin folders to dev-plugins/<core>/, from
# `legacyPackages.<system>.dev-sources.<core>` (plugins/libretro/core-plugin.nix
# `devSource`). The generator runs on a native build machine (it loads the
# built core), so Nix offloads it; nothing builds on a device.
#
# Usage: nix/dev-plugins-libretro.sh [--system SYSTEM] CORE...
# The folder is the generator's output for SYSTEM (default x86_64-linux).
set -euo pipefail
system=x86_64-linux
if [[ "${1:-}" == --system ]]; then
  system="${2:?--system needs a value}"
  shift 2
fi
(($#)) || { sed -n '7p' "${BASH_SOURCE[0]}" | sed 's/^# //' >&2; exit 2; }
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
for core in "$@"; do
  out=$(nix build --no-link --print-out-paths "$repo#legacyPackages.$system.dev-sources.$core")
  rm -rf "$repo/dev-plugins/$core"
  mkdir -p "$repo/dev-plugins/$core"
  cp -r "$out/." "$repo/dev-plugins/$core/"
  chmod -R u+w "$repo/dev-plugins/$core"
  echo "dev-plugins/$core from $out"
done
