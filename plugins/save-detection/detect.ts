// The `saves.detect` turn (Core ADR 0122). korrid calls it twice:
//
// 1. With the game: it returns the question to ask, `{_tag: "AiAsk",
//    question, schema, game}`. korrid asks the device's AI provider with
//    the game's read and list tools (Core ADR 0121).
// 2. With the answer: it returns `{saveLocations: [{path, kind, why}]}`,
//    each path in token form, `{saves}/…`, ready for the release's `paths`
//    (Core ADR 0100).
//
// It never reads a file and keeps no state. It proposes save data only:
// never a folder inside the sandbox's layer (`{saves}/.layer`,
// `{saves}/.layer-work`), never a path outside the game's save folder, and
// never a settings file.

// The spike's question and answer schema (Core ADR 0122, the save spike of
// 2026-12-10), unchanged.
export const question =
  "Find this game's save data: what a player would lose if it were deleted, such as game progress, memory cards, save states and screenshots the player took. Use your tools to look through the game's folders. Propose save locations Korri should sync between devices: prefer whole folders that hold only save data; name a single file only when its folder also holds non-save data. Do not include caches, shader caches, logs, lock files, the program itself, or settings that are only configuration. Give each location a kind and a short reason. Use absolute paths."

export const schema = {
  type: "object",
  additionalProperties: false,
  required: ["saveLocations"],
  properties: {
    saveLocations: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["path", "kind", "why"],
        properties: {
          path: { type: "string" },
          kind: { type: "string", enum: ["save", "savestate", "screenshot"] },
          why: { type: "string" },
        },
      },
    },
  },
}

type Kind = "save" | "savestate" | "screenshot"
const KINDS: readonly string[] = ["save", "savestate", "screenshot"]

interface Location {
  path: string
  kind: Kind
  why: string
}

interface DetectInput {
  gameId: string
  // The game's save folder on the device, symlinks resolved: what
  // `{saves}` names.
  saves: string
  // The model's answer; it fits `schema` (korrid checked it).
  answer?: unknown
}

interface AiAsk {
  _tag: "AiAsk"
  question: string
  schema: unknown
  game: string
}

// A file whose name says it holds settings, not progress.
const SETTINGS = /(^|[._-])(config|settings|options|preferences|prefs|controls|keybinds?)([._-]|$)|\.(ini|cfg|conf)$/i

// The path in token form, or undefined when it is not save data Korri may
// sync: outside the save folder, the save folder itself, inside the
// layer, with `.`, `..` or empty parts, or a settings file.
export function tokenPath(saves: string, path: string): string | undefined {
  const base = saves.replace(/\/+$/, "")
  const trimmed = path.replace(/\/+$/, "")
  if (!trimmed.startsWith(base + "/")) return undefined
  const parts = trimmed.slice(base.length + 1).split("/")
  if (parts.some((part) => part === "" || part === "." || part === "..")) return undefined
  if (parts[0] === ".layer" || parts[0] === ".layer-work") return undefined
  if (SETTINGS.test(parts[parts.length - 1])) return undefined
  return "{saves}/" + parts.join("/")
}

export function detect(input: DetectInput): AiAsk | { saveLocations: Location[] } {
  if (input.answer === undefined) {
    return { _tag: "AiAsk", question, schema, game: input.gameId }
  }
  const answer = input.answer as { saveLocations?: { path?: unknown; kind?: unknown; why?: unknown }[] }
  const saveLocations: Location[] = []
  for (const location of answer.saveLocations ?? []) {
    if (typeof location.path !== "string" || typeof location.kind !== "string") continue
    if (!KINDS.includes(location.kind)) continue
    const path = tokenPath(input.saves, location.path)
    if (path === undefined || saveLocations.some((kept) => kept.path === path)) continue
    saveLocations.push({ path, kind: location.kind as Kind, why: typeof location.why === "string" ? location.why : "" })
  }
  return { saveLocations }
}
