# The `fex` program of the @korri:fex plugin folder (Core ADR 0107). plugin.ts
# declares the rootfs artifact and names `fex/fex-unpack` as its unpack
# program; a runner that names the artifact reads `fex/config`. The rootfs is
# not in the closure: korrid downloads the files plugin.ts pins into its cache
# and runs fex-unpack on them.
{ pkgs }:
let
  unpack = pkgs.writeShellApplication {
    name = "fex-unpack";
    runtimeInputs = with pkgs; [
      coreutils
      gnutar
      squashfsTools
      zstd
    ];
    text = builtins.readFile ./rootfs/unpack.sh;
  };
  config = pkgs.runCommand "korri-fex-config" { } ''
    mkdir -p "$out/share"
    cp -r ${./config} "$out/share/fex-emu"
  '';
in
pkgs.runCommand "korri-fex-program" { } ''
  mkdir -p "$out/bin" "$out/share"
  ln -s ${unpack}/bin/fex-unpack "$out/bin/fex-unpack"
  ln -s ${config}/share/fex-emu "$out/share/fex-emu"
''
