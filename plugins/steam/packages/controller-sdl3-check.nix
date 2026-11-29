# Refuses a controller SDL3 (controller-sdl3.nix) that links any library
# other than the C library's own. Proton puts its own files/lib first on the
# search path, so any other library SDL3 links can be one that an old Proton
# build shadows, and winebus then finds no controller. Every build of the
# engine runner's FHS has the 64-bit build, and x86_64 also the 32-bit one.
{ pkgs }:
let
  builds = [
    (import ./controller-sdl3.nix pkgs)
  ]
  ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isx86_64 (
    import ./controller-sdl3.nix pkgs.pkgsi686Linux
  );
in
pkgs.runCommand "korri-steam-controller-sdl3-check"
  {
    nativeBuildInputs = [ pkgs.binutils ];
  }
  ''
    allowed='^(libc\.so\.6|libm\.so\.6|libdl\.so\.2|libpthread\.so\.0|librt\.so\.1|ld-linux[-a-z0-9_.]*\.so\.[0-9]+)$'
    for lib in ${pkgs.lib.concatMapStringsSep " " (b: "${pkgs.lib.getLib b}/lib/libSDL3.so.0") builds}; do
      [[ -f "$(readlink -f "$lib")" ]] || { echo "missing: $lib" >&2; exit 1; }
      needed=$(readelf -d "$lib" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')
      echo "$lib needs: $(tr '\n' ' ' <<<"$needed")"
      while read -r name; do
        [[ -z "$name" ]] && continue
        if ! grep -Eq "$allowed" <<<"$name"; then
          echo "controller SDL3 links $name, which a Proton build can shadow: $lib" >&2
          exit 1
        fi
      done <<<"$needed"
      # winebus asks for these symbols (dlls/winebus.sys/bus_sdl.c).
      for symbol in SDL_Init SDL_OpenJoystick SDL_OpenGamepad SDL_OpenHapticFromJoystick SDL_WaitEventTimeout; do
        readelf --dyn-syms --wide "$lib" | grep -Eq " $symbol(@|\$)" ||
          { echo "controller SDL3 lacks $symbol: $lib" >&2; exit 1; }
      done
    done
    touch "$out"
  ''
