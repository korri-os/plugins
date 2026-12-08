{
  korri,
  nixpkgs,
  nixpkgs-held,
  nixpkgs-eden,
  flake-utils,
  steam-engine-map,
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
    mkPlugin = korri.lib.${system}.mkPlugin { inherit pkgs; };
    # Temporary split (see flake.nix): every Cemu output builds from the held
    # nixpkgs revision.
    heldPkgs = packageSet nixpkgs-held;
    heldMkPlugin = korri.lib.${system}.mkPlugin { pkgs = heldPkgs; };
    sunshine = import ../services/sunshine { inherit pkgs system; };
    # ADR 0099: the Rust viewer is the only client. Its current published
    # picture paths are x86_64; unsupported ARM devices lose streaming.
    viewer = import "${korri}/clients/viewer" { inherit pkgs; };
    viewerDefinition = import ../plugins/viewer/plugin.nix { inherit pkgs viewer; };
    viewerPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = ../plugins/viewer;
      plugin = _: viewerDefinition;
    };
    hasViewer = pkgs.stdenv.hostPlatform.isx86_64;
    sshPackage = mkPlugin {
      publisher.namespace = "@korri";
      source = ../plugins/ssh;
      plugin = ../plugins/ssh/plugin.nix;
    };
    sunshineDefinition = import ../plugins/sunshine/plugin.nix {
      inherit pkgs;
      sunshinePackage = sunshine.pluginPackage;
    };
    sunshinePlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = ../plugins/sunshine;
      plugin = _: sunshineDefinition;
    };
    # Publisher identity enters the immutable manifest before signing. Never
    # rewrite a built package: mGBA already pins RetroArch's exact store path.
    tailscalePackage = mkPlugin {
      publisher.namespace = "@korri";
      source = ../plugins/tailscale;
      plugin = ../plugins/tailscale/plugin.nix;
    };
    retroarchDefinition = import ../plugins/retroarch/plugin.nix { inherit pkgs; };
    retroarchSource = pkgs.runCommand "korri-retroarch-source" { } ''
      mkdir -p "$out"
      cp ${../plugins/retroarch/plugin.ts} "$out/plugin.ts"
    '';
    retroarchPackage = mkPlugin {
      publisher.namespace = "@korri";
      source = retroarchSource;
      plugin = _: retroarchDefinition;
    };
    libretro = import ../plugins/libretro { inherit pkgs mkPlugin; };
    fantasyCorePackages = pkgs.lib.genAttrs [ "tic80" "wasm4" "lowresnx" "pzretro" ] (
      name: libretro.packages."korri-plugin-${name}"
    );
    pyxel = import ../plugins/pyxel { inherit pkgs mkPlugin; };
    libretroNativeProbe = import ../plugins/libretro/native-check/probe.nix { inherit pkgs; };
    pyxelNativeProbe = import ../plugins/pyxel/probe.nix { inherit pkgs; };
    gamescopePackage = import ../plugins/gamescope/package.nix { inherit pkgs; };
    gamescopeSource = pkgs.runCommand "korri-gamescope-source" { } ''
      mkdir -p "$out"
      cp ${../plugins/gamescope/plugin.ts} "$out/plugin.ts"
      cp ${../plugins/gamescope/compose.ts} "$out/compose.ts"
    '';
    gamescopePlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = gamescopeSource;
      plugin = _: import ../plugins/gamescope/plugin.nix { inherit gamescopePackage pkgs; };
    };
    # Core ADR 0012: korrid acquires declared artifacts before launch. Steam's
    # manifest still names the exact runtime plugin builds published beside it.
    # A plain string read during evaluation; korri-proton-tool-name checks it
    # against Core's evaluator. Plugin builds take no host recipe.
    protonToolName = import ../plugins/proton/cachyos/tool-name.nix {
      inherit (pkgs) lib;
      inherit (pkgs.stdenv.hostPlatform) system;
    };
    pluginSourceOnly =
      dir:
      pkgs.lib.fileset.toSource {
        root = dir;
        fileset = dir + "/plugin.ts";
      };
    fexPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pluginSourceOnly ../plugins/fex;
      plugin = ../plugins/fex/plugin.nix;
    };
    protonPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pluginSourceOnly ../plugins/proton;
      plugin = _: import ../plugins/proton/plugin.nix { inherit pkgs protonToolName; };
    };
    steamPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pluginSourceOnly ../plugins/steam;
      plugin =
        _:
        import ../plugins/steam/plugin.nix {
          inherit pkgs;
          engineMap = steam-engine-map;
        };
    };
    # Acquisition plugins (Core ADR 0013/0014): source only. pico8 is a search
    # provider that names the hosts korrid may reach for it; homebrewhub and
    # retrobrews declare games with pinned artifacts. Tests, fixtures and live
    # probes stay in this repository.
    acquisitionPlugin =
      name:
      mkPlugin {
        publisher.namespace = "@korri";
        source = pluginSourceOnly (../plugins + "/${name}");
        plugin = ../plugins + "/${name}/plugin.nix";
      };
    pico8Plugin = acquisitionPlugin "pico8";
    itchioPlugin = acquisitionPlugin "itchio";
    tic80GalleryPlugin = acquisitionPlugin "tic80gallery";
    wasm4GalleryPlugin = acquisitionPlugin "wasm4gallery";
    lowresnxGalleryPlugin = acquisitionPlugin "lowresnxgallery";
    puzzlescriptPlugin = acquisitionPlugin "puzzlescript";
    pyxelGalleryPlugin = acquisitionPlugin "pyxelgallery";
    homebrewhubPlugin = acquisitionPlugin "homebrewhub";
    # Korri ADR 0054: declarations only, for Android devices.
    androidAppPlugin = acquisitionPlugin "android-app";
    retrobrewsPlugin = acquisitionPlugin "retrobrews";
    # Core ADR 0032: artwork, not acquisition, but built the same way: source
    # only, with declared hosts. `credentialHost` is Core ADR 0034.
    steamgriddbPlugin = acquisitionPlugin "steamgriddb";
    # Core ADR 0102: an engine adapter is a launch modifier. Source only: no
    # native files and no hosts. plugin.ts declares; adapter.ts translates.
    unrealPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pkgs.lib.fileset.toSource {
        root = ../plugins/unreal;
        fileset = pkgs.lib.fileset.unions [
          ../plugins/unreal/adapter.ts
          ../plugins/unreal/plugin.ts
        ];
      };
      plugin = ../plugins/unreal/plugin.nix;
    };
    # Core ADR 0015: the modifier whose `enabled` switches korrid's bubblewrap.
    # Source only; korrid performs the wrap.
    sandboxPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pkgs.lib.fileset.toSource {
        root = ../plugins/sandbox;
        fileset = ../plugins/sandbox/plugin.ts;
      };
      plugin = ../plugins/sandbox/plugin.nix;
    };
    acquisitionCheck =
      name: package: hosts:
      import ./acquisition-plugin-check.nix {
        inherit
          pkgs
          package
          name
          hosts
          ;
        contract = pluginContract;
        hostPackage = korri.packages.${system}.korri-plugin-host;
      };
    cemuTurnip = import ../plugins/cemu/turnip.nix { pkgs = heldPkgs; };
    cemuPackage = import ../plugins/cemu/package.nix {
      pkgs = heldPkgs;
      turnip = cemuTurnip;
    };
    cemuPlugin = heldMkPlugin {
      publisher.namespace = "@korri";
      source = pluginSourceOnly ../plugins/cemu;
      plugin = _: import ../plugins/cemu/plugin.nix { inherit cemuPackage; };
    };
    # Isolate Eden's newer dependencies from Sunshine's approved base derivation.
    edenPkgs = import nixpkgs-eden { inherit system; };
    edenPackage = import ../plugins/eden/package.nix { pkgs = edenPkgs; };
    edenBench = import ../plugins/eden/bench { inherit pkgs; };
    edenPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pluginSourceOnly ../plugins/eden;
      plugin = _: import ../plugins/eden/plugin.nix { inherit edenPackage; };
    };
    bitsyboxPackage = import ../plugins/bitsybox/package.nix { inherit pkgs; };
    bitsyboxPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pluginSourceOnly ../plugins/bitsybox;
      plugin = _: import ../plugins/bitsybox/plugin.nix { inherit bitsyboxPackage; };
    };
    solarusPackage = import ../plugins/solarus/package.nix { inherit pkgs; };
    solarusPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = ../plugins/solarus;
      plugin = _: import ../plugins/solarus/plugin.nix { inherit solarusPackage; };
    };
    zquestEngine = import ../plugins/zquest-classic/package.nix { inherit pkgs; };
    zquestLauncher = import ../plugins/zquest-classic/launcher.nix {
      inherit pkgs;
      engine = zquestEngine;
    };
    zquestPlugin = mkPlugin {
      publisher.namespace = "@korri";
      source = pkgs.lib.fileset.toSource {
        root = ../plugins/zquest-classic;
        fileset = ../plugins/zquest-classic/plugin.ts;
      };
      plugin = _: import ../plugins/zquest-classic/plugin.nix { launcher = zquestLauncher; };
    };
    starterPackDefinition = import ../plugins/starter-pack/plugin.nix {
      inherit pkgs solarusPlugin zquestPlugin;
      fake08Plugin = libretro.packages.korri-plugin-fake08;
    };
    starterPack = mkPlugin {
      publisher.namespace = "@korri";
      source = ../plugins/starter-pack;
      plugin = _: starterPackDefinition;
    };
    integration = import ./integration.nix {
      inherit
        pkgs
        system
        korri
        tailscalePackage
        sshPackage
        sunshinePlugin
        hasViewer
        viewerPlugin
        ;
      # The same plugin with one byte of its treaty changed: korrid must
      # refuse it without a fallback client.
      viewerOtherContract = mkPlugin {
        publisher.namespace = "@korri";
        source = ../plugins/viewer;
        plugin =
          _:
          viewerDefinition
          // {
            files = viewerDefinition.files // {
              treaty = "${
                pkgs.runCommand "korri-viewer-other-treaty" { } ''
                  mkdir -p "$out/share"
                  ${pkgs.python3}/bin/python3 -c 'import sys; data = bytearray(open(sys.argv[1], "rb").read()); data[0] ^= 1; open(sys.argv[2], "wb").write(data)' \
                    ${viewerDefinition.files.treaty} "$out/share/viewer.ts"
                ''
              }/share/viewer.ts";
            };
          };
      };
      gameRuntime = libretro.packages.korri-plugin-mgba;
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
    # Local path overrides can include Git/worktree metadata. The mutation gate
    # compares pristine NAR content, so give it the same clean source as CI.
    churnCore = builtins.path {
      path = korri;
      name = "korri-churn-source";
      filter =
        path: _:
        !(builtins.elem (builtins.baseNameOf path) [
          ".git"
          ".worktree"
          ".worktrees"
          "__pycache__"
        ]);
    };
    churnCheck = pkgs.writeShellApplication {
      name = "korri-plugin-churn-check";
      runtimeInputs = [
        pkgs.python3
        pkgs.nix
      ];
      text = ''
        exec python3 ${./plugin-churn-check.py} --publisher ${../.} --korri ${churnCore} "$@"
      '';
    };
    cemuBench = import ../plugins/cemu/bench { pkgs = heldPkgs; };
    # korri-cache runs the caller's nix when there is one, and this nix only
    # when there is none. A publication job puts the Steam engine map's nix
    # shim first on PATH (.github/workflows/steam-engine-map.py); a nix ahead
    # of it made `korri-cache build` evaluate the public map (Core ADR 0083).
    cacheTool = pkgs.writeShellApplication {
      name = "korri-cache";
      runtimeInputs = [
        pkgs.python3
        pkgs.gh
        pkgs.git
      ];
      text = ''
        export PATH="$PATH:${pkgs.lib.makeBinPath [ pkgs.nix ]}"
        exec python3 ${./github-cache.py} "$@"
      '';
    };
    # DEV-ONLY (Korri plugin-model sketch, dev_plugins): every plugin.nix with
    # files, evaluated with the same arguments as its mkPlugin call above.
    # nix/dev-programs.nix turns each file key into `dev.<plugin>.<key>`, which
    # dev-plugins/<plugin>/plugin.ts names. Plugins with no files have none.
    devDefinitions = {
      tailscale = import ../plugins/tailscale/plugin.nix { inherit pkgs; };
      retroarch = retroarchDefinition;
      ssh = import ../plugins/ssh/plugin.nix { inherit pkgs; };
      sunshine = sunshineDefinition;
      bitsybox = import ../plugins/bitsybox/plugin.nix { inherit bitsyboxPackage; };
      pyxel = import ../plugins/pyxel/plugin.nix { pyxelPackage = pyxel.package; };
      solarus = import ../plugins/solarus/plugin.nix { inherit solarusPackage; };
      cemu = import ../plugins/cemu/plugin.nix { inherit cemuPackage; };
      eden = import ../plugins/eden/plugin.nix { inherit edenPackage; };
      zquest-classic = import ../plugins/zquest-classic/plugin.nix { launcher = zquestLauncher; };
      gamescope = import ../plugins/gamescope/plugin.nix { inherit gamescopePackage pkgs; };
      fex = import ../plugins/fex/plugin.nix { inherit pkgs; };
      proton = import ../plugins/proton/plugin.nix { inherit pkgs protonToolName; };
      steam = import ../plugins/steam/plugin.nix {
        inherit pkgs;
        engineMap = steam-engine-map;
      };
      starter-pack = starterPackDefinition;
    }
    // pkgs.lib.optionalAttrs hasViewer { viewer = viewerDefinition; }
    // pkgs.lib.mapAttrs (_: package: package.definition) devCores;
    # The generated core plugins offered on this system, by plugin name, under
    # the same rule as publicationPlatforms below.
    devCores = pkgs.lib.mapAttrs (name: _: libretro.packages."korri-plugin-${name}") (
      pkgs.lib.filterAttrs (
        _: spec: pkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform spec.core
      ) libretro.catalogue
    );
  in
  {
    # DEV-ONLY: see devDefinitions. legacyPackages, so `nix flake show` and
    # `nix flake check` do not walk it. `dev-sources.<core>` is the generated
    # libretro dev plugin folder that nix/dev-plugins-libretro.sh copies.
    legacyPackages = {
      dev = import ./dev-programs.nix {
        inherit (pkgs) lib;
        definitions = devDefinitions;
      };
      dev-sources = pkgs.lib.mapAttrs (_: package: package.devSource) devCores;
    };
    packages = {
      korri-plugin-tailscale = tailscalePackage;
      korri-plugin-retroarch = retroarchPackage;
      korri-plugin-ssh = sshPackage;
      korri-plugin-sunshine = sunshinePlugin;
      korri-plugin-bitsybox = bitsyboxPlugin;
      bitsybox = bitsyboxPackage;
      korri-plugin-pyxel = pyxel.plugin;
      pyxel = pyxel.package;
      # Off-device acceptance tools, not plugins or game-runtime dependencies.
      korri-libretro-native-probe = libretroNativeProbe;
      korri-pyxel-native-probe = pyxelNativeProbe;
      korri-plugin-solarus = solarusPlugin;
      solarus = solarusPackage;
      cemu = cemuPackage;
      korri-plugin-cemu = cemuPlugin;
      eden = edenPackage;
      eden-bench = edenBench;
      korri-plugin-eden = edenPlugin;
      korri-plugin-zquest-classic = zquestPlugin;
      zquest-classic = zquestLauncher;
      zquest-classic-source = import ./zquest-source-release.nix {
        inherit pkgs;
        engine = zquestEngine;
      };
      korri-plugin-gamescope = gamescopePlugin;
      gamescope = gamescopePackage;
      korri-plugin-fex = fexPlugin;
      korri-plugin-proton = protonPlugin;
      korri-plugin-steam = steamPlugin;
      korri-plugin-pico8 = pico8Plugin;
      korri-plugin-itchio = itchioPlugin;
      korri-plugin-tic80gallery = tic80GalleryPlugin;
      korri-plugin-wasm4gallery = wasm4GalleryPlugin;
      korri-plugin-lowresnxgallery = lowresnxGalleryPlugin;
      korri-plugin-puzzlescript = puzzlescriptPlugin;
      korri-plugin-pyxelgallery = pyxelGalleryPlugin;
      korri-plugin-homebrewhub = homebrewhubPlugin;
      korri-plugin-android-app = androidAppPlugin;
      korri-plugin-retrobrews = retrobrewsPlugin;
      korri-plugin-steamgriddb = steamgriddbPlugin;
      korri-plugin-unreal = unrealPlugin;
      korri-plugin-sandbox = sandboxPlugin;
      korri-plugin-starter-pack = starterPack;
      starter-pack-cartridges = starterPackDefinition.packages.cartridges;
      korri-cemu-bench = cemuBench;
      korri-cache = cacheTool;
      korri-plugin-churn-check = churnCheck;
    }
    // pkgs.lib.optionalAttrs hasViewer {
      korri-plugin-viewer = viewerPlugin;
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
      korri-cache = {
        type = "app";
        program = "${cacheTool}/bin/korri-cache";
      };
      korri-plugin-churn-check = {
        type = "app";
        program = "${churnCheck}/bin/korri-plugin-churn-check";
      };
      korri-retroarch-check = {
        type = "app";
        program = "${retroarchCheck}/bin/korri-retroarch-check";
      };
    };
    # Read restrictions from the actual core packages without forcing an
    # unsupported plugin's manifest or output path. Other outputs are never
    # skipped by this core-specific platform filter.
    publicationPlatforms = pkgs.lib.mapAttrs' (
      name: spec:
      pkgs.lib.nameValuePair "korri-plugin-${name}" (
        pkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform spec.core
      )
    ) libretro.catalogue;
    publicationChecks = import ./publication-checks.nix {
      inherit (pkgs) lib;
      inherit hasViewer;
      hasSteamHostCross = pkgs.stdenv.hostPlatform.isx86_64;
      libretroPackages = libretro.packages;
      sunshineChecks = sunshine.checks;
      sunshinePackages = sunshine.packages;
    };
    checks =
      sunshine.checks
      // integration.checks
      // pkgs.lib.optionalAttrs hasViewer {
        korri-viewer-plugin-native = import ../plugins/viewer/native-check.nix {
          inherit pkgs korri;
          plugin = viewerDefinition;
          package = viewerPlugin;
          hostPackage = korri.packages.${system}.korri-plugin-host;
        };
        # Korri's checks of the binary, with the package set it ships with.
        korri-viewer-picture = viewer.pictureCheck;
        korri-viewer-io = viewer.ioCheck;
      }
      // {
        korri-eden-bench = edenBench;
        korri-eden-package = import ./eden-check.nix {
          inherit pkgs edenPackage;
          package = edenPlugin;
          contract = pluginContract;
        };
        korri-eden-admission = import ./eden-admission.nix {
          inherit pkgs;
          package = edenPlugin;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-plugin-builder = korri.lib.${system}.pluginBuilderCheck { inherit pkgs; };
        korri-native-fantasy-runners = import ../plugins/libretro/native-check/check.nix {
          inherit pkgs;
          packages = fantasyCorePackages;
          contract = pluginContract;
        };
        korri-pyxel-native = import ../plugins/pyxel/check.nix {
          inherit pkgs;
          package = pyxel.plugin;
          contract = pluginContract;
        };
        korri-fantasy-runner-admission = import ./fantasy-runner-admission.nix {
          inherit pkgs;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          packages = fantasyCorePackages // {
            pyxel = pyxel.plugin;
          };
        };
        korri-ssh-upstream = (import ../plugins/ssh/upstream.nix { inherit pkgs; }).report;
        korri-sunshine-plugin-native = import ../plugins/sunshine/native-check.nix {
          inherit pkgs;
          plugin = sunshineDefinition;
        };
        korri-github-cache = import ./github-cache-check.nix { inherit pkgs; };
        korri-tailscale-package = import ./tailscale-check.nix {
          inherit pkgs;
          tailscale = tailscalePackage;
        };
        korri-retroarch-package = import ./retroarch-check.nix {
          inherit pkgs;
          package = retroarchPackage;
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
          package = libretro.packages.korri-plugin-fake08;
          core = libretro.catalogue.fake08.core;
          contract = pluginContract;
        };
        korri-melonds-admission = import ../plugins/libretro/melonds-admission.nix {
          coreSource = korri;
          package = libretro.packages.korri-plugin-melonds;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-fake08-admission =
          pkgs.runCommand "korri-fake08-admission" { nativeBuildInputs = [ pkgs.jq ]; }
            ''
              ${korri.packages.${system}.korri-plugin-host}/bin/korri-plugin seed \
                ${libretro.packages.korri-plugin-fake08} https://cache.example.invalid > receipt.json
              jq -e '.id == "@korri:fake08" and .desired.state == "Enabled" and .previous == null' receipt.json
              touch "$out"
            '';
        korri-fex-package = import ../plugins/fex/packages/plugin-check.nix {
          inherit pkgs;
          plugin = fexPlugin;
        };
        korri-proton-package = import ../plugins/proton/packages/plugin-check.nix {
          inherit pkgs;
          plugin = protonPlugin;
          inherit protonToolName;
        };
        korri-steam-package = import ../plugins/steam/packages/plugin-check.nix {
          inherit pkgs fexPlugin protonPlugin;
          plugin = steamPlugin;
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
        korri-pico8-plugin = acquisitionCheck "pico8" pico8Plugin [ "www.lexaloffle.com" ];
        korri-itchio-plugin = acquisitionCheck "itchio" itchioPlugin [
          "itch.io"
          "0neforgetfulbug.itch.io"
          "itchio-mirror.cb031a832f44726753d6267436f3b414.r2.cloudflarestorage.com"
        ];
        korri-tic80gallery-plugin = acquisitionCheck "tic80gallery" tic80GalleryPlugin [ "tic80.com" ];
        korri-wasm4gallery-plugin = acquisitionCheck "wasm4gallery" wasm4GalleryPlugin [ "wasm4.org" ];
        korri-lowresnxgallery-plugin = acquisitionCheck "lowresnxgallery" lowresnxGalleryPlugin [
          "lowresnx.inutilis.com"
        ];
        korri-puzzlescript-plugin = acquisitionCheck "puzzlescript" puzzlescriptPlugin [
          "www.puzzlescript.net"
          "gist.githubusercontent.com"
        ];
        korri-pyxelgallery-plugin = acquisitionCheck "pyxelgallery" pyxelGalleryPlugin [
          "api.github.com"
          "raw.githubusercontent.com"
        ];
        korri-homebrewhub-plugin = acquisitionCheck "homebrewhub" homebrewhubPlugin [ ];
        korri-retrobrews-plugin = acquisitionCheck "retrobrews" retrobrewsPlugin [ ];
        korri-steamgriddb-plugin = import ../plugins/steamgriddb/check.nix {
          inherit pkgs;
          package = steamgriddbPlugin;
          shared = acquisitionCheck "steamgriddb" steamgriddbPlugin [
            "www.steamgriddb.com"
            "cdn2.steamgriddb.com"
          ];
        };
        korri-unreal-plugin = import ./unreal-check.nix {
          inherit pkgs;
          package = unrealPlugin;
          contract = pluginContract;
          hostPackage = korri.packages.${system}.korri-plugin-host;
        };
        korri-sandbox-plugin = import ./sandbox-check.nix {
          inherit pkgs;
          package = sandboxPlugin;
          contract = pluginContract;
          hostPackage = korri.packages.${system}.korri-plugin-host;
        };
        korri-gamescope-plugin = import ./gamescope-check.nix {
          inherit pkgs gamescopePackage;
          package = gamescopePlugin;
          contract = pluginContract;
        };
        korri-cemu-package = import ./cemu-check.nix {
          inherit cemuPackage;
          pkgs = heldPkgs;
          package = cemuPlugin;
          contract = pluginContract;
        };
        korri-cemu-admission = import ./cemu-admission.nix {
          pkgs = heldPkgs;
          package = cemuPlugin;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-bitsybox-plugin = import ../plugins/bitsybox/check.nix {
          inherit pkgs;
          package = bitsyboxPlugin;
          contract = pluginContract;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-solarus-plugin = import ./solarus-check.nix {
          inherit pkgs solarusPackage;
          package = solarusPlugin;
          contract = pluginContract;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-starter-pack-solarus-runtime = import ./solarus-starter-runtime-check.nix {
          inherit pkgs solarusPackage;
          cartridges = starterPackDefinition.packages.cartridges;
        };
        korri-zquest-classic-plugin = import ./zquest-check.nix {
          inherit pkgs;
          package = zquestPlugin;
          engine = zquestEngine;
          contract = pluginContract;
          hostPackage = korri.packages.${system}.korri-plugin-host;
          korridPackage = korri.packages.${system}.korrid;
        };
        korri-starter-pack-lantern-hollow = import ./lantern-hollow-check.nix {
          inherit pkgs;
          engine = zquestEngine;
          cartridges = starterPackDefinition.packages.cartridges;
        };
        korri-starter-pack-package = import ./starter-pack-check.nix {
          inherit pkgs solarusPlugin zquestPlugin;
          package = starterPack;
          cartridges = starterPackDefinition.packages.cartridges;
          fake08Plugin = libretro.packages.korri-plugin-fake08;
        };
        korri-starter-pack-admission = import ./starter-pack-admission.nix {
          inherit pkgs solarusPlugin zquestPlugin;
          package = starterPack;
          fake08Plugin = libretro.packages.korri-plugin-fake08;
          hostPackage = korri.packages.${system}.korri-plugin-host;
        };
        korri-libretro-netplay = import ../plugins/libretro/netplay-check.nix {
          inherit pkgs;
          plugins = libretro.packages;
          contract = pluginContract;
        };
        korri-libretro-example = import ../plugins/libretro/example-check.nix {
          inherit pkgs mkPlugin;
        };
        korri-libretro-frontend-override = import ../plugins/libretro/frontend-override-check.nix {
          inherit pkgs mkPlugin;
        };
        korri-libretro-typecheck = import ./libretro-typecheck.nix {
          inherit pkgs;
          inherit (libretro) catalogue;
          plugins = libretro.packages;
          helper = ../plugins/libretro/retroarch.ts;
          settings = retroarchDefinition.packages.retroarch-settings;
          contract = pluginContract;
        };
      };
  }
)
