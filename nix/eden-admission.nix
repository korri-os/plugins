# @korri:eden's plugin.ts launches through korrid's real sandbox with the
# `eden` program (Core ADR 0107).
{
  pkgs,
  program,
  korridPackage,
}:
let
  folder = import ./launch-fixture.nix {
    inherit pkgs;
    name = "eden";
    files."eden/eden" = "${program}/bin/eden";
  };
  record = pkgs.writeShellScript "record-eden-arguments" ''
    printf '%s\0' "$@" "$HOME" "$XDG_DATA_HOME" "$PWD"
  '';
in
pkgs.runCommand "korri-eden-admission" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${../plugins/eden/admission-check.py} ${folder} ${program} \
    ${korridPackage}/bin/korrid ${record}
  touch "$out"
''
