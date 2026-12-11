# @korri:cemu's plugin.ts launches through korrid's real sandbox with the
# `cemu` program (Core ADR 0107).
{
  pkgs,
  program,
  korridPackage,
}:
let
  folder = import ./launch-fixture.nix {
    inherit pkgs;
    name = "cemu";
    files."cemu/cemu" = "${program}/bin/cemu";
  };
  record = pkgs.writeShellScript "record-cemu-arguments" ''
    printf '%s\0' "$@" "$HOME" "$XDG_DATA_HOME" "$PWD"
  '';
in
pkgs.runCommand "korri-cemu-admission" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${../plugins/cemu/admission-check.py} ${folder} ${program} \
    ${korridPackage}/bin/korrid ${record}
  touch "$out"
''
