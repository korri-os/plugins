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
// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "display-change": { nix: { flake: "../..#dev.gamescope.display-change", run: "bin/gamescope-display-change" } },
  "gamescope": { nix: { flake: "../..#dev.gamescope.gamescope", run: "bin/gamescope" } },
}

export const modifiers = {
  gamescope: { id: "@korri:gamescope/gamescope", displayChange: "display-change" },
}
export const handlers = {
  "launch.compose": composeLaunch,
  "settings.describe": describeSettings,
  "settings.validate": validateSettings,
}
