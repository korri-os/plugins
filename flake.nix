{
  description = "Korri plugin packages and release preparation";

  inputs = {
    korri.url = "github:korri-os/korri/619455d8ce5e58ec6147d252b58e42f0f689ac2f";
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
    # --override-input steam-engine-map path:<folder>.
    steam-engine-map = {
      url = "path:./plugins/steam/engine-host/map";
      flake = false;
    };
    # DEV, unreviewed: Korri's player treaty (contracts/player, ADR 0112)
    # from the unlanded listening branch. When Korri lands it, delete this
    # input and its three uses below (services/korri-player/README.md,
    # "When Korri lands"); nix/default.nix then takes the treaty from `korri`.
    korri-listening = {
      url = "git+file:///home/simonwjackson/code/sandbox/korri?ref=listening-slice-1";
      flake = false;
    };
  };

  # Index only. Publisher owns its package set; Core supplies the build interface.
  outputs =
    {
      korri,
      nixpkgs,
      nixpkgs-held,
      nixpkgs-eden,
      flake-utils,
      steam-engine-map,
      korri-listening,
      ...
    }:
    (import ./nix {
      inherit
        korri
        nixpkgs
        nixpkgs-held
        nixpkgs-eden
        flake-utils
        steam-engine-map
        korri-listening
        ;
    })
    // {
      ci = import ./nix {
        inherit
          korri
          nixpkgs
          nixpkgs-held
          nixpkgs-eden
          flake-utils
          steam-engine-map
          korri-listening
          ;
        gitConfigFile = "/run/korri-github-source-auth/gitconfig";
      };
    };
}
