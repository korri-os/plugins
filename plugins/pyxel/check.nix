# The @korri:pyxel folder's launch refusals and its `pyxel` program running a
# real multi-module .pyxapp. nix/folder-check.nix admits the folder.
{
  pkgs,
  program,
  contract,
}:
let
  probe = import ./probe.nix { inherit pkgs; };
  # The folder's source as a device holds it.
  folder = import ../../nix/launch-fixture.nix {
    inherit pkgs;
    name = "pyxel";
    files."pyxel/pyxel" = "${program}/bin/korri-pyxel";
  };
in
pkgs.runCommand "korri-pyxel-native-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.typescript
      pkgs.pkg-config
      pkgs.stdenv.cc
      pkgs.python3
      pkgs.xvfb-run
      pkgs.xdotool
    ];
    buildInputs = [ pkgs.SDL2 ];
  }
  ''
    export HOME="$TMPDIR/home"
    export KORRI_NATIVE_PROOF_DIR="$TMPDIR/native-proof"
    mkdir -p "$HOME" work/plugins/pyxel work/contracts/generated
    cp ${./plugin.ts} work/plugins/pyxel/plugin.ts
    cp -r ${contract}/. work/contracts/generated/
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler work/plugins/pyxel/plugin.ts
    cp ${./launch.test.ts} work/plugins/pyxel/launch.test.ts
    bun ./work/plugins/pyxel/launch.test.ts "$PWD/plans" ${program}/bin/unused
    # Test producer only; never in the game/plugin closure. Keep SDL loaded for
    # Python's later dynamic import, then push Start after the real window exists.
    cc -shared -fPIC ${../bitsybox/start-button-probe.c} \
      $(pkg-config --cflags sdl2) -Wl,--no-as-needed $(pkg-config --libs sdl2) -pthread -ldl -o "$PWD/start-probe.so"
    export KORRI_START_PROBE="$PWD/start-probe.so"
    xvfb-run -a python3 ${./.}/window.test.py
    ${probe}/bin/korri-pyxel-native-probe ${folder} ${program}
    test -s "$KORRI_NATIVE_PROOF_DIR/pyxel.png"
    touch "$out"
  ''
