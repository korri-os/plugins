# The Steam plugin's engine runner (P/engine) native files (ADR 0083): korri-steam-host
# built from an engine map, its start wrapper, the session program, and the
# Steam FHS they run games and the engine in.
#
# `engineMap` is the flake input `steam-engine-map`: a folder with one
# `<system>/engine.map` per system. The public default
# (plugins/steam/engine-host/map) is empty; a host built from it reports
# engine_map_missing. A real build overrides the input on aka with
# `--override-input steam-engine-map path:/var/lib/korri-private/steam-engine/<version>`.
{
  pkgs,
  engineMap,
  settings,
  helpers,
}:
let
  lib = pkgs.lib;
  # Valve's names for the engine package's folder and for the link Proton's
  # lsteamclient reads, per platform. The x86_64 package also holds the
  # 32-bit library.
  valve =
    if pkgs.stdenv.hostPlatform.isAarch64 then
      {
        engineFolder = "linuxarm64";
        sdkLink = "sdkarm64";
        otherEngineFolder = "";
        otherSdkLink = "";
        engineLibraryPath = "$steam/linuxarm64";
      }
    else
      {
        engineFolder = "linux64";
        sdkLink = "sdk64";
        otherEngineFolder = "linux32";
        otherSdkLink = "sdk32";
        engineLibraryPath = "$steam/linux64:$steam/linux32";
      };
  host = import ./engine-host.nix { inherit pkgs engineMap; };
  steps = import ./session-steps.nix {
    inherit pkgs;
    runner = "engine";
  };
  # The client runner's FHS rootfs with its own run script: run the command
  # given. It runs the engine host, native Linux games and the Steam Linux
  # Runtime's entry point. Proton runs inside that runtime (the
  # `steam-runtime` artifact), never against this FHS's libraries.
  fhs = import ./steam-korri/fhs.nix {
    inherit pkgs helpers;
    name = "korri-steam-engine-fhs";
    executableName = "korri-steam-engine-fhs";
    runScript = pkgs.writeShellScript "korri-steam-engine-run" ''exec "$@"'';
    # x86_64: Proton starts a 32-bit Windows game with its 32-bit loader
    # (files/lib/wine/i386-unix), which loads the 32-bit lsteamclient.so and
    # Valve's linux32/steamclient.so; a 32-bit Linux game is a 32-bit program
    # too. All of them need the 32-bit libraries. On aarch64 the x86 libraries
    # come from the FEX rootfs.
    multiArch = pkgs.stdenv.hostPlatform.isx86_64;
  };
  replace =
    file: values:
    lib.replaceStrings (map (name: "@${name}@") (builtins.attrNames values)) (builtins.attrValues values) (
      builtins.readFile file
    );
  hostRun = pkgs.writeShellApplication {
    name = "korri-steam-host";
    runtimeInputs = with pkgs; [
      acl
      coreutils
      findutils
      util-linux
    ];
    text = replace ../engine/host-run.sh {
      fhs = "${fhs}";
      host = "${host}";
      settings = "${settings}";
      inherit (valve)
        engineFolder
        sdkLink
        otherEngineFolder
        otherSdkLink
        ;
    };
  };
  session = pkgs.writeShellApplication {
    name = "steam-engine-session";
    # The session decides on each failed step itself; it reports a refusal
    # through systemd-notify before it exits.
    bashOptions = [
      "nounset"
      "pipefail"
    ];
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gnused
      jq
      python3
      systemd
      util-linux
    ];
    text = ''
      if [[ "$#" != 1 || ! "$1" =~ ^[1-9][0-9]*$ ]]; then
        echo 'usage: steam-engine-session <appid>' >&2
        exit 2
      fi
      for name in STEAM_ENGINE_HOME KORRI_STEAM_ENGINE_CHANNEL KORRI_PROTON_CACHYOS KORRI_STEAM_LEGACYCOMPAT KORRI_STEAM_RUNTIME; do
        if [[ "''${!name:-}" != /* || ! -d "''${!name}" ]]; then
          echo "steam-engine-session: $name must be an existing absolute directory" >&2
          exit 2
        fi
      done
    ''
    + replace ../engine/session.sh {
      fhs = "${fhs}";
      steps = "${steps}";
      launchEntry = "${../engine/launch-entry.py}";
      placeholder = "${../engine/x-placeholder.py}";
      inherit (valve) engineLibraryPath sdkLink;
    };
  };
  # The legacycompat artifact's unpack program (korri#589): korrid runs it on
  # Valve's verified bins_misc package in its unpack sandbox.
  legacycompatUnpack = pkgs.writeShellApplication {
    name = "steam-legacycompat-unpack";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      exec python3 ${../engine/legacycompat-unpack.py} "$@"
    '';
  };
  # The steam-runtime artifact's unpack program: korrid runs it on Valve's
  # verified Steam Linux Runtime image in its unpack sandbox.
  runtimeUnpack = pkgs.writeShellApplication {
    name = "steam-runtime-unpack";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
      gnutar
      xz
    ];
    text = builtins.readFile ../engine/runtime-unpack.sh;
  };
in
{
  inherit
    host
    hostRun
    session
    legacycompatUnpack
    runtimeUnpack
    fhs
    steps
    ;
}
