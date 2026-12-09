#!/usr/bin/env bash
# Copy the player crate, the bench and Korri's contracts/player (as treaty/)
# to aka, for bench/run.sh. Runs on the workstation.
#
# Usage: bench/sync.sh [KORRI_CHECKOUT]   (default ~/code/sandbox/korri; the
#        treaty is read at the flake.lock korri-listening rev, KORRI_REF to change)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
korri=${1:-$HOME/code/sandbox/korri}
ref=${KORRI_REF:-$(jq -er '.nodes["korri-listening"].locked.rev' "$here/../../flake.lock")}
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
git -C "$korri" archive "$ref" contracts/player | tar -x -C "$stage"
rsync -a --delete --exclude target --exclude treaty --exclude bench/media --exclude results "$here/" simon@aka:korri-player-bench/
rsync -a --delete "$stage/contracts/player/" simon@aka:korri-player-bench/treaty/
echo "synced $here and $korri@$ref:contracts/player to aka:korri-player-bench"
