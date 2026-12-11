# The `proton` program of the @korri:proton plugin folder (Core ADR 0107).
# plugin.ts declares the cachyos artifact and names `proton/cachyos-unpack` as
# its unpack program. The tool itself is not
# in the closure: korrid downloads the release plugin.ts pins into its cache
# and runs cachyos-unpack on it.
{ pkgs, protonToolName }:
let
  compatibilitytool = pkgs.runCommand "korri-proton-cachyos-compatibilitytool" { } ''
    mkdir -p "$out/share"
    substitute ${./cachyos/compatibilitytool.vdf} "$out/share/compatibilitytool.vdf" \
      --replace-fail @toolName@ ${pkgs.lib.escapeShellArg protonToolName}
  '';
  unpack = pkgs.writeShellApplication {
    name = "cachyos-unpack";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gnutar
      xz
    ];
    text =
      pkgs.lib.replaceStrings
        [ "@compatibilitytool@" ]
        [ "${compatibilitytool}/share/compatibilitytool.vdf" ]
        (builtins.readFile ./cachyos/unpack.sh);
  };
in
# cachyos-unpack installs compatibilitytool.vdf from its own closure.
pkgs.runCommand "korri-proton-program" { } ''
  mkdir -p "$out/bin"
  ln -s ${unpack}/bin/cachyos-unpack "$out/bin/cachyos-unpack"
''
