#!/usr/bin/env bash
# korri-plugins-publish OUTPUT_DIR [korri-publish option...]
#
# Writes this repository's plugin source (Core ADR 0107, plugin sources;
# PUBLICATION.md): copies the checkout, puts each libretro core's generated
# folder (`korri-<core>-folder`, option B2) beside the others under
# plugins/<core>, and runs `korri-publish repository` on the folders this
# source publishes, for both systems. Options after OUTPUT_DIR go to
# korri-publish (--secret-key, --upstream-cache, --override-input, --system).
set -euo pipefail

output=${1:?usage: korri-plugins-publish OUTPUT_DIR [korri-publish option...]}
shift
root=$(git rev-parse --show-toplevel)
revision=$(git -C "$root" rev-parse HEAD)
[[ -z "$(git -C "$root" status --porcelain)" ]] ||
  { echo "korri-plugins-publish: the checkout has uncommitted changes" >&2; exit 1; }

# The folders this source publishes: every plugin folder but these, plus
# every generated core. bitsybox: restricted license. player: a DEV folder.
# The rest were never in the catalog this source replaces; adding one is a
# publication decision, not a code change.
excluded=" bitsybox player libretro cemu eden pyxel itchio tic80gallery wasm4gallery lowresnxgallery puzzlescript pyxelgallery steamgriddb "
work=$(mktemp -d)
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
git -C "$root" archive --format=tar HEAD | tar -x -C "$work"
folders=()
for folder in "$work"/plugins/*/; do
  name=$(basename "$folder")
  [[ "$excluded" == *" $name "* ]] && continue
  [[ -f "$folder/plugin.ts" ]] && folders+=("$folder")
done

# The systems this run publishes (korri-publish --system; both by default).
# A core's folder is generated on the first of them that builds the core.
systems=()
arguments=("$@")
for ((i = 0; i < ${#arguments[@]}; i++)); do
  [[ "${arguments[$i]}" == --system ]] && systems+=("${arguments[$((i + 1))]}")
done
((${#systems[@]})) || systems=(x86_64-linux aarch64-linux)
declare -A cores=()
for system in "${systems[@]}"; do
  while IFS= read -r core; do
    [[ -n "${cores[$core]:-}" ]] || cores[$core]=$system
  done < <(nix eval --json "$work#packages.$system" --apply \
    'p: map (n: builtins.substring 6 (builtins.stringLength n - 13) n)
      (builtins.filter (n: builtins.match "korri-.*-folder" n != null) (builtins.attrNames p))' |
    jq -r '.[]')
done
for core in "${!cores[@]}"; do
  [[ ! -e "$work/plugins/$core" ]] ||
    { echo "korri-plugins-publish: plugins/$core exists; a core folder is generated" >&2; exit 1; }
  built=$(nix build --no-link --print-out-paths "$work#packages.${cores[$core]}.korri-$core-folder")
  cp -R "$built" "$work/plugins/$core"
  chmod -R u+w,go-w "$work/plugins/$core"
  folders+=("$work/plugins/$core/")
done

echo "korri-plugins-publish: ${#folders[@]} folders at $revision" >&2
exec korri-publish repository --namespace @korri --release "build-${revision:0:12}" \
  "$@" "$output" "${folders[@]}"
