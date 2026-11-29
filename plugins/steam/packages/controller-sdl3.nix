# The SDL3 that Proton's winebus loads for controllers in the engine runner's
# FHS. winebus opens it by soname (libSDL3.so.0) and uses only its joystick,
# gamepad and haptic parts; the game reads Korri Seat's pads through it.
#
# Proton puts its own files/lib first on LD_LIBRARY_PATH, so every library
# SDL3 links comes from whatever that Proton build ships. nixpkgs' full SDL3
# links libxkbcommon, Wayland, X11 and audio libraries. Proton-CachyOS 11.0
# ships libxkbcommon 0.9.2, and SDL3 3.4 needs V_1.10.0, so winebus logged
# "Failed loading SDL3 library." and no game saw a controller (found on aka
# 2026-11-29 with Crypt of the NecroDancer).
#
# This build has no video, audio, tray or desktop backends and links only the
# C library, so no Proton build can shadow a library it needs. The joystick
# reads /dev/input itself: the session sets SDL_JOYSTICK_DISABLE_UDEV, so
# libudev is not needed. engine-check.nix's `controller-sdl3` check refuses a
# build that links anything else.
p:
(p.sdl3.override {
  alsaSupport = false;
  dbusSupport = false;
  drmSupport = false;
  ibusSupport = false;
  jackSupport = false;
  libdecorSupport = false;
  libudevSupport = false;
  libusbSupport = false;
  openglSupport = false;
  pipewireSupport = false;
  pulseaudioSupport = false;
  sndioSupport = false;
  traySupport = false;
  vulkanSupport = false;
  waylandSupport = false;
  x11Support = false;
}).overrideAttrs
  (old: {
    pname = "korri-controller-sdl3";
    cmakeFlags = (old.cmakeFlags or [ ]) ++ [
      (p.lib.cmakeBool "SDL_VIDEO" false)
      (p.lib.cmakeBool "SDL_RENDER" false)
      (p.lib.cmakeBool "SDL_GPU" false)
      (p.lib.cmakeBool "SDL_CAMERA" false)
      (p.lib.cmakeBool "SDL_AUDIO" false)
      (p.lib.cmakeBool "SDL_DIALOG" false)
      (p.lib.cmakeBool "SDL_TRAY" false)
      # The test programs need the parts turned off above.
      (p.lib.cmakeBool "SDL_TESTS" false)
      (p.lib.cmakeBool "SDL_INSTALL_TESTS" false)
    ];
    doCheck = false;
    # nixpkgs' installed tests go to this output; with no tests it is empty.
    postInstall = ''
      mkdir -p "$installedTests"
    '';
  })
