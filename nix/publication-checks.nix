# Publication gates, grounded in the package consumers in nix/default.nix.
# General regression coverage runs independently in plugin-checks.yml. Keep
# native runtime/admission gates when that runtime is actually in the batch.
{
  lib,
  hasViewer,
  hasSteamHostCross,
  libretroPackages,
  sunshineChecks,
  sunshinePackages,
}:
let
  retroarch = [
    "korri-retroarch-package"
    "korri-retroarch-settings"
    "korri-retroarch-core-options-overlay"
    "korri-libretro-example"
    "korri-libretro-frontend-override"
    "korri-libretro-typecheck"
    "korri-libretro-netplay"
    "korri-retroarch-netplay-password"
    "korri-retroarch-netplay-host-during-play"
  ];
  fantasy = [
    "korri-native-fantasy-runners"
    "korri-fantasy-runner-admission"
  ];
  fake08 = retroarch ++ [
    "korri-fake08-package"
    "korri-fake08-admission"
  ];
  solarus = [
    "korri-solarus-folder"
    "korri-solarus-plugin"
  ];
  zquest = [
    "korri-zquest-classic-folder"
    "korri-zquest-classic-plugin"
  ];
  fex = [
    "korri-fex-plugin"
    "korri-fex-package"
    "korri-fex-source"
  ];
  proton = [
    "korri-proton-plugin"
    "korri-proton-package"
    "korri-proton-source"
    "korri-proton-tool-name"
  ];
  cemu = [
    "korri-cemu-plugin"
    "korri-cemu-package"
    "korri-cemu-admission"
  ];
  eden = [
    "korri-eden-plugin"
    "korri-eden-package"
    "korri-eden-admission"
    "korri-eden-bench"
  ];
  pyxel = [
    "korri-pyxel-plugin"
    "korri-pyxel-native"
  ];
  gamescope = [
    "korri-gamescope-plugin"
    "korri-gamescope-program"
  ];
  # The engine host's rustfmt, unit tests, clippy and its engine_map_missing
  # start with the public map. The same checks with the private map run on aka
  # (the private map is in no repository).
  steamHost = [ "korri-steam-engine-host" ];
  bitsybox = [
    "korri-bitsybox-folder"
    "korri-bitsybox-plugin"
  ];
  # The plugin folder's own gates and Korri's checks of its binary.
  viewer = [
    "korri-viewer-plugin-native"
    "korri-viewer-picture"
    "korri-viewer-io"
  ];
  sunshine = builtins.attrNames sunshineChecks ++ [ "korri-sunshine-plugin-native" ];
in
lib.genAttrs (builtins.attrNames libretroPackages) (_: retroarch)
// lib.genAttrs (map (name: "korri-plugin-${name}") [
  "tic80"
  "wasm4"
  "lowresnx"
  "pzretro"
]) (_: retroarch ++ fantasy)
// {
  korri-plugin-fake08 = fake08;
  korri-plugin-retroarch = retroarch;
  korri-plugin-melonds = retroarch ++ [ "korri-melonds-admission" ];
  # Core ADR 0117: plugin folders' programs.
  korri-tailscale-program = [ "korri-tailscale-package" ];
  korri-ssh-program = [
    "korri-ssh-upstream"
    "korri-ssh-folder"
    "korri-ssh-host-support"
  ];
  korri-sunshine-program = sunshine;
  sunshine-korri = sunshine;
  sunshine-retire-all-clients = [ "sunshine-offline-retirement" ];
  # Core ADR 0107: plugin folders' programs.
  korri-bitsybox-program = bitsybox;
  inherit
    bitsybox
    cemu
    eden
    gamescope
    pyxel
    ;
  korri-cemu-program = cemu;
  korri-cemu-bench = cemu;
  korri-eden-program = eden;
  eden-bench = eden;
  korri-gamescope-program = gamescope;
  korri-pyxel-program = pyxel;
  korri-pyxel-native-probe = pyxel;
  korri-libretro-native-probe = fantasy;
  korri-solarus-program = solarus;
  inherit solarus;
  korri-zquest-classic-program = zquest;
  zquest-classic = zquest;
  zquest-classic-source = zquest;
  korri-fex-program = fex;
  korri-proton-program = proton;
  korri-steam-program =
    fex
    ++ proton
    ++ steamHost
    ++ [
      "korri-steam-plugin"
      "korri-steam-package"
      "korri-steam-source"
      "korri-steam-runtime-sdl"
      "korri-steam-declaration"
    ];
  # The Steam plugin's engine host on its own (ADR 0083), as the plugin ships it.
  korri-steam-host = steamHost;
  korri-starter-pack-program = [
    "korri-starter-pack-plugin"
    "korri-starter-pack-package"
    "korri-starter-pack-solarus-runtime"
    "korri-starter-pack-lantern-hollow"
  ];
  starter-pack-cartridges = [
    "korri-starter-pack-package"
    "korri-starter-pack-solarus-runtime"
    "korri-starter-pack-lantern-hollow"
  ];
  # These are publisher/host tools, not native game frontends.
  korri-cache = [ "korri-github-cache" ];
  korri-plugin-churn-check = [ ];
  korri-plugin-host = [ "korri-runtime-plugin-host" ];
}
// lib.optionalAttrs (sunshinePackages ? sunshine-korri-v4l2m2m) {
  sunshine-korri-v4l2m2m = sunshine;
  sunshine-v4l2m2m-probe = sunshine;
}
// lib.optionalAttrs hasViewer {
  korri-viewer-program = viewer;
  korri-viewer = viewer;
}
# The aarch64 cross-build of the engine host, exported on x86_64 only.
// lib.optionalAttrs hasSteamHostCross {
  korri-steam-host-aarch64 = steamHost;
}
