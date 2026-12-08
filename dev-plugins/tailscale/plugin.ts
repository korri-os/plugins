// The build composition supplies the publisher namespace before Nix signing.
export const name = "tailscale"
export const title = "Tailscale"
// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "korri-tailscale-account": { nix: { flake: "../..#dev.tailscale.korri-tailscale-account", run: "bin/korri-tailscale-account" } },
  "tailscale": { nix: { flake: "../..#dev.tailscale.tailscale", run: "bin/tailscale" } },
  "tailscaled": { nix: { flake: "../..#dev.tailscale.tailscaled", run: "bin/tailscaled" } },
}
export const services = ["tailscaled"]

// Core ADR 0089: korrid shows this sign-in, and offers it as a setup step.
// The account host drives the plugin's own tailscale CLI. No logo: the
// plugin ships no Tailscale mark (README.md, "Logo").
export const account = {
  title: "Tailscale",
  program: "korri-tailscale-account",
  offer: "Private network: reach your devices from anywhere",
}
