# The `tailscale` program of the @korri:tailscale plugin folder (Korri ADR
# 0107, 0117): tailscaled, its CLI, the account host (Korri ADR 0089) and
# the unit file the plugin host runs as written.
{ pkgs }:
let
  account = import ./account-host.nix { inherit pkgs; };
in
pkgs.runCommand "korri-tailscale-program" { passthru = { inherit account; }; } ''
  mkdir -p "$out/bin" "$out/lib/systemd/system"
  ln -s ${pkgs.tailscale}/bin/tailscaled ${pkgs.tailscale}/bin/tailscale "$out/bin/"
  ln -s ${account}/bin/korri-tailscale-account "$out/bin/"
  cp ${./tailscaled.service} "$out/lib/systemd/system/tailscaled.service"
''
