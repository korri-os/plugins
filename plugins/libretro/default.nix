# One catalogue, one plugin folder and one program per core (Core ADR 0107,
# plugin sources option B2). A core that nixpkgs does not build for this
# system has neither: a device of that system never sees it.
{ pkgs }:
let
  lib = pkgs.lib;
  catalogue = import ./cores.nix { inherit pkgs; };
  mkCore = import ./core-plugin.nix { inherit pkgs; };
  available = lib.filterAttrs (
    _: spec: lib.meta.availableOn pkgs.stdenv.hostPlatform spec.core
  ) catalogue;
  cores = lib.mapAttrs mkCore available;
  # The folder as `korrid plugin-run` takes it in a build-host check, with
  # its program's files under their `retroarch/<key>` names.
  launchFixture =
    name:
    let
      core = cores.${name};
    in
    import ../../nix/launch-fixture.nix {
      inherit pkgs name;
      directory = core.folder;
      sources = [
        "plugin.ts"
        "policy.ts"
        "render-settings.ts"
        "retroarch.ts"
        "settings.ts"
      ];
      files = {
        "retroarch/retroarch" = "${core.program}/bin/retroarch";
        "retroarch/${name}" = "${core.program}/lib/retroarch/cores/${builtins.baseNameOf catalogue.${name}.coreFile}";
        "retroarch/core-info" = "${core.program}/share/retroarch/cores";
        "retroarch/retroarch-settings" = "${core.program}/share/retroarch/settings.json";
        "retroarch/autoconfig" = "${core.program}/share/libretro/autoconfig";
      };
    };
in
{
  inherit catalogue cores launchFixture;
  packages =
    lib.mapAttrs' (name: core: lib.nameValuePair "korri-${name}-folder" core.folder) cores
    // lib.mapAttrs' (name: core: lib.nameValuePair "korri-${name}-program" core.program) cores;
}
