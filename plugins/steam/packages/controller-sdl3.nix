# The SDL that Proton's winebus loads for controllers in the engine runner's
# FHS, as { sdl3, sdl2 } for one package set.
#
# winebus opens SDL2 by soname (libSDL2-2.0.so.0) and uses only its joystick,
# game controller and haptic parts; the game reads Korri Seat's pads through
# it. In nixpkgs, SDL2 is sdl2-compat, which loads SDL3 when it starts and
# prints "Failed loading SDL3 library." when SDL3 does not load.
#
# Proton puts its own files/lib first on LD_LIBRARY_PATH, so every library
# SDL links by soname comes from whatever that Proton build ships. nixpkgs'
# full SDL3 links libxkbcommon, Wayland, X11 and audio libraries, and its
# sdl2-compat finds that SDL3 through its RUNPATH. Proton-CachyOS 11.0 ships libxkbcommon 0.9.2,
# and SDL3 3.4 needs V_1.10.0, so SDL3 did not load and no game saw a
# controller (found on aka 2026-11-29 with Crypt of the NecroDancer).
#
# These builds have no video, audio, tray or desktop backends. SDL3 links only
# the C library; sdl2-compat links the C library and finds this SDL3 through
# its RUNPATH. Proton ships no libSDL3, so no Proton build can shadow a
# library either needs. The joystick code reads /dev/input itself: the session
# sets SDL_JOYSTICK_DISABLE_UDEV, so libudev is not needed.
# controller-sdl3-check.nix refuses a build that links anything else.
p:
let
  sdl3 =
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
      });
  sdl2 =
    # sdl2-compat needs X11's headers to build and links no X11 library.
    (p.sdl2-compat.override { inherit sdl3; }).overrideAttrs
      {
        pname = "korri-controller-sdl2-compat";
        # Its tests open windows, which this SDL3 cannot.
        doCheck = false;
      };
in
{
  inherit sdl3 sdl2;
}
