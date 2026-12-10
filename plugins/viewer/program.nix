# The `viewer` program of the @korri:viewer plugin folder (Korri ADR 0107,
# 0117). `viewer` is clients/viewer/default.nix from the Korri input, built
# with this repository's package set (ADR 0061). The binary is GPL-3; its
# corresponding source travels in the same closure, as share/source
# (ADR 0059).
{ pkgs, viewer }:
let
  identityBootstrap = pkgs.writeScriptBin "korri-viewer-identity-bootstrap" ''
    #!${pkgs.python3}/bin/python3
    ${builtins.readFile ./identity-bootstrap.py}
  '';
in
pkgs.runCommand "korri-viewer-program" { passthru = { inherit viewer; }; } ''
  mkdir -p "$out/bin" "$out/share/korri-viewer" "$out/share/moonlight" "$out/lib/systemd/system"
  ln -s ${viewer.package}/bin/korri-viewer "$out/bin/korri-viewer"
  ln -s ${identityBootstrap}/bin/korri-viewer-identity-bootstrap "$out/bin/"
  ln -s ${pkgs.coreutils}/bin/install ${pkgs.coreutils}/bin/sleep "$out/bin/"
  ln -s ${viewer.package}/share/moonlight/korri-inputplumber-gamecontrollerdb.txt "$out/share/moonlight/"
  # korrid refuses this plugin unless these bytes equal its own copy.
  cp ${viewer.package}/share/korri-viewer/viewer.ts "$out/share/korri-viewer/viewer.ts"
  ln -s ${viewer.correspondingSource} "$out/share/source"
  cp ${./korri-viewer-setup.service} "$out/lib/systemd/system/korri-viewer-setup.service"
''
