# The `steam` program of the @korri:steam plugin folder (Core ADR 0107).
# One session program owns Steam's native paths. plugin.ts names this file and
# hands the session the ready FEX and Proton directories that korrid resolves
# from the artifacts the runners name. This plugin requires no exact FEX or
# Proton package (Core ADR 0083): each of the three moves to a new release by
# itself, and Proton's tool name is read from the artifact at launch.
#
# The engine runner (ADR 0083) adds korri-steam-host, built from `engineMap`
# (the flake input `steam-engine-map`), and its session program.
{
  pkgs,
  engineMap,
}:
let
  steam = import ./packages { inherit pkgs; };
  engine = import ./packages/engine.nix {
    inherit pkgs engineMap;
    inherit (steam) settings helpers;
  };
in
# korrid starts bin/korri-steam-host as the engine runner's host (contract of
# korri#518) and runs the two unpack programs on their artifacts (plugin.ts
# `unpack`).
pkgs.runCommand "korri-steam-program" { } (
  ''
    mkdir -p "$out/bin"
    ln -s ${steam.session}/bin/steam-session "$out/bin/steam-session"
    ln -s ${engine.hostRun}/bin/korri-steam-host "$out/bin/korri-steam-host"
    ln -s ${engine.session}/bin/steam-engine-session "$out/bin/steam-engine-session"
    ln -s ${engine.legacycompatUnpack}/bin/steam-legacycompat-unpack "$out/bin/steam-legacycompat-unpack"
    ln -s ${engine.runtimeUnpack}/bin/steam-runtime-unpack "$out/bin/steam-runtime-unpack"
  ''
  # A host built from the empty public map refuses every engine launch.
  # korri-plugin-dev refuses to install a build that carries this file.
  + pkgs.lib.optionalString engine.host.publicMap ''
    mkdir -p "$out/nix-support"
    cat > "$out/nix-support/korri-plugin-dev-refuse" <<'EOF'
    korri-steam-host is built from the empty public engine map: every engine
    launch would fail with engine_map_missing. Build with the private map:
    --override-input steam-engine-map path:<folder with aarch64-linux/engine.map
    and x86_64-linux/engine.map> (plugins/steam/README.md, "engine map").
    EOF
  ''
)
