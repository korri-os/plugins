# The client runner's FHS (runScript steam-guest-run). The engine runner reuses
# the same rootfs with its own name, run script and extra packages
# (packages/engine.nix).
{
  pkgs,
  helpers,
  name ? "korri-steam-arm64-fhs",
  executableName ? "steam-arm64-fhs",
  runScript ? "${helpers}/bin/steam-guest-run",
  extraMultiPkgs ? (_: [ ]),
  # The SDL2 that Proton's winebus opens (libSDL2-2.0.so.0), per package set.
  sdl2 ? (p: p.sdl2-compat),
  # Also the 32-bit build of every `multiPkgs` library (x86_64 only).
  multiArch ? false,
}:
pkgs.buildFHSEnv {
  inherit
    name
    executableName
    runScript
    multiArch
    ;
  privateTmp = true;
  includeClosures = true;

  # FEX runs x86 Steam Runtime helpers on arm64 only. The publisher also
  # builds x86_64 outputs, where Valve's arm64 client cannot run at all.
  targetPkgs =
    p:
    with p;
    [
      bash
      bubblewrap
      coreutils
      curl
      dbus
      file
      findutils
      gawk
      glibc.bin
      gnugrep
      gnused
      gnutar
      gzip
      lsb-release
      lsof
      pciutils
      python3
      util-linux
      usbutils
      xdg-utils
      xorg.xrandr
      xz
      zenity
    ]
    ++ lib.optional stdenv.hostPlatform.isAarch64 fex;

  multiPkgs =
    p: with p; [
      alsa-lib
      at-spi2-core
      cairo
      cups.lib
      curl
      dbus.lib
      expat
      fontconfig
      freetype
      fribidi
      gdk-pixbuf
      glib
      glibc
      gtk2
      harfbuzz
      libcap
      libdrm
      libgbm
      libGL
      libpulseaudio
      libudev0-shim
      libva
      libxcrypt
      libxkbcommon
      libxml2
      networkmanager
      nspr
      nss
      openal
      openssl
      pango
      pipewire
      (sdl2 p)
      sqlite
      udev
      vulkan-loader
      wayland
      xorg.libICE
      xorg.libSM
      xorg.libX11
      xorg.libXcomposite
      xorg.libXcursor
      xorg.libXdamage
      xorg.libXext
      xorg.libXfixes
      xorg.libXi
      xorg.libXinerama
      xorg.libXrandr
      xorg.libXrender
      xorg.libXScrnSaver
      xorg.libXtst
      xorg.libxcb
      xorg.libxshmfence
      zlib
    ]
    ++ extraMultiPkgs p;

  profile = ''
    unset GIO_EXTRA_MODULES
  '';

  # Steam expects /sbin/ldconfig to exist. Copy rather than symlink to avoid
  # nested-runtime symlink loops, matching nixpkgs' Steam FHS wrapper.
  extraBuildCommands = ''
    cp -f $out/usr/{bin,sbin}/ldconfig
  '';

  extraBwrapArgs = [
    "--bind-try"
    "/tmp/dumps"
    "/tmp/dumps"
  ];
}
