import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import { accessSync, constants, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import process from "node:process"
import type { PluginLaunchInput } from "../contracts/generated/korrid"
import * as plugin from "../plugins/solarus/plugin"

// korrid wraps every launch in bubblewrap (Core ADR 0015, ef6794a9d); a hosted
// runner's Nix sandbox refuses its user namespace. This fixture checks the
// plugin's plan and program, not the wrap, so it opts out explicitly.
const composition = { modifiers: [], withoutBubblewrap: true }

const { handlers, name, runners, systems } = plugin
assert.ok(!("discovery" in plugin))
assert.ok(!("sessionControls" in plugin))

// The plugin folder and its `solarus` program (Core ADR 0107);
// nix/folder-check.nix admits the folder as a device does.
const [folder, program, korridCli, recordArguments] = process.argv.slice(2)
assert(folder && program && korridCli && recordArguments)
const files = { "solarus/solarus": join(program, "bin/solarus-run") }
accessSync(files["solarus/solarus"], constants.X_OK)
assert.equal(name, "solarus")
assert.deepEqual(systems, {
  solarus: {
    title: "Solarus",
    content: { extensions: ["solarus"] },
    externalIds: { wikidata: ["Q60965320"], screenscraper: ["223"] },
  },
})
assert.deepEqual(runners, {
  solarus: { program: "solarus/solarus", systems: ["solarus"] },
})
assert.deepEqual(Object.keys(handlers), ["launch.prepare"])


const work = mkdtempSync(join(tmpdir(), "solarus-contract-"))
try {
  const accountRoot = join(work, "Player One '; $(exit 21)")
  for (const contentPath of [
    "/library/My quest.solarus",
    "/library/quest %s '; $(exit 19) #.solarus",
    "/library/quest/data.solarus.zip",
    "/library/unpacked quest/data",
  ]) {
    const input: PluginLaunchInput = {
      runnerId: "@korri:solarus/solarus",
      program: recordArguments,
      contentPath,
      accountRoot,
      saveRoot: join(accountRoot, "saves", "korri_plugin_test"),
      cacheRoot: join(work, "cache"),
      files,
      artifacts: {},
    }
    const expected = {
      command: recordArguments,
      args: [contentPath],
      env: { HOME: accountRoot },
      cwd: accountRoot,
      directories: [accountRoot],
    }
    assert.deepEqual(handlers["launch.prepare"](input), expected)
    assert.deepEqual(handlers["launch.prepare"]({
      ...input, overrides: { settings: {} },
    }), expected)
    const launch = spawnSync(korridCli, [
      "plugin-run", join(folder, "plugin.ts"), JSON.stringify(input),
      JSON.stringify(composition), "fixture",
    ], { encoding: "utf8", timeout: 30_000 })
    assert.equal(launch.status, 0, launch.stderr)
    assert.equal(launch.stdout, `${contentPath}\0${accountRoot}\0${accountRoot}\0`)

    for (const unsupported of [
      { runnerId: "@other:runner/runner" },
      { corePath: "/core.so" },
      { overrides: { config: { replace: "ignored settings" } } },
      { overrides: { settings: { plugin: { fullscreen: true } } } },
      { contentPath: undefined, ref: "123" },
      { contentPath: "-help" },
      { contentPath: "relative.solarus" },
      { contentPath: "/library/quest\0.solarus" },
      { accountRoot: "relative" },
      { accountRoot: "/account\0" },
    ]) {
      const invalid = { ...input, ...unsupported }
      assert.throws(() => handlers["launch.prepare"](invalid))
      const rejected = spawnSync(korridCli, [
        "plugin-run", join(folder, "plugin.ts"), JSON.stringify(invalid),
        JSON.stringify(composition), "fixture",
      ], { encoding: "utf8", timeout: 30_000 })
      assert.notEqual(rejected.status, 0, `accepted ${JSON.stringify(unsupported)}; stderr=${rejected.stderr}; stdout=${rejected.stdout}`)
      assert.equal(rejected.stdout, "")
    }
  }
} finally {
  rmSync(work, { recursive: true, force: true })
}
console.log("Solarus folder: launch contract and sandbox checks passed")
