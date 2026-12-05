import type { PluginLaunchOutput, ProvisionedFile } from "../../contracts/generated/korrid"
import { composeLaunch } from "./adapter"

// Mirrors the launch.compose treaty with Core's engine-adapter facts (Core
// ADR 0102: `sharedSettings`, `game`, `iniUpdates`, `diagnostics`). Move these
// types to the generated import when the pinned Korri input includes them; do
// not pin a branch.
export interface SettingsTree {
  [key: string]: string | number | boolean | SettingsTree
}

export interface PluginIniStructure {
  sections: { name: string; keys: string[] }[]
  truncated: boolean
}

export interface PluginGameFile {
  path: string
  tags: string[]
  ini?: PluginIniStructure
}

export interface PluginGameFacts {
  install: string
  paths: string[]
  files: PluginGameFile[]
}

export interface Diagnostic {
  code: string
  severity: "error" | "warning" | "info"
  message: string
  path?: string[]
}

export type ComposeOutput = PluginLaunchOutput & {
  iniUpdates?: ProvisionedFile[]
  diagnostics?: Diagnostic[]
}

export interface PluginComposeInput {
  modifierId: string
  runnerId: string
  familyId?: string
  plan: ComposeOutput
  settings: SettingsTree
  config: { append?: string }
  files: Record<string, string>
  display?: { width: number; height: number }
  sharedSettings?: SettingsTree
  game?: PluginGameFacts
}

export const name = "unreal"
export const title = "Unreal Engine settings"
export const description =
  "Writes Korri's vsync, render scale and anisotropic filtering into an Unreal game's GameUserSettings.ini."

export const modifiers = {
  unreal: { id: "@korri:unreal/unreal" },
}

export const handlers = {
  "launch.compose": composeLaunch,
}
