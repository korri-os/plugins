import type { PluginLaunchOutput } from "../../contracts/generated/korrid"
import { composeLaunch, describeSettings, validateSettings } from "./compose"

// Mirrors the launch.compose treaty. Move this type to the generated import
// when the pinned Korri input includes PluginComposeInput; do not pin a branch.
export interface SettingsTree {
  [key: string]: string | number | boolean | SettingsTree
}

export interface PluginComposeInput {
  modifierId: string
  runnerId: string
  familyId?: string
  plan: PluginLaunchOutput
  settings: SettingsTree
  config: { append?: string }
  files: Record<string, string>
  display?: { width: number; height: number }
}

export const name = "gamescope"
export const title = "Gamescope"
export const description = "Runs a game in nested Gamescope with scaling and a frame-rate limit."

// Core ADR 0107: the folder's one program; references are <program>/<path key>.
export const programs = {
  gamescope: {
    nix: { flake: "../..#korri-gamescope-program" },
    paths: {
      gamescope: "bin/gamescope",
      "display-change": "bin/gamescope-display-change",
    },
  },
}

export const modifiers = {
  default: { displayChange: "gamescope/display-change" },
}
export const handlers = {
  "launch.compose": composeLaunch,
  "settings.describe": describeSettings,
  "settings.validate": validateSettings,
}
