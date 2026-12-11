# The FAKE-08 core's generated folder (Core ADR 0107, option B2), through
# its launch fixture: the folder's sources and its program's files.
{
  pkgs,
  fixture,
  core,
  contract,
}:
let
  saveStateCheck = import ./save-state-check.nix { inherit pkgs core; };
in
pkgs.runCommand "korri-fake08-package-check"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.bun
      pkgs.typescript
    ];
  }
  ''
    test -e ${saveStateCheck}
    python3 ${./core-check.py} ${core}/lib/retroarch/cores/fake08_libretro.so
    # Typecheck the actual generated plugin, shared helper and pinned settings.
    mkdir -p work/plugins/libretro work/contracts/generated
    cp ${fixture}/*.ts work/plugins/libretro/
    cmp ${./../retroarch.ts} ${fixture}/retroarch.ts
    cp -r ${contract}/. work/contracts/generated/
    tsc --strict --noEmit --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler work/plugins/libretro/*.ts
    bun ${./plugin-check.ts} ${fixture}
    cmp ${core.src}/LICENSE.MD ${core}/share/doc/libretro-fake08/LICENSE.MD
    test -s ${core}/share/doc/libretro-fake08/original-notices/libs/z8lua/eris.c
    test -s ${core}/share/doc/libretro-fake08/original-notices/libs/simpleini/ConvertUTF.h
    notices=${core}/share/doc/libretro-fake08/original-notices
    # Standalone licenses omit notices in the actual linked sources. Preserve
    # every byte, including miniz's Raiber MIT and public-domain sections and
    # LodePNG's newer copyright, in both native outputs.
    for file in libs/miniz/miniz.c libs/lodepng/lodepng.cpp libs/lodepng/lodepng.h; do
      cmp ${core.src}/"$file" "$notices/$file"
    done
    grep -Fq 'Copyright 2016 Martin Raiber' "$notices/libs/miniz/miniz.c"
    grep -Fq 'The above copyright notice and this permission notice shall be included in' \
      "$notices/libs/miniz/miniz.c"
    grep -Fq 'This is free and unencumbered software released into the public domain.' \
      "$notices/libs/miniz/miniz.c"
    grep -Fq '<http://unlicense.org/>' "$notices/libs/miniz/miniz.c"
    for file in lodepng.cpp lodepng.h; do
      grep -Fq 'Copyright (c) 2005-2020 Lode Vandevenne' "$notices/libs/lodepng/$file"
      grep -Fq 'This notice may not be removed or altered from any source' \
        "$notices/libs/lodepng/$file"
    done
    cmp ${./eris-save-states.patch} ${core}/share/doc/libretro-fake08/patches/eris-save-states.patch
    cmp ${./libretro-autoload-state.patch} ${core}/share/doc/libretro-fake08/patches/libretro-autoload-state.patch
    manifest=${core}/nix-support/libretro-fake08/manifest.txt
    grep -Fxq 'patch=eris-save-states.patch' "$manifest"
    grep -Fxq 'patch-head=0c958a84f433fb2ced1377d1387d63952523bfb7' "$manifest"
    grep -Fxq 'patch-status=unmerged' "$manifest"
    grep -Fxq 'patch=libretro-autoload-state.patch' "$manifest"
    grep -Fxq 'patch-origin=Korri' "$manifest"
    # Deliberately small installed shape. Do not ship upstream sample/platform art.
    test "$(find ${core}/lib -type f | wc -l)" -eq 2
    test ! -d ${core}/bin
    touch "$out"
  ''
