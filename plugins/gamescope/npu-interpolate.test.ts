// video.npu-interpolate: patch 0010's --npu-interpolate, off unless a layer
// turns it on (it adds about one frame of latency).
import assert from "node:assert/strict"
import { test } from "bun:test"
import * as plugin from "./plugin"
import type { PluginComposeInput } from "./plugin"

const { handlers } = plugin
const compose = (input: PluginComposeInput) => handlers["launch.compose"](input)

function request(settings: PluginComposeInput["settings"]): PluginComposeInput {
  return {
    modifierId: "@korri:gamescope/default",
    runnerId: "@korri:native/native",
    plan: { command: "/game/run", args: ["--level", "1"] },
    config: {},
    files: { "gamescope/gamescope": "/package/bin/gamescope" },
    display: { width: 1216, height: 2688 },
    settings: { plugin: settings },
  }
}

test("NPU interpolation is off when no layer sets it", () => {
  const args = compose(request({})).args
  assert.ok(!args.includes("--npu-interpolate"))
})

test("a true video.npu-interpolate adds --npu-interpolate before the game", () => {
  const args = compose(request({ video: { "npu-interpolate": true } })).args
  assert.equal(args.filter(word => word === "--npu-interpolate").length, 1)
  assert.ok(args.indexOf("--npu-interpolate") < args.indexOf("--"))
  // It follows the reshade options and precedes xwayland-count in argv order.
  const both = compose(
    request({ video: { "npu-interpolate": true }, window: { "xwayland-count": 2 } }),
  ).args
  assert.ok(both.indexOf("--npu-interpolate") < both.indexOf("--xwayland-count"))
})

test("false keeps it off, and a non-boolean is a diagnostic that is skipped", () => {
  assert.ok(!compose(request({ video: { "npu-interpolate": false } })).args.includes("--npu-interpolate"))
  for (const value of ["true", 1, "on"]) {
    const report = handlers["settings.validate"]({ values: { plugin: { video: { "npu-interpolate": value } } } })
    assert.equal(report.valid, false)
    assert.deepEqual(report.diagnostics.map(item => item.path), [["plugin", "video", "npu-interpolate"]])
    assert.ok(!compose(request({ video: { "npu-interpolate": value } })).args.includes("--npu-interpolate"))
  }
})

test("the schema names the latency cost and defaults to off", () => {
  const { schema } = handlers["settings.describe"]({ id: "@korri:gamescope/default" })
  const leaf = schema.properties?.video.properties?.["npu-interpolate"]
  assert.ok(leaf)
  assert.equal(leaf.type, "boolean")
  assert.equal(leaf.default, false)
  assert.match(leaf.description, /latency/)
  assert.match(leaf.description, /--npu-interpolate/)
})
