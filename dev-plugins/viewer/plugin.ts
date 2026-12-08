// Settings belong to the Rust viewer (ADRs 0061 and 0099 in Core).
import { describeSettings, validateSettings, renderSettings } from "./settings"

export const name = "viewer"
export const title = "Korri viewer"
export const services = ["korri-viewer-setup"]

// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "identity-bootstrap": { nix: { flake: "../..#dev.viewer.identity-bootstrap", run: "bin/korri-viewer-identity-bootstrap" } },
  "mapping": { nix: { flake: "../..#dev.viewer.mapping", run: "share/moonlight/korri-inputplumber-gamecontrollerdb.txt" } },
  "treaty": { nix: { flake: "../..#dev.viewer.treaty", run: "share/korri-viewer/viewer.ts" } },
  "viewer": { nix: { flake: "../..#dev.viewer.viewer", run: "bin/korri-viewer" } },
}
export const runners = {
  viewer: { program: "viewer" },
}

export const handlers = {
  "settings.describe": describeSettings,
  "settings.validate": validateSettings,
  "settings.render": renderSettings,
}
