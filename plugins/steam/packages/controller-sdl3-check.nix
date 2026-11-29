# Refuses a controller SDL (controller-sdl3.nix) that a Proton build can
# break. Proton puts its own files/lib first on the search path, so any
# library SDL links by soname can be one an old Proton build shadows, and
# winebus then finds no controller.
#
# 1. SDL3 may link only the C library; sdl2-compat only the C library and
#    libSDL3.so.0, and its RUNPATH must hold the controller SDL3.
# 2. Each SDL2 is opened the way winebus opens it, with a folder of broken
#    files named like the libraries a full SDL would load first on
#    LD_LIBRARY_PATH, and SDL_Init(GAMECONTROLLER | HAPTIC) must succeed.
# 64-bit on every system; x86_64 also checks the 32-bit build by its ELF.
{ pkgs }:
let
  lib = pkgs.lib;
  native = import ./controller-sdl3.nix pkgs;
  builds = [
    native
  ]
  ++ lib.optional pkgs.stdenv.hostPlatform.isx86_64 (import ./controller-sdl3.nix pkgs.pkgsi686Linux);
  pairs = lib.concatMapStringsSep " " (
    b: "${lib.getLib b.sdl3}/lib/libSDL3.so.0:${lib.getLib b.sdl2}/lib/libSDL2-2.0.so.0"
  ) builds;
in
pkgs.runCommand "korri-steam-controller-sdl3-check"
  {
    nativeBuildInputs = [
      pkgs.binutils
      pkgs.python3
    ];
  }
  ''
    libc='libc\.so\.6|libm\.so\.6|libdl\.so\.2|libpthread\.so\.0|librt\.so\.1|ld-linux[-a-z0-9_.]*\.so\.[0-9]+'
    needs() { readelf -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'; }
    only() {
      local file=$1 allowed=$2 name
      echo "$file needs: $(needs "$file" | tr '\n' ' ')"
      while read -r name; do
        [[ -z "$name" ]] && continue
        grep -Eqx "$allowed" <<<"$name" || {
          echo "controller SDL links $name, which a Proton build can shadow: $file" >&2
          exit 1
        }
      done < <(needs "$file")
    }
    for pair in ${pairs}; do
      sdl3=''${pair%%:*} sdl2=''${pair#*:}
      only "$sdl3" "$libc"
      only "$sdl2" "$libc|libSDL3\.so\.0"
      runpath=$(readelf -d "$sdl2" | sed -n 's/.*(RUNPATH).*\[\(.*\)\]/\1/p')
      grep -qF "$(dirname "$(readlink -f "$sdl3")")" <<<"$runpath" || {
        echo "sdl2-compat's RUNPATH ($runpath) lacks the controller SDL3: $sdl2" >&2
        exit 1
      }
    done

    # Broken stand-ins for what a full SDL loads: if this SDL asked for any of
    # them, the loader would take the empty file and fail.
    mkdir decoy
    for name in libxkbcommon.so.0 libX11.so.6 libX11-xcb.so.1 libxcb.so.1 \
      libwayland-client.so.0 libudev.so.1 libdbus-1.so.3 libasound.so.2 \
      libpulse.so.0 libusb-1.0.so.0 libdecor-0.so.0 libvulkan.so.1 libGL.so.1; do
      : > "decoy/$name"
    done
    LD_LIBRARY_PATH="$PWD/decoy" SDL_JOYSTICK_DISABLE_UDEV=1 python3 - ${lib.getLib native.sdl2}/lib/libSDL2-2.0.so.0 <<'EOF'
    import ctypes, sys
    sdl = ctypes.CDLL(sys.argv[1])
    sdl.SDL_GetError.restype = ctypes.c_char_p
    # SDL2's SDL_INIT_GAMECONTROLLER | SDL_INIT_HAPTIC, as winebus calls it.
    if sdl.SDL_Init(0x2000 | 0x1000) != 0:
        sys.exit("SDL_Init failed: %s" % sdl.SDL_GetError().decode())
    print("SDL2 over the controller SDL3: SDL_Init ok, joysticks:", sdl.SDL_NumJoysticks())
    EOF
    touch "$out"
  ''
