# Winebus's controller start inside the Steam Linux Runtime (korri ADR 0083).
#
# Proton puts its own files/lib first on the search path, and winebus then
# opens libSDL2-2.0.so.0 for controllers. In the engine runner that SDL2 is
# the runtime's, beside the libraries Proton was built with. Before the
# runtime, Korri's FHS SDL3 met Proton's libxkbcommon 0.9.2 and failed, and
# every game had no controllers (plugins 0229a2f, ba1f3d0).
#
# This check loads the pinned runtime's SDL2 with the pinned Proton's
# libraries first on LD_LIBRARY_PATH, as winebus does, and requires
# SDL_Init(GAMECONTROLLER | HAPTIC) to succeed. It has no pads: the device
# proof is the session's "controllers in the runtime" log line.
#
# The pins are plugin.ts's own; the check refuses if they differ.
{ pkgs }:
let
  lib = pkgs.lib;
  aarch64 = pkgs.stdenv.hostPlatform.isAarch64;
  triplet = if aarch64 then "aarch64-linux-gnu" else "x86_64-linux-gnu";
  runtime =
    if aarch64 then
      {
        url = "https://repo.steampowered.com/steamrt4/images/4.0.20261021.265997/SteamLinuxRuntime_4-arm64.tar.xz";
        sha256 = "a6a6a6e915486bc54563acb18228952008c76645db97d3e555a1f690d7455061";
      }
    else
      {
        url = "https://repo.steampowered.com/steamrt4/images/4.0.20261021.265997/SteamLinuxRuntime_4.tar.xz";
        sha256 = "aa9dd1aab2173e65b631faae34b85e2c17fe323d941013154ddd2e1dce8a0910";
      };
  proton =
    if aarch64 then
      {
        url = "https://github.com/CachyOS/proton-cachyos/releases/download/cachyos-11.0-20260601-slr/proton-cachyos-11.0-20260601-slr-arm64.tar.xz";
        sha256 = "6793a697c8153626a9c01fcd212aae972bd1596a1d13d482620f64abf5fc69d9";
      }
    else
      {
        url = "https://github.com/CachyOS/proton-cachyos/releases/download/cachyos-11.0-20260601-slr/proton-cachyos-11.0-20260601-slr-x86_64.tar.xz";
        sha256 = "3766dc078be868536546903243a36f0c2c3fb52c1f0b9b475ee20f574fa9b99b";
      };
in
pkgs.runCommand "korri-steam-runtime-sdl-check"
  {
    nativeBuildInputs = with pkgs; [
      gnutar
      python3
      xz
    ];
    runtimeImage = pkgs.fetchurl runtime;
    protonImage = pkgs.fetchurl proton;
  }
  ''
    # plugin.ts builds the URL from the version and the file name.
    for pin in ${
      lib.escapeShellArgs [
        (baseNameOf (dirOf runtime.url))
        "/${baseNameOf runtime.url}"
        runtime.sha256
      ]
    }; do
      grep -qF "$pin" ${../plugin.ts} || {
        echo "plugins/steam/plugin.ts no longer pins $pin" >&2; exit 1; }
    done
    for pin in ${lib.escapeShellArgs [ proton.url proton.sha256 ]}; do
      grep -qF "$pin" ${../../proton/plugin.ts} || {
        echo "plugins/proton/plugin.ts no longer pins $pin" >&2; exit 1; }
    done

    mkdir runtime proton
    tar -xJf "$runtimeImage" -C runtime --wildcards '*/files/lib/*' '*/files/bin/python3*'
    tar -xJf "$protonImage" -C proton --wildcards '*/files/lib/${triplet}/*'
    runtime_libs=$(echo runtime/*/steamrt*_platform_*/files/lib/${triplet})
    proton_libs=$(echo proton/*/files/lib/${triplet})
    # The image holds versioned files only; pressure-vessel's ldconfig makes
    # the soname links in the container. Make them here the same way.
    chmod -R u+w runtime
    ${pkgs.glibc.bin}/bin/ldconfig -n "$runtime_libs"
    test -e "$runtime_libs/libSDL2-2.0.so.0" || {
      echo "the runtime has no libSDL2-2.0.so.0" >&2; ls "$runtime_libs" | grep -i sdl >&2; exit 1; }
    # The libraries Proton ships that the runtime also has: the ones that
    # broke the FHS. Listed for the log.
    echo "Proton's libraries the runtime also has:"
    for f in "$proton_libs"/*.so.*; do
      [[ -e "$runtime_libs/''${f##*/}" ]] && echo "  ''${f##*/}"
    done

    # The runtime's own loader, C library and Python, as in the container:
    # Nix's C library must not meet the runtime's libraries in one process.
    # libpulse finds libpulsecommon through an absolute /usr RUNPATH, which
    # holds only in the container; name that folder here.
    files=$(dirname "$(dirname "$runtime_libs")")
    loader=$(echo "$runtime_libs"/ld-linux*.so.*)
    SDL_JOYSTICK_DISABLE_UDEV=1 PYTHONHOME="$PWD/$files" \
      "$loader" --library-path "$PWD/$proton_libs:$PWD/$runtime_libs:$PWD/$runtime_libs/pulseaudio" \
      "$files/bin/"python3.* - "$PWD/$runtime_libs/libSDL2-2.0.so.0" <<'EOF'
    import ctypes, sys
    sdl = ctypes.CDLL(sys.argv[1])
    sdl.SDL_GetError.restype = ctypes.c_char_p
    # SDL2's SDL_INIT_GAMECONTROLLER | SDL_INIT_HAPTIC, as winebus calls it.
    if sdl.SDL_Init(0x2000 | 0x1000) != 0:
        sys.exit("SDL_Init failed: %s" % sdl.SDL_GetError().decode())
    print("the runtime's SDL2 with Proton's libraries first: SDL_Init ok")
    EOF
    touch "$out"
  ''
