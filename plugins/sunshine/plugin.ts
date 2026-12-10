// @korri:sunshine, a plugin folder (Korri ADR 0107, 0117): the Sunshine
// stream host. The plugin host runs the unit files of the `sunshine`
// program as written and opens the Moonlight protocol's ports.
import { describeSettings, validateSettings, renderSettings } from "./settings"

export const name = "sunshine"
export const title = "Sunshine streaming host"

export const programs = {
  sunshine: {
    nix: { flake: "../..#korri-sunshine-program" },
    paths: {
      runtime: "bin/korri-sunshine-run",
      setup: "bin/korri-sunshine-input-seat-setup",
      sleep: "bin/sleep",
      service: "lib/systemd/system/korri-sunshine.service",
      "certificate-socket": "lib/systemd/system/korri-sunshine-certificate-control.socket",
      "input-setup": "lib/systemd/system/korri-sunshine-input-setup.service",
    },
  },
}

export const services = [
  "sunshine/service",
  "sunshine/certificate-socket",
  "sunshine/input-setup",
]

export const ports = {
  allowedTCPPorts: [47984, 47989, 48010],
  allowedUDPPorts: [47998, 47999, 48000, 48002, 48010],
}

export const handlers = {
  "settings.describe": describeSettings,
  "settings.validate": validateSettings,
  "settings.render": renderSettings,
}
