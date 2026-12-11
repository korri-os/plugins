# The `gamescope` program of the @korri:gamescope plugin folder (Core ADR
# 0107): the patched Gamescope and the display-change hook the modifier
# names.
{ pkgs, gamescopePackage }:
let
  displayChange = import ./display-change.nix { inherit pkgs; };
in
pkgs.runCommand "korri-gamescope-program"
  {
    passthru = { inherit gamescopePackage displayChange; };
  }
  ''
    mkdir -p "$out/bin"
    ln -s ${gamescopePackage}/bin/gamescope "$out/bin/gamescope"
    ln -s ${displayChange}/bin/gamescope-display-change "$out/bin/gamescope-display-change"
  ''
