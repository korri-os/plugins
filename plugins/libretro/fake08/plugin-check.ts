// Read the actual generated module and manifest, not a parallel fixture.
import { readFileSync, statSync } from "node:fs"
import { resolve } from "node:path"
import assert from "node:assert/strict"

const [packagePath] = process.argv.slice(2)
const manifest = JSON.parse(readFileSync(`${packagePath}/manifest.json`, "utf8"))
const plugin = await import(resolve(packagePath, manifest.entry))
// The launch fixture of the generated folder (Core ADR 0107): its program's
// files under their retroarch/<key> names.
assert.equal(plugin.name, "fake08")
assert.deepEqual(plugin.systems, {
  pico8: {
    title: "PICO-8",
    content: { extensions: ["p8", "p8.png"] },
    externalIds: { wikidata: ["Q28456260"], screenscraper: ["234"] },
  },
})
assert.ok(!("discovery" in plugin))
assert.ok(!("sessionControls" in plugin))
assert.equal(plugin.runners.fake08.family, "@korri:retroarch")
assert.equal(plugin.runners.fake08.program, "retroarch/retroarch")
assert.equal(plugin.runners.fake08.core, "retroarch/fake08")
for (const key of ["retroarch/retroarch", "retroarch/retroarch-settings", "retroarch/autoconfig", "retroarch/fake08"]) {
  assert.ok(manifest.files[key].startsWith("/nix/store/"), key)
  assert.ok(
    key === "retroarch/autoconfig"
      ? statSync(manifest.files[key]).isDirectory()
      : statSync(manifest.files[key]).size > 0,
  )
}
const launch = plugin.handlers["launch.prepare"]({
  accountRoot: "/tmp/account",
  cacheRoot: "/tmp/cache",
  runnerId: "@korri:fake08/fake08",
  program: manifest.files["retroarch/retroarch"],
  corePath: manifest.files["retroarch/fake08"],
  contentPath: "/tmp/carts/intoruins.p8.png",
  files: manifest.files,
  artifacts: {},
})
assert.equal(launch.command, manifest.files["retroarch/retroarch"])
assert.deepEqual(launch.args, [
  "--config",
  "/tmp/account/retroarch.cfg",
  "-L",
  manifest.files["retroarch/fake08"],
  "/tmp/carts/intoruins.p8.png",
])
// Exercise the shipped helper with an original .p8.png path. RetroArch must
// pass it to FAKE-08 instead of its built-in image viewer (legacy launch-spec).
assert.ok(launch.files[0].content.includes('builtin_imageviewer_enable = "false"'))
for (const protection of [
  'kiosk_mode_enable = "true"',
  'menu_driver = "null"',
  'config_save_on_exit = "false"',
  'input_player1_reserved_device = "Korri Seat P1"',
]) {
  assert.ok(launch.files[0].content.includes(protection), protection)
}
assert.ok(launch.files[0].content.includes(manifest.files["retroarch/autoconfig"]))
assert.ok(
  plugin.handlers["settings.describe"]({ id: "@korri:fake08/fake08" }).schema.properties.drivers
    .properties.video,
)
assert.ok(
  !plugin.handlers["settings.describe"]({ id: "@korri:fake08/fake08" }).schema.properties
    .kiosk_mode_enable,
)
assert.equal(plugin.controls.quit.owner.id, "fake08")
console.log("FAKE-08 generated output, content, runtime files and protected helper passed")
