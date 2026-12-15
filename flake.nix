{
  description = "Korri plugin packages and release preparation";

  inputs = {
    # Core's own `plugins` input (its image folders) follows this flake, so
    # the korri <-> plugins pins do not nest older revisions of each other
    # in every consumer's lock.
    korri = {
      url = "github:korri-os/korri/e3c56e97a201236ef5e578c2b96d2c84e3138ef7";
      inputs.plugins.follows = "";
    };
    nixpkgs-eden.url = "github:NixOS/nixpkgs/02c087f3fe673c9e317f206a627cb6b910336dbe";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Temporary: the previous nixpkgs lock, held for the plugins that cannot
    # move yet. Every other plugin follows `nixpkgs`. Remove this input when
    # the last holder moves:
    # - Cemu: retain its runtime dependencies while qualifying the separate
    #   patched Mesa 26.2.5 Turnip (plugins/cemu/README.md). Moving the rest
    #   of Cemu to the current pin needs separate dependency qualification.
    nixpkgs-held.url = "github:NixOS/nixpkgs/a6531044f6d0bef691ea18d4d4ce44d0daa6e816";
    flake-utils.url = "github:numtide/flake-utils";
    # The engine maps that korri-steam-host is built from (Core ADR 0083), one
    # `<system>/engine.map` per system. The public maps are empty on purpose;
    # the pinned engines' maps are private and are passed on aka with
    # --override-input steam-engine-map path:<folder>. By default the input
    # follows this flake, whose public maps are plugins/steam/engine-host/map:
    # no path input, so no consumer's lock holds a local path.
    steam-engine-map = {
      follows = "";
      flake = false;
    };
  };

  # Index only. Publisher owns its package set; Core supplies the build interface.
  outputs =
    {
      self,
      korri,
      nixpkgs,
      nixpkgs-held,
      nixpkgs-eden,
      flake-utils,
      steam-engine-map,
      ...
    }:
    let
      engineMap =
        if steam-engine-map.outPath == self.outPath then
          ./plugins/steam/engine-host/map
        else
          steam-engine-map;
    in
    (import ./nix {
      inherit
        korri
        nixpkgs
        nixpkgs-held
        nixpkgs-eden
        flake-utils
        ;
      steam-engine-map = engineMap;
    })
    // {
      ci = import ./nix {
        inherit
          korri
          nixpkgs
          nixpkgs-held
          nixpkgs-eden
          flake-utils
          ;
        steam-engine-map = engineMap;
        gitConfigFile = "/run/korri-github-source-auth/gitconfig";
      };
    };
}
