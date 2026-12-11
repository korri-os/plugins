# The @korri:bitsybox folder's plugin.ts launches its `bitsybox` program
# through korrid's real sandbox, and the engine runs a fixture.
# nix/folder-check.nix admits the folder.
{
  pkgs,
  program,
  contract,
  korridPackage,
}:
let
  # The folder's source as a device holds it: plugin.ts, no game.
  folder = import ../../nix/launch-fixture.nix {
    inherit pkgs;
    name = "bitsybox";
    files."bitsybox/bitsybox" = "${program}/bin/bitsybox";
  };
  recordArguments = pkgs.writeShellScript "record-bitsybox-launch" ''
    printf '%s\0' "$@" "$PWD"
  '';
in
pkgs.runCommand "korri-bitsybox-plugin-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.typescript
      pkgs.python3
      pkgs.xvfb-run
      pkgs.xdotool
      pkgs.stdenv.cc
      pkgs.pkg-config
    ];
    buildInputs = [ pkgs.SDL2 ];
  }
  ''
    cc -shared -fPIC ${./start-button-probe.c} \
      $(pkg-config --cflags sdl2) -pthread -ldl -o "$PWD/start-button-probe.so"
    startProbe="$PWD/start-button-probe.so"
    mkdir -p work/plugins/bitsybox work/contracts/generated
    cp ${./plugin.ts} work/plugins/bitsybox/plugin.ts
    cp -r ${contract}/. work/contracts/generated/
    cp ${./launch.test.ts} work/plugins/bitsybox/launch.test.ts
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/bitsybox/plugin.ts
    bun plugins/bitsybox/launch.test.ts ${folder} ${program} \
      ${korridPackage}/bin/korrid ${recordArguments}
    xvfb-run -a python3 ${./runtime.test.py} ${folder} ${program} ${pkgs.stdenv.hostPlatform.system} \
      ${korridPackage}/bin/korrid ${./fixture.bitsy} "$startProbe"
    touch "$out"
  ''
