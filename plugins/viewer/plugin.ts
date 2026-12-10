// @korri:viewer, a plugin folder (Korri ADR 0107, 0117). Settings belong to
// the Rust viewer (ADRs 0061 and 0099 in Core). The plugin host runs the
// unit file of the `viewer` program as written.
import { describeSettings, validateSettings, renderSettings } from "./settings"

export const name = "viewer"
export const title = "Korri viewer"

export const programs = {
  viewer: {
    nix: { flake: "../..#korri-viewer-program" },
    paths: {
      viewer: "bin/korri-viewer",
      mapping: "share/moonlight/korri-inputplumber-gamecontrollerdb.txt",
      "identity-bootstrap": "bin/korri-viewer-identity-bootstrap",
      // korrid refuses this plugin unless these bytes equal its own copy.
      treaty: "share/korri-viewer/viewer.ts",
      install: "bin/install",
      sleep: "bin/sleep",
      unit: "lib/systemd/system/korri-viewer-setup.service",
    },
  },
}

export const services = ["viewer/unit"]

export const runners = {
  viewer: { program: "viewer/viewer" },
}

export const handlers = {
  "settings.describe": describeSettings,
  "settings.validate": validateSettings,
  "settings.render": renderSettings,
}
