{
  korri,
  nixpkgs,
  nixpkgs-held,
  nixpkgs-eden,
  flake-utils,
  steam-engine-map,
  # The Korri tree korri-player's treaty comes from. It is the Core input
  # unless the flake passes another (DEV: the unlanded listening branch).
  korri-listening ? korri,
  gitConfigFile ? null,
}:
flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" ] (
  system:
  let
    packageSet =
      source:
      let
        canonicalPkgs = import source {
          inherit system;
          config.allowUnfree = true;
        };
      in
      if gitConfigFile == null then
        canonicalPkgs
      else
        import source {
          inherit system;
          config = {
            allowUnfree = true;
            inherit gitConfigFile;
          };
          # Sunshine approves and records the exact upstream drv, not only its
          # output. Keep that guarded base intact; custom fetches still use CI.
          overlays = [ (_: _: { sunshine = canonicalPkgs.sunshine; }) ];
        };
    pkgs = packageSet nixpkgs;
    pluginContract = import ./plugin-contract.nix {
      inherit pkgs;
      contract = korri.lib.${system}.pluginContract;
      surface = korri + "/contracts/generated/surface.ts";
      settings = korri.lib.${system}.pluginSettingsContract;
    };
    # Temporary split (see flake.nix): every Cemu output builds from the held
    # nixpkgs revision.
    heldPkgs = packageSet nixpkgs-held;
    sunshine = import ../services/sunshine { inherit pkgs system; };
    # Korri ADR 0112: the player program of plugins/player. Only the treaty
    # crate enters the build, not the whole Korri tree.
    korriPlayer = import ../services/korri-player/package.nix {
      inherit pkgs;
      treaty = builtins.path {
        name = "korri-player-treaty";
        path = korri-listening + "/contracts/player";
      };
    };
    # Korri ADR 0123: the video player program of plugins/player, with the
    # same treaty crate.
    korriVideoPlayer = import ../services/korri-video-player/package.nix {
      inherit pkgs;
      treaty = builtins.path {
        name = "korri-player-treaty";
        path = korri-listening + "/contracts/player";
      };
    };
    # ADR 0099: the Rust viewer is the only client. Both systems build its
    # program: the AYN Thor streams with the aarch64 one (stateful V4L2 on
    # the SM8550 Iris decoder, korri#707). It builds on an aarch64 builder,
    # never on a device.
    viewer = import "${korri}/clients/viewer" { inherit pkgs; };
    # Core ADR 0117: SSH, Sunshine, Tailscale and the viewer are plugin
    # folders. Each names one program, built here; `korri-plugin-dev
    # --install @korri plugins/<name>` resolves it for a device.
    viewerProgram = import ../plugins/viewer/program.nix { inherit pkgs viewer; };
    hasViewer = pkgs.stdenv.hostPlatform.isx86_64 || pkgs.stdenv.hostPlatform.isAarch64;
    sshProgram = import ../plugins/ssh/program.nix { inherit pkgs; };
    sunshineProgram = import ../plugins/sunshine/program.nix {
      inherit pkgs;
      sunshinePackage = sunshine.pluginPackage;
    };
    tailscaleProgram = import ../plugins/tailscale/program.nix { inherit pkgs; };
    # korrid admits a plugin folder as it does on a device.
    devDeclaration = korri.packages.${system}.korrid.devDeclaration;
    # The RetroArch frontend every libretro core's program carries.
    retroarchDefinition = import ../plugins/retroarch/frontend.nix { inherit pkgs; };
    # Core ADR 0107, option B2: one generated folder and one program per core.
    libretro = import ../plugins/libretro { inherit pkgs; };
    fantasyCoreFixtures = pkgs.lib.genAttrs [ "tic80" "wasm4" "lowresnx" "pzretro" ] (
      name: libretro.launchFixture name
    );
    pyxelPackage = import ../plugins/pyxel/package.nix { inherit pkgs; };
    libretroNativeProbe = import ../plugins/libretro/native-check/probe.nix { inherit pkgs; };
    pyxelNativeProbe = import ../plugins/pyxel/probe.nix { inherit pkgs; };
    gamescopePackage = import ../plugins/gamescope/package.nix { inherit pkgs; };
    gamescopeProgram = import ../plugins/gamescope/program.nix { inherit pkgs gamescopePackage; };
    # Core ADR 0012: korrid acquires declared artifacts before launch. Steam's
    # manifest still names the exact runtime plugin builds published beside it.
    # A plain string read during evaluation; korri-proton-tool-name checks it
    # against Core's evaluator. Plugin builds take no host recipe.
    protonToolName = import ../plugins/proton/cachyos/tool-name.nix {
      inherit (pkgs) lib;
      inherit (pkgs.stdenv.hostPlatform) system;
    };
    fexProgram = import ../plugins/fex/program.nix { inherit pkgs; };
    protonProgram = import ../plugins/proton/program.nix { inherit pkgs protonToolName; };
    steamProgram = import ../plugins/steam/program.nix {
      inherit pkgs;
      engineMap = steam-engine-map;
    };
    # Core ADR 0107, 0117: a plugin folder, checked as a device takes it.
    folderCheck =
      name: arguments:
      import ./folder-check.nix (
        {
          inherit pkgs devDeclaration name;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          contract = pluginContract;
        }
        // arguments
      );
    cemuTurnip = import ../plugins/cemu/turnip.nix { pkgs = heldPkgs; };
    cemuPackage = import ../plugins/cemu/package.nix {
      pkgs = heldPkgs;
      turnip = cemuTurnip;
    };
    # Isolate Eden's newer dependencies from Sunshine's approved base derivation.
    edenPkgs = import nixpkgs-eden { inherit system; };
    edenPackage = import ../plugins/eden/package.nix { pkgs = edenPkgs; };
    edenBench = import ../plugins/eden/bench { inherit pkgs; };
    bitsyboxPackage = import ../plugins/bitsybox/package.nix { inherit pkgs; };
    solarusPackage = import ../plugins/solarus/package.nix { inherit pkgs; };
    zquestEngine = import ../plugins/zquest-classic/package.nix { inherit pkgs; };
    zquestLauncher = import ../plugins/zquest-classic/launcher.nix {
      inherit pkgs;
      engine = zquestEngine;
    };
    starterPackCartridges = import ../plugins/starter-pack/cartridges-package.nix { inherit pkgs; };
    integration = import ./integration.nix {
      inherit
        pkgs
        system
        korri
        ;
    };
    retroarchCheck = pkgs.writeShellApplication {
      name = "korri-retroarch-check";
      runtimeInputs = [
        pkgs.bun
        pkgs.git
        pkgs.nix
      ];
      text = ''
        export KORRI_CHECKS_ATTRIBUTE=${if gitConfigFile == null then "checks" else "ci.checks"}
        exec ${pkgs.bash}/bin/bash ${../plugins/retroarch/check.sh}
      '';
    };
    cemuBench = import ../plugins/cemu/bench { pkgs = heldPkgs; };
    # PUBLICATION.md: this repository's plugin source, written by Core's
    # korri-publish (ADR 0107, plugin sources).
    publishSource = pkgs.writeShellApplication {
      name = "korri-plugins-publish";
      runtimeInputs = [
        pkgs.git
        pkgs.gnutar
        pkgs.jq
        pkgs.coreutils
      ];
      text = ''
        export PATH="$PATH:${pkgs.lib.makeBinPath [ pkgs.nix ]}"
        export PATH="${builtins.dirOf korri.apps.${system}.korri-publish.program}:$PATH"
        exec bash ${./publish-source.sh} "$@"
      '';
    };
  in
  {
    packages = {
      korri-tailscale-program = tailscaleProgram;
      korri-ssh-program = sshProgram;
      korri-sunshine-program = sunshineProgram;
      korri-bitsybox-program = bitsyboxPackage;
      bitsybox = bitsyboxPackage;
      korri-pyxel-program = pyxelPackage;
      pyxel = pyxelPackage;
      # Off-device acceptance tools, not plugins or game-runtime dependencies.
      korri-libretro-native-probe = libretroNativeProbe;
      korri-pyxel-native-probe = pyxelNativeProbe;
      korri-solarus-program = solarusPackage;
      solarus = solarusPackage;
      cemu = cemuPackage;
      korri-cemu-program = cemuPackage;
      eden = edenPackage;
      eden-bench = edenBench;
      korri-eden-program = edenPackage;
      korri-zquest-classic-program = zquestLauncher;
      zquest-classic = zquestLauncher;
      zquest-classic-source = import ./zquest-source-release.nix {
        inherit pkgs;
        engine = zquestEngine;
      };
      korri-gamescope-program = gamescopeProgram;
      gamescope = gamescopePackage;
      korri-fex-program = fexProgram;
      korri-proton-program = protonProgram;
      korri-steam-program = steamProgram;
      korri-starter-pack-program = starterPackCartridges;
      starter-pack-cartridges = starterPackCartridges;
      korri-cemu-bench = cemuBench;
      korri-player = korriPlayer;
      korri-video-player = korriVideoPlayer;
    }
    // pkgs.lib.optionalAttrs hasViewer {
      korri-viewer-program = viewerProgram;
      korri-viewer = viewer.package;
    }
    # ADR 0083: korri-steam-host from the `steam-engine-map` input. aka, which
    # is x86_64, cross-builds the device's aarch64 host from the same source.
    // {
      korri-steam-host = import ../plugins/steam/packages/engine-host.nix {
        inherit pkgs;
        engineMap = steam-engine-map;
      };
    }
    // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isx86_64 {
      korri-steam-host-aarch64 = import ../plugins/steam/packages/engine-host.nix {
        pkgs = pkgs.pkgsCross.aarch64-multiplatform;
        engineMap = steam-engine-map;
      };
    }
    // libretro.packages
    // sunshine.packages
    // integration.packages;
    # `nix run` treats only top-level `apps.<system>` as apps, so the CI-only
    # outputs expose the check runner as a plain derivation instead.
    ${if gitConfigFile == null then null else "tools"} = {
      korri-retroarch-check = retroarchCheck;
    };
    apps = sunshine.apps // {
      korri-plugins-publish = {
        type = "app";
        program = "${publishSource}/bin/korri-plugins-publish";
      };
      korri-cemu-bench = {
        type = "app";
        program = "${cemuBench}/bin/korri-cemu-bench";
      };
      korri-libretro-native-probe = {
        type = "app";
        program = "${libretroNativeProbe}/bin/korri-libretro-native-probe";
      };
      korri-pyxel-native-probe = {
        type = "app";
        program = "${pyxelNativeProbe}/bin/korri-pyxel-native-probe";
      };
      eden-bench = {
        type = "app";
        program = "${edenBench}/bin/korri-eden-bench";
      };
      korri-retroarch-check = {
        type = "app";
        program = "${retroarchCheck}/bin/korri-retroarch-check";
      };
    };
    # Read restrictions from the actual core packages without forcing an
    # unsupported plugin's manifest or output path. Other outputs are never
    # skipped by this core-specific platform filter.
    checks =
      sunshine.checks
      // integration.checks
      // pkgs.lib.optionalAttrs hasViewer {
        korri-viewer-plugin-native = import ../plugins/viewer/native-check.nix {
          inherit pkgs korri devDeclaration;
          program = viewerProgram;
        };
        # Korri's checks of the binary, with the package set it ships with.
        korri-viewer-picture = viewer.pictureCheck;
        korri-viewer-io = viewer.ioCheck;
      }
      // {
        korri-eden-bench = edenBench;
        korri-eden-plugin = folderCheck "eden" {
          programs.korri-eden-program = edenPackage;
        };
        korri-eden-package = import ./eden-check.nix {
          inherit pkgs edenPackage;
        };
        korri-eden-admission = import ./eden-admission.nix {
          inherit pkgs;
          program = edenPackage;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-native-fantasy-runners = import ../plugins/libretro/native-check/check.nix {
          inherit pkgs;
          fixtures = fantasyCoreFixtures;
          contract = pluginContract;
        };
        korri-pyxel-plugin = folderCheck "pyxel" {
          programs.korri-pyxel-program = pyxelPackage;
          tests = [ ];
        };
        korri-pyxel-native = import ../plugins/pyxel/check.nix {
          inherit pkgs;
          program = pyxelPackage;
          contract = pluginContract;
        };
        korri-ssh-upstream = (import ../plugins/ssh/upstream.nix { inherit pkgs; }).report;
        korri-ssh-folder = import ../plugins/ssh/check.nix {
          inherit pkgs devDeclaration;
          program = sshProgram;
        };
        korri-sunshine-plugin-native = import ../plugins/sunshine/native-check.nix {
          inherit pkgs devDeclaration;
          program = sunshineProgram;
        };
        # Core ADR 0121: the LLM provider folder (Chat Completions), admitted by
        # korrid and run offline.
        korri-llm-plugin = import ../plugins/llm/check.nix {
          inherit pkgs;
          inherit (korri.packages.${system}.korrid) devDeclaration;
        };
        # Core ADR 0122: the save detection folder, admitted by korrid and run
        # offline.
        korri-save-detection-plugin = import ../plugins/save-detection/check.nix {
          inherit pkgs;
          inherit (korri.packages.${system}.korrid) devDeclaration;
        };
        # Korri issue #690: the systems-only plugin folder, admitted by korrid.
        korri-systems-plugin = import ../plugins/systems/check.nix {
          inherit pkgs;
          inherit (korri.packages.${system}.korrid) devDeclaration;
        };
        korri-tailscale-package = import ./tailscale-check.nix {
          inherit pkgs devDeclaration;
          tailscale = tailscaleProgram;
        };
      }
      # korri#703: the unit file lets tailscaled set its own link's DNS in
      # systemd-resolved, in a VM (needs KVM; aka is x86_64).
      // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isx86_64 {
        korri-tailscale-dns = import ./tailscale-dns-vm.nix {
          inherit pkgs;
          program = tailscaleProgram;
        };
      }
      // {
        korri-retroarch-plugin = folderCheck "retroarch" { };
        korri-retroarch-package = import ./retroarch-check.nix {
          inherit pkgs;
          definition = retroarchDefinition;
        };
        korri-retroarch-settings = retroarchDefinition.packages.retroarch-settings;
        korri-retroarch-netplay-password =
          import ../plugins/retroarch/patches/retroarch-netplay-config-password-check.nix
            {
              inherit pkgs;
              program = retroarchDefinition.packages.retroarch;
            };
        korri-retroarch-netplay-host-during-play =
          import ../plugins/retroarch/patches/retroarch-netplay-host-during-play-check.nix
            {
              inherit pkgs;
              program = retroarchDefinition.packages.retroarch;
            };
        korri-retroarch-core-options-overlay =
          retroarchDefinition.packages.retroarch.coreOptionsOverlayCheck;

        korri-fake08-package = import ../plugins/libretro/fake08/check.nix {
          inherit pkgs;
          fixture = libretro.launchFixture "fake08";
          core = libretro.catalogue.fake08.core;
          contract = pluginContract;
        };
        korri-melonds-admission = import ../plugins/libretro/melonds-admission.nix {
          coreSource = korri;
          fixture = libretro.launchFixture "melonds";
          korridPackage = korri.packages.${system}.korrid;
        };
        # Core ADR 0107, option B2: korrid admits every generated core
        # folder this system builds, and each program holds its paths.
        korri-libretro-folders = pkgs.linkFarm "korri-libretro-folders" (
          pkgs.lib.mapAttrsToList (name: core: {
            inherit name;
            path = folderCheck name {
              directory = core.folder;
              programs."korri-${name}-program" = core.program;
              tests = [ ];
            };
          }) libretro.cores
        );
        korri-fex-plugin = folderCheck "fex" {
          programs.korri-fex-program = fexProgram;
        };
        korri-proton-plugin = folderCheck "proton" {
          programs.korri-proton-program = protonProgram;
        };
        korri-steam-plugin = folderCheck "steam" {
          programs.korri-steam-program = steamProgram;
        };
        korri-fex-package = import ../plugins/fex/packages/plugin-check.nix {
          inherit pkgs;
          program = fexProgram;
        };
        korri-proton-package = import ../plugins/proton/packages/plugin-check.nix {
          inherit pkgs protonToolName;
          program = protonProgram;
        };
        korri-steam-package = import ../plugins/steam/packages/plugin-check.nix {
          inherit pkgs;
          program = steamProgram;
          fexProgram = fexProgram;
        };
        korri-fex-source = import ../plugins/fex/packages/check.nix { inherit pkgs; };
        korri-proton-source = import ../plugins/proton/packages/check.nix { inherit pkgs; };
        korri-proton-tool-name = import ../plugins/proton/packages/tool-name-check.nix {
          inherit pkgs protonToolName;
          evaluator = korri.packages.${system}.korri-plugin-host;
        };
        korri-steam-declaration = import ../plugins/steam/packages/declaration-check.nix {
          inherit pkgs;
          contract = pluginContract;
        };
        korri-steam-source = import ../plugins/steam/packages/check.nix { inherit pkgs; };
        korri-steam-runtime-sdl = import ../plugins/steam/packages/runtime-sdl-check.nix {
          inherit pkgs;
        };
        # ADR 0083: the engine host's tests with the public empty map. The
        # private map's build and tests run only on aka.
        korri-steam-engine-host = import ../plugins/steam/packages/engine-check.nix {
          inherit pkgs;
          engineMap = ../plugins/steam/engine-host/map;
        };
        korri-pico8-plugin = folderCheck "pico8" { };
        korri-itchio-plugin = folderCheck "itchio" { };
        korri-tic80gallery-plugin = folderCheck "tic80gallery" { };
        korri-wasm4gallery-plugin = folderCheck "wasm4gallery" { };
        korri-lowresnxgallery-plugin = folderCheck "lowresnxgallery" { };
        korri-puzzlescript-plugin = folderCheck "puzzlescript" { };
        korri-pyxelgallery-plugin = folderCheck "pyxelgallery" { };
        korri-homebrewhub-plugin = folderCheck "homebrewhub" { };
        korri-retrobrews-plugin = folderCheck "retrobrews" { };
        korri-steamgriddb-plugin = folderCheck "steamgriddb" { };
        korri-unreal-plugin = folderCheck "unreal" { };
        korri-sandbox-plugin = folderCheck "sandbox" { };
        korri-android-app-plugin = folderCheck "android-app" { };
        korri-gamescope-plugin = folderCheck "gamescope" {
          programs.korri-gamescope-program = gamescopeProgram;
          tests = [
            "compose.test.ts"
            "npu-interpolate.test.ts"
          ];
        };
        korri-gamescope-program = import ./gamescope-check.nix {
          inherit pkgs;
          program = gamescopeProgram;
        };
        korri-cemu-plugin = folderCheck "cemu" {
          programs.korri-cemu-program = cemuPackage;
        };
        korri-cemu-package = import ./cemu-check.nix {
          inherit cemuPackage;
          pkgs = heldPkgs;
        };
        korri-cemu-admission = import ./cemu-admission.nix {
          pkgs = heldPkgs;
          program = cemuPackage;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-bitsybox-folder = folderCheck "bitsybox" {
          programs.korri-bitsybox-program = bitsyboxPackage;
          tests = [ ];
        };
        korri-bitsybox-plugin = import ../plugins/bitsybox/check.nix {
          inherit pkgs;
          program = bitsyboxPackage;
          contract = pluginContract;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-solarus-folder = folderCheck "solarus" {
          programs.korri-solarus-program = solarusPackage;
        };
        korri-solarus-plugin = import ./solarus-check.nix {
          inherit pkgs solarusPackage;
          contract = pluginContract;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-starter-pack-solarus-runtime = import ./solarus-starter-runtime-check.nix {
          inherit pkgs solarusPackage;
          cartridges = starterPackCartridges;
        };
        korri-zquest-classic-folder = folderCheck "zquest-classic" {
          programs.korri-zquest-classic-program = zquestLauncher;
        };
        korri-zquest-classic-plugin = import ./zquest-check.nix {
          inherit pkgs;
          program = zquestLauncher;
          engine = zquestEngine;
          contract = pluginContract;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-starter-pack-lantern-hollow = import ./lantern-hollow-check.nix {
          inherit pkgs;
          engine = zquestEngine;
          cartridges = starterPackCartridges;
        };
        korri-starter-pack-plugin = folderCheck "starter-pack" {
          programs.korri-starter-pack-program = starterPackCartridges;
        };
        korri-starter-pack-package = import ./starter-pack-check.nix {
          inherit pkgs;
          cartridges = starterPackCartridges;
          hostPackage = korri.packages.${system}.korri-plugin-host;
        };
        korri-libretro-netplay = import ../plugins/libretro/netplay-check.nix {
          inherit pkgs;
          inherit (libretro) cores launchFixture;
          contract = pluginContract;
        };
        korri-libretro-example = import ../plugins/libretro/example-check.nix {
          inherit pkgs;
        };
        korri-libretro-frontend-override = import ../plugins/libretro/frontend-override-check.nix {
          inherit pkgs;
        };
        korri-libretro-typecheck = import ./libretro-typecheck.nix {
          inherit pkgs;
          inherit (libretro) catalogue cores;
          helper = ../plugins/libretro/retroarch.ts;
          settings = retroarchDefinition.packages.retroarch-settings;
          contract = pluginContract;
        };
      };
  }
)
