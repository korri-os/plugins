# One plugin folder (Core ADR 0107, 0117), checked as a device takes it:
# korrid admits the folder with the inventory korri-plugin-dev copies
# (`korrid-dev-declaration`), every path of each program exists in its build
# (`korri-publish dev-programs`, as Core's image-folders.nix matches them),
# plugin.ts type-checks against Core's generated contract, and
# its tests (plugin.test.ts when the folder has one) run offline.
{
  pkgs,
  # korrid's devDeclaration and the plugin host package (korri-publish).
  devDeclaration,
  hostPackage,
  contract,
  name,
  # The flake outputs the folder's programs name (`../..#<attr>`), by attr.
  programs ? { },
  # More type-checked entries beside plugin.ts, relative to the folder.
  typecheck ? [ ],
  # Test files, relative to the folder: `bun test` when the file imports
  # bun:test, else `bun <file>`.
  tests ? null,
  # The folder; a generated one (a libretro core's) is a derivation.
  directory ? ../plugins + "/${name}",
}:
let
  folder =
    if builtins.isPath directory then
      builtins.path {
        path = directory;
        name = "korri-${name}-folder";
      }
    else
      directory;
  testFiles =
    if tests != null then
      tests
    else
      pkgs.lib.optional (
        builtins.isPath directory && builtins.pathExists (directory + "/plugin.test.ts")
      ) "plugin.test.ts";
in
pkgs.runCommand "korri-${name}-folder-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.findutils
      pkgs.jq
      pkgs.typescript
    ];
    programs = builtins.toJSON (pkgs.lib.mapAttrs (_: package: "${package}") programs);
  }
  ''
    set -euo pipefail
    # The inventory rules of korri-plugin-dev (Core services/korrid/dev-plugin.sh).
    mapfile -t sources < <(cd ${folder} && find . -type f \
      \( -name '*.ts' -o -name '*.js' -o -name '*.mjs' -o -name '*.cjs' -o -name '*.json' \) \
      ! -path ./manifest.json -printf '%P\n' | LC_ALL=C sort)
    test -z "$(cd ${folder} && find . -name plugin.nix -o -name flake.nix)" ||
      { echo "${name}: a plugin folder has no plugin.nix or flake.nix (ADR 0107)" >&2; exit 1; }
    id=$(${pkgs.lib.getExe devDeclaration} --namespace @korri ${folder} "''${sources[@]}")
    test "$id" = "@korri:${name}"
    declared=$(${hostPackage}/bin/korri-publish dev-programs ${folder} "''${sources[@]}")
    jq -e --argjson built "$programs" \
      '[.programs[] | .nix.flake // empty | ltrimstr("../..#")] | sort == ($built | keys)' \
      <<<"$declared" >/dev/null ||
      { echo "${name}: plugin.ts names programs $(jq -c '[.programs[].nix.flake]' <<<"$declared"), the check builds $(jq -c keys <<<"$programs")" >&2; exit 1; }
    for program in $(jq -r '.programs | keys[]' <<<"$declared"); do
      attr=$(jq -r --arg p "$program" '.programs[$p].nix.flake | ltrimstr("../..#")' <<<"$declared")
      build=$(jq -r --arg a "$attr" '.[$a]' <<<"$programs")
      while IFS= read -r relative; do
        [[ -e "$build/$relative" ]] ||
          { echo "${name}: program $program has no $relative ($build)" >&2; exit 1; }
      done < <(jq -r --arg p "$program" '.programs[$p].paths[]' <<<"$declared")
    done
    mkdir -p work/plugins work/contracts/generated
    cp -R --no-preserve=mode ${folder} work/plugins/${name}
    cp -r ${contract}/. work/contracts/generated/
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/${name}/plugin.ts \
      ${pkgs.lib.concatMapStringsSep " " (entry: "plugins/${name}/${entry}") typecheck}
    for test in ${pkgs.lib.escapeShellArgs testFiles}; do
      if grep -q 'bun:test' "plugins/${name}/$test"; then
        bun test "plugins/${name}/$test"
      else
        bun "plugins/${name}/$test"
      fi
    done
    touch "$out"
  ''
