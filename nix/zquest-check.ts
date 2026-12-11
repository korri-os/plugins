import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import { accessSync, constants } from "node:fs"
import { join } from "node:path"
import process from "node:process"
import type { PluginLaunchInput } from "../contracts/generated/korrid"
import * as plugin from "../plugins/zquest-classic/plugin"

// korrid wraps every launch in bubblewrap (Core ADR 0015, ef6794a9d); a hosted
// runner's Nix sandbox refuses its user namespace. This fixture checks the
// plugin's plan and program, not the wrap, so it opts out explicitly.
const composition = { modifiers: [], withoutBubblewrap: true }

const { handlers, name, runners, systems } = plugin
assert.ok(!("discovery" in plugin))
assert.ok(!("sessionControls" in plugin))

// The plugin folder and its `zquest-classic` program (Core ADR 0107);
// nix/folder-check.nix admits the folder as a device does.
const [folder, program, korridCli, recordArguments] = process.argv.slice(2)
assert(folder && program && korridCli && recordArguments)
const files = { "zquest-classic/zplayer": join(program, "bin/zplayer") }
accessSync(files["zquest-classic/zplayer"], constants.X_OK)
assert.equal(name, "zquest-classic")
assert.deepEqual(systems, {
  "zelda-classic": {
    title: "Zelda Classic Quest",
    content: { extensions: ["qst"] },
    externalIds: { wikidata: ["Q122171496"] },
  },
})
assert.deepEqual(runners, {
  zplayer: {
    program: "zquest-classic/zplayer",
    systems: ["zelda-classic"],
  },
})
assert.deepEqual(Object.keys(handlers), ["launch.prepare"])

for (const contentPath of [
  "/library/Quest.qst",
  "/library/Quest %s '; $(exit 19) #.QST",
]) {
  const input: PluginLaunchInput = {
    runnerId: "@korri:zquest-classic/zplayer",
    program: recordArguments,
    contentPath,
    accountRoot: "/accounts/Player One '; $(exit 21)",
    saveRoot: "/accounts/Player One '; $(exit 21)/saves/public-room",
    cacheRoot: "/cache",
    files,
    artifacts: {},
  }
  const args = ["--", contentPath, `${input.accountRoot}/zquest-classic`]
  assert.deepEqual(handlers["launch.prepare"](input), {
    command: recordArguments,
    args,
    env: {},
  })
  const result = spawnSync(
    korridCli,
    [
      "plugin-run", join(folder, "plugin.ts"), JSON.stringify(input),
      JSON.stringify(composition), "fixture",
    ],
    { encoding: "utf8" },
  )
  assert.equal(result.status, 0, result.stderr)
  assert.equal(result.stdout, `${args.join("\0")}\0`)
  for (const unsupported of [
    { contentPath: undefined, ref: "123" },
    { corePath: "/core.so" },
    { overrides: { config: { replace: "unsupported" } } },
    { overrides: { settings: { plugin: { unsupported: true } } } },
  ]) {
    assert.throws(() =>
      handlers["launch.prepare"]({ ...input, ...unsupported }),
    )
    const rejected = spawnSync(
      korridCli,
      [
        "plugin-run",
        join(folder, "plugin.ts"),
        JSON.stringify({ ...input, ...unsupported }),
        JSON.stringify(composition), "fixture",
      ],
      { encoding: "utf8" },
    )
    assert.notEqual(rejected.status, 0, `accepted ${JSON.stringify(unsupported)}; stderr=${rejected.stderr}; stdout=${rejected.stdout}`)
    assert.equal(rejected.stdout, "")
  }
}
console.log(
  "ZQuest folder: contract and sandboxed launch checks passed",
)
