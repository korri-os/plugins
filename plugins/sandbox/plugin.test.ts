import assert from "node:assert/strict"
import { test } from "bun:test"
import * as plugin from "./plugin"
import type { PluginComposeInput, PluginLaunchOutput } from "../../contracts/generated/korrid"

test("declares one modifier, keyed default", () => {
  assert.deepEqual(Object.keys(plugin.modifiers), ["default"])
})

test("launch.compose returns the plan korrid wrapped, unchanged", () => {
  const plan = {
    command: "/korrid",
    args: ["bubblewrap-enter", "/bwrap", "--dev-bind", "/", "/", "--", "/korrid", "bubblewrap-exec", "--", "/game"],
    env: {},
    envUnset: [],
    directories: [],
    files: [],
    saveLocations: [],
  } as unknown as PluginLaunchOutput
  const input = {
    modifierId: "@korri:sandbox/default",
    runnerId: "@korri:mgba/mgba",
    plan,
    settings: {},
    config: {},
    files: {},
  } as unknown as PluginComposeInput
  assert.equal(plugin.handlers["launch.compose"](input), plan)
})
