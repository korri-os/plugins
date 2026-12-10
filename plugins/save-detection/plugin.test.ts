// Offline checks of @korri:save-detection (check.nix). Nothing leaves the
// machine: the handler only returns a question and reads an answer.
import { describe, expect, test } from "bun:test"
import * as plugin from "./plugin"
import { detect, question, schema, tokenPath } from "./detect"

const saves = "/var/lib/korri/users/abc/saves/ico"

describe("saves.detect", () => {
  test("the plugin declares that it uses AI and one handler", () => {
    expect(plugin.usesAi).toBe(true)
    expect(Object.keys(plugin.handlers)).toEqual(["saves.detect"])
  })

  test("without an answer it asks the spike's question about its game", () => {
    expect(detect({ gameId: "ico", saves })).toEqual({ _tag: "AiAsk", question, schema, game: "ico" })
    expect(question).toContain("Use absolute paths.")
    expect(schema.properties.saveLocations.items.properties.kind.enum).toEqual(["save", "savestate", "screenshot"])
  })

  test("with an answer it proposes token paths of save data only", () => {
    const answer = {
      saveLocations: [
        { path: `${saves}/save/ico-pc/memcard/`, kind: "save", why: "Memory card." },
        { path: `${saves}/save/ico-pc/memcard`, kind: "save", why: "Twice." },
        { path: `${saves}/save/ico-pc/states`, kind: "savestate", why: "States." },
        { path: `${saves}/.layer/var/lib/ico`, kind: "save", why: "Beside the program." },
        { path: `${saves}/.layer-work/x`, kind: "save", why: "Work." },
        { path: "/var/lib/korri/programs/ico/saves", kind: "save", why: "Program folder." },
        { path: `${saves}/save/ico-pc/config.toml`, kind: "save", why: "Settings." },
        { path: `${saves}/save/ico-pc/ico.ini`, kind: "save", why: "Settings." },
        { path: `${saves}/save/ico-pc/shots`, kind: "picture", why: "Unknown kind." },
        { path: saves, kind: "save", why: "The whole folder." },
      ],
    }
    expect(detect({ gameId: "ico", saves: saves + "/", answer })).toEqual({
      saveLocations: [
        { path: "{saves}/save/ico-pc/memcard", kind: "save", why: "Memory card." },
        { path: "{saves}/save/ico-pc/states", kind: "savestate", why: "States." },
      ],
    })
  })

  test("no locations is the model's 'nothing here yet'", () => {
    expect(detect({ gameId: "ico", saves, answer: { saveLocations: [] } })).toEqual({ saveLocations: [] })
  })

  test("token paths refuse escapes and keep save files", () => {
    expect(tokenPath(saves, `${saves}/a/../b`)).toBeUndefined()
    expect(tokenPath(saves, `${saves}/a//b`)).toBeUndefined()
    expect(tokenPath(saves, `${saves}-other/a`)).toBeUndefined()
    expect(tokenPath(saves, `${saves}/Balatro/1/save.jkr`)).toBe("{saves}/Balatro/1/save.jkr")
    expect(tokenPath(saves, `${saves}/layered/a`)).toBe("{saves}/layered/a")
    expect(tokenPath(saves, `${saves}/settings.jkr`)).toBeUndefined()
  })
})
