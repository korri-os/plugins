import type { PluginComposeInput, PluginLaunchOutput } from "../../contracts/generated/korrid"

export const name = "sandbox"
export const title = "Sandbox"
export const description = "Runs each game inside bubblewrap. Turn it off for a game, a system or the device."

// Korri's config names this modifier `@korri:sandbox`. Its `enabled` is the
// person's switch for korrid's bubblewrap wrapping (Core ADR 0015). korrid
// wraps the runner itself, before any modifier composes the plan, so this
// declaration returns the plan unchanged.
export const modifiers = {
  default: {},
}

export const handlers = {
  "launch.compose": (input: PluginComposeInput): PluginLaunchOutput => input.plan,
}
