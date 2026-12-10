// `@korri:save-detection` (Core ADR 0122): after a session of a native
// game whose release names no save location, korrid asks this plugin which
// of the game's folders hold its saves. The plugin asks Korri's AI
// interface (Core ADR 0121) and turns the answer into proposed `paths`
// locations. A person accepts or rejects each one with `korri saves`.
//
// It performs no effects: `saves.detect` only returns the question and
// then the proposal (detect.ts).
import { detect } from "./detect.ts"

export const name = "save-detection"
export const title = "Save detection"
export const description =
  "Proposes where a native game keeps its saves, by asking your AI provider to look through the game's folders."

// Core ADR 0121, slice E: this plugin calls the AI interface. Each run
// sends the game's file names and some file contents to the device's AI
// provider.
export const usesAi = true

export const handlers = { "saves.detect": detect }
