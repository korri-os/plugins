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
    # Korri's player treaty with per-load headers (contracts/player, ADR 0114).
    # Use the owner's reviewed slice-2 treaty pin. The next Core (`korri`) bump past it deletes this
    # input and its three uses below; nix/default.nix then takes the treaty
    # from `korri` (services/korri-player/README.md, "Korri's treaty").
    korri-listening = {
      url = "github:korri-os/korri/a778e226f74731a813d0af6dda953a21c626765d";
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
