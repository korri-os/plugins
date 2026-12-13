// @korri:tailscale, a plugin folder (Korri ADR 0107, 0117). The plugin host
// runs the unit file of the `tailscale` program as written, opens the port
// and makes the account socket. No logo: the plugin ships no Tailscale mark
// (README.md, "Logo").
export const name = "tailscale"
export const title = "Tailscale"

export const programs = {
  tailscale: {
    nix: { flake: "../..#korri-tailscale-program" },
    paths: {
      daemon: "bin/tailscaled",
      account: "bin/korri-tailscale-account",
      unit: "lib/systemd/system/tailscaled.service",
      dns: "lib/tmpfiles.d/korri-tailscale-dns.conf",
    },
  },
}

export const services = ["tailscale/unit"]
export const ports = { allowedUDPPorts: [41641] }

// Core ADR 0089: korrid shows this sign-in, and offers it as a setup step.
// The account host drives the plugin's own tailscale CLI.
export const account = {
  title: "Tailscale",
  program: "tailscale/account",
  offer: "Private network: reach your devices from anywhere",
}
