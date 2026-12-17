# The `gamescope` program of the @korri:gamescope folder: the built
# Gamescope has the version, flags and patches the modifier relies on, and
# the display-change hook passes its tests. nix/folder-check.nix admits the
# folder and runs compose.test.ts.
{
  pkgs,
  program,
}:
let
  # The option table as built: upstream source plus every package patch.
  inherit (program) gamescopePackage;
  patchedSource = pkgs.applyPatches {
    name = "gamescope-${gamescopePackage.version}-patched-source";
    inherit (gamescopePackage) src patches;
  };
in
pkgs.runCommand "korri-gamescope-program-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.python3
      pkgs.stdenv.cc
    ];
  }
  ''
    test -x ${program}/bin/gamescope
    test -x ${program}/bin/gamescope-display-change
    ${gamescopePackage}/bin/gamescope --version 2> version.txt
    grep -F '${gamescopePackage.version}' version.txt
    ${gamescopePackage}/bin/gamescope --help > help.txt 2>&1
    for flag in backend fullscreen expose-wayland; do
      grep -F -- "--$flag" help.txt
    done
    mkdir -p work/plugins/gamescope
    cp ${../plugins/gamescope/plugin.ts} work/plugins/gamescope/plugin.ts
    cp ${../plugins/gamescope/compose.ts} work/plugins/gamescope/compose.ts
    cp ${../plugins/gamescope/display-change.sh} work/plugins/gamescope/display-change.sh
    cp ${../plugins/gamescope/test-display-change.py} work/plugins/gamescope/test-display-change.py
    cd work
    python3 plugins/gamescope/test-display-change.py
    cp ${./gamescope-options-check.ts} gamescope-options-check.ts
    bun gamescope-options-check.ts ${patchedSource}/src/main.cpp ${gamescopePackage}/bin/gamescope
    # korri#643: the command line's --framerate-limit survives every paint
    # (0009). README.md has the measurement; it needs a GPU and a compositor.
    grep -F 'g_nSteamCompMgrTargetFPS = g_nCommandLineTargetFPS;' ${patchedSource}/src/steamcompmgr.cpp
    # 0010: NPU interpolation is off by default; its policy engages only at
    # about 30 fps and falls back on misses. The npud path needs the phone.
    grep -F -- '--npu-interpolate' ../help.txt
    grep -F 'bool g_bNpuInterpolate = false;' ${patchedSource}/src/npu_interp.cpp
    c++ -std=c++20 -Wall -Wextra -Werror -I${patchedSource}/src \
      ${../plugins/gamescope/tests/npu-interp-policy.cpp} -o npu-interp-policy
    ./npu-interp-policy
    # The client uses no QNN header; only npud's MIT wire protocol is vendored.
    if grep -rl -E 'include .Qnn|QnnInterface|QNN_API' ${patchedSource}/src; then exit 1; fi
    grep -F 'MIT License' ${patchedSource}/src/npud-proto.h
    touch "$out"
  ''
