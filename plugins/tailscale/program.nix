# The `tailscale` program of the @korri:tailscale plugin folder (Korri ADR
# 0107, 0117): tailscaled, its CLI, the account host (Korri ADR 0089) and
# the unit file the plugin host runs as written, and the polkit rule that
# lets tailscaled set its own link's DNS in systemd-resolved (korri#703).
{ pkgs }:
let
  account = import ./account-host.nix { inherit pkgs; };
in
pkgs.runCommand "korri-tailscale-program" { passthru = { inherit account; }; } ''
  mkdir -p "$out/bin" "$out/lib/systemd/system" "$out/lib/tmpfiles.d" "$out/share/polkit-1/rules.d"
  ln -s ${pkgs.tailscale}/bin/tailscaled ${pkgs.tailscale}/bin/tailscale "$out/bin/"
  ln -s ${account}/bin/korri-tailscale-account "$out/bin/"
  cp ${./tailscaled.service} "$out/lib/systemd/system/tailscaled.service"
  rules="$out/share/polkit-1/rules.d/50-korri-tailscale-dns.rules"
  cp ${./tailscaled-dns.rules} "$rules"
  substitute ${./tailscaled-dns.tmpfiles} "$out/lib/tmpfiles.d/korri-tailscale-dns.conf" \
    --subst-var-by rules "$rules"
''
