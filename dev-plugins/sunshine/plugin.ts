import { describeSettings, validateSettings, renderSettings } from "./settings"

export const name = "sunshine"
export const title = "Sunshine streaming host"
// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "apps": { nix: { flake: "../..#dev.sunshine.apps", run: "share/sunshine/apps.json" } },
  "input-rules": { nix: { flake: "../..#dev.sunshine.input-rules", run: "lib/udev/rules.d/99-z-korri-sunshine-input.rules" } },
  "runtime": { nix: { flake: "../..#dev.sunshine.runtime", run: "bin/korri-sunshine-run" } },
  "setup": { nix: { flake: "../..#dev.sunshine.setup", run: "bin/korri-sunshine-input-seat-setup" } },
  "sunshine": { nix: { flake: "../..#dev.sunshine.sunshine", run: "bin/sunshine" } },
}
export const services = [
  "korri-sunshine",
  "korri-sunshine-certificate-control.socket",
  "korri-sunshine-input-setup",
]

export const handlers = {
  "settings.describe": describeSettings,
  "settings.validate": validateSettings,
  "settings.render": renderSettings,
}
