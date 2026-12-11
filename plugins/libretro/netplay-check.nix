# Focused producer gate: actual installed declarations, independent native ABI
# probe, generator boundary tests and the helper's pinned launch contract.
{
  pkgs,
  cores,
  launchFixture,
  contract,
}:
let
  snes = launchFixture "snes9x2010";
  other = launchFixture "fake08";
in
pkgs.runCommand "korri-libretro-netplay-check"
  {
    nativeBuildInputs = [
      pkgs.buildPackages.python3
      pkgs.buildPackages.bun
      pkgs.buildPackages.typescript
      pkgs.buildPackages.stdenv.cc
    ];
  }
  ''
    # Like RetroArch (and Python), supply libm symbols used by some cores.
    cc -Wall -Wextra -Werror ${./system-info-check.c} \
      -Wl,--no-as-needed -lm -ldl -o system-info-check
    bun ${./netplay-check.ts} ${snes} ${other} "$PWD/system-info-check" \
      ${cores.snes9x2010.coreInfo}
    cp ${./generate-netplay.py} generate-netplay.py
    cp ${./test_generate_netplay.py} test_generate_netplay.py
    python3 test_generate_netplay.py

    mkdir -p work/plugins/libretro work/contracts/generated
    cp ${snes}/*.ts work/plugins/libretro/
    mv work/plugins/libretro/plugin.ts work/plugins/libretro/snes9x2010.ts
    cp ${other}/plugin.ts work/plugins/libretro/fake08.ts
    cp -r ${contract}/. work/contracts/generated/
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/libretro/*.ts
    touch "$out"
  ''
