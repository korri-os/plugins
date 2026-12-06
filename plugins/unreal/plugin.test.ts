import assert from "node:assert/strict"
import { test } from "bun:test"
import * as adapter from "./adapter"
import * as plugin from "./plugin"
import type {
  PluginComposeInput,
  PluginGameFacts,
  PluginIniStructure,
} from "../../contracts/generated/korrid"

const compose = (input: PluginComposeInput) => plugin.handlers["launch.compose"](input)

// Hot Wheels Unleashed on aka (read-only, 2026-12-05): the install listing
// as korrid gives it (`find -maxdepth 4`, folders end in `/`), and the
// structure of `Saved/SaveGames/GameUserSettings.ini`: section and key names,
// in file order. The game's own section carries ResolutionScale, Anisotropic
// and the base class's bUseVSync; the Engine section carries only
// bUseDesiredScreenHeight.
const install = "/a/steam-engine/steam/steamapps/common/HOT WHEELS UNLEASHED"
const saved = "/a/steam-engine/steam/steamapps/compatdata/1271700/pfx/drive_c/users/steamuser/AppData/Local/hotwheels/Saved"
const hotWheelsPaths = [
  "Engine/",
  "Manifest_DebugFiles_Win64.txt",
  "Manifest_NonUFSFiles_Win64.txt",
  "hotwheels/",
  "hotwheels.exe",
  "Engine/Binaries/",
  "Engine/Content/",
  "Engine/Plugins/",
  "hotwheels/Binaries/",
  "hotwheels/Content/",
  "Engine/Binaries/ThirdParty/",
  "hotwheels/Binaries/Win64/",
  "hotwheels/Content/Movies/",
  "hotwheels/Content/Paks/",
  "hotwheels/Binaries/Win64/EOSSDK-Win64-Shipping.dll",
  "hotwheels/Binaries/Win64/hotwheels-Win64-Shipping.exe",
  "hotwheels/Binaries/Win64/turbojpeg.dll",
  "hotwheels/Content/Paks/pakchunk0-WindowsNoEditor.pak",
]
const gameSection = "/Script/hotwheels.GameSpecificGameUserSettings"
const hotWheelsIni: PluginIniStructure = {
  sections: [
    {
      name: "ScalabilityGroups",
      keys: ["sg.ResolutionQuality", "sg.ViewDistanceQuality", "sg.AntiAliasingQuality", "sg.ShadowQuality"],
    },
    {
      name: gameSection,
      keys: ["ResolutionScale", "Presets", "AntiAlias", "TextureDetails", "Anisotropic", "bUseVSync", "FullscreenMode"],
    },
    { name: "/Script/Engine.GameUserSettings", keys: ["bUseDesiredScreenHeight"] },
  ],
  truncated: false,
}
function hotWheels(ini: PluginIniStructure = hotWheelsIni): PluginGameFacts {
  return {
    install,
    paths: hotWheelsPaths,
    files: [
      { path: `${saved}/Config/WindowsNoEditor/Engine.ini`, tags: ["config"], ini: { sections: [], truncated: false } },
      { path: `${saved}/SaveGames/GameUserSettings.ini`, tags: ["save"], ini },
      { path: `${saved}/SaveGames/PlayerProfile.sav`, tags: ["save"] },
    ],
  }
}
const plan = { command: "/korrid", args: ["bubblewrap-enter", "--", "/steam/run"] }
function request(changes: Partial<PluginComposeInput> = {}): PluginComposeInput {
  return {
    modifierId: "@korri:unreal/unreal",
    runnerId: "@korri:steam/engine",
    plan,
    settings: {},
    config: {},
    files: {},
    sharedSettings: { video: { vsync: false, "render-scale": 0.5, "anisotropic-filtering": "4x" } },
    game: hotWheels(),
    ...changes,
  }
}

test("Hot Wheels: every setting lands in the section that already carries its key", () => {
  const output = compose(request())
  assert.deepEqual(output.args, plan.args)
  assert.equal(output.command, plan.command)
  assert.deepEqual(output.iniUpdates, [
    {
      path: `${saved}/SaveGames/GameUserSettings.ini`,
      content: [
        `[${gameSection}]`,
        "bUseVSync=False",
        "ResolutionScale=50",
        "Anisotropic=4",
        "[ScalabilityGroups]",
        "sg.ResolutionQuality=50.000000",
        "",
      ].join("\n"),
    },
  ])
  assert.deepEqual(output.appliedSettings, [
    "video.vsync",
    "video.render-scale",
    "video.anisotropic-filtering",
  ])
  assert.equal(output.diagnostics, undefined)
})

test("detection: each Unreal marker alone is enough", () => {
  for (const marker of [
    "Engine/Binaries/",
    "Game/Content/Paks/pakchunk0-WindowsNoEditor.pak",
    "Game/Binaries/Win64/Game-Win64-Shipping.exe",
  ]) {
    assert.equal(adapter.isUnreal(["readme.txt", marker]), true, marker)
  }
  assert.equal(adapter.isUnreal(hotWheelsPaths), true)
})

test("detection: an EOS SDK DLL is not Unreal", () => {
  for (const paths of [
    ["EOSSDK-Win64-Shipping.dll", "Game.exe", "UnityPlayer.dll"],
    ["bin/EOSSDK-Win64-Shipping.dll", "bin/game.exe"],
    ["Game/Binaries/Win64/EOSSDK-Win64-Shipping.dll"],
    // A Godot-style pack and a Paks folder outside Content are not markers.
    ["Game.pck", "Paks/data.pak", "Engine.ini"],
  ]) {
    assert.equal(adapter.isUnreal(paths), false, JSON.stringify(paths))
    const input = request({ game: { ...hotWheels(), paths } })
    assert.equal(compose(input), input.plan)
  }
})

test("no confirmed install, nothing to translate, or no settings: the plan is unchanged", () => {
  for (const changes of [
    { game: undefined },
    { sharedSettings: undefined },
    { sharedSettings: { video: { msaa: "4x" } } },
  ] as Partial<PluginComposeInput>[]) {
    const input = request(changes)
    assert.equal(compose(input), input.plan)
  }
})

test("Saved/Config/Windows*/GameUserSettings.ini wins over another copy", () => {
  const facts = hotWheels()
  facts.files.push({
    path: `${saved}/Config/WindowsNoEditor/GameUserSettings.ini`,
    tags: ["config"],
    ini: hotWheelsIni,
  })
  const output = compose(request({ game: facts }))
  assert.equal(output.iniUpdates?.[0].path, `${saved}/Config/WindowsNoEditor/GameUserSettings.ini`)
})

test("no GameUserSettings.ini: nothing is written and each requested path is warned", () => {
  const facts = hotWheels()
  facts.files = facts.files.filter(file => !file.path.endsWith("GameUserSettings.ini"))
  const output = compose(request({ game: facts }))
  assert.equal(output.iniUpdates, undefined)
  assert.deepEqual(
    output.diagnostics?.map(d => [d.code, d.path?.join(".")]),
    [
      ["unreal-no-settings-file", "video.vsync"],
      ["unreal-no-settings-file", "video.render-scale"],
      ["unreal-no-settings-file", "video.anisotropic-filtering"],
    ],
  )
})

test("a base Unreal file: vsync goes to the Engine section; game-only keys are never invented", () => {
  const output = compose(
    request({
      game: hotWheels({
        sections: [
          { name: "ScalabilityGroups", keys: ["sg.ResolutionQuality"] },
          { name: "/Script/Engine.GameUserSettings", keys: ["ResolutionSizeX"] },
        ],
        truncated: false,
      }),
    }),
  )
  assert.equal(
    output.iniUpdates?.[0].content,
    "[/Script/Engine.GameUserSettings]\nbUseVSync=False\n[ScalabilityGroups]\nsg.ResolutionQuality=50.000000\n",
  )
  assert.deepEqual(output.diagnostics?.map(d => [d.code, d.path?.join(".")]), [
    ["unreal-no-section", "video.anisotropic-filtering"],
  ])
})

test("a file with neither section is left alone, with a warning per setting", () => {
  for (const ini of [
    { sections: [{ name: "/Script/Other.Settings", keys: ["x"] }], truncated: false },
    // Names past korrid's bounds might hold the key: no Engine fallback.
    { sections: [{ name: "/Script/Engine.GameUserSettings", keys: [] }], truncated: true },
  ]) {
    const output = compose(request({ game: hotWheels(ini) }))
    assert.equal(output.iniUpdates, undefined)
    assert.deepEqual(output.diagnostics?.map(d => d.code), [
      "unreal-no-section",
      "unreal-no-section",
      "unreal-no-section",
    ])
  }
  const facts = hotWheels()
  delete facts.files[1].ini
  const unreadable = compose(request({ game: facts }))
  assert.equal(unreadable.iniUpdates, undefined)
  assert.equal(unreadable.diagnostics?.[0].code, "unreal-no-settings-file")
})

test("anisotropic filtering: 2x..16x map to the factor; off is skipped with a warning", () => {
  for (const [choice, factor] of [["2x", 2], ["4x", 4], ["8x", 8], ["16x", 16]] as const) {
    const output = compose(request({ sharedSettings: { video: { "anisotropic-filtering": choice } } }))
    assert.equal(output.iniUpdates?.[0].content, `[${gameSection}]\nAnisotropic=${factor}\n`)
  }
  const off = compose(
    request({ sharedSettings: { video: { "anisotropic-filtering": "off", vsync: true } } }),
  )
  assert.equal(off.iniUpdates?.[0].content, `[${gameSection}]\nbUseVSync=True\n`)
  assert.deepEqual(off.appliedSettings, ["video.vsync"])
  assert.deepEqual(off.diagnostics, [
    {
      code: "unreal-unsupported-value",
      severity: "warning",
      message: "The Unreal adapter does not know the game's value for off, so video.anisotropic-filtering was not applied.",
      path: ["video", "anisotropic-filtering"],
    },
  ])
})

test("render scale rounds to whole percent within 10..100 and warns when it changes", () => {
  for (const [scale, percent, warned] of [
    [1, 100, false],
    [0.5, 50, false],
    [0.75, 75, false],
    [0.333, 33, true],
    [2, 100, true],
    [0.05, 10, true],
  ] as const) {
    const output = compose(request({ sharedSettings: { video: { "render-scale": scale } } }))
    assert.equal(
      output.iniUpdates?.[0].content,
      `[${gameSection}]\nResolutionScale=${percent}\n[ScalabilityGroups]\nsg.ResolutionQuality=${percent}.000000\n`,
    )
    assert.equal(output.diagnostics?.[0]?.code === "unreal-rounded", warned, String(scale))
  }
})

// Core ADR 0102: a runner that translates video.vsync keeps it. korrid then
// gives the adapter no video.vsync, so the runner's key stays as written.
test("a key the runner writes is not overwritten", () => {
  const runnerUpdate = {
    path: `${saved}/SaveGames/GameUserSettings.ini`,
    content: `[${gameSection}]\nbUseVSync=True\n`,
  }
  const output = compose(
    request({
      plan: { ...plan, iniUpdates: [runnerUpdate] },
      sharedSettings: { video: { "anisotropic-filtering": "8x" } },
    }),
  )
  assert.deepEqual(output.iniUpdates, [
    runnerUpdate,
    { path: runnerUpdate.path, content: `[${gameSection}]\nAnisotropic=8\n` },
  ])
  assert.ok(!output.iniUpdates?.[1].content.includes("bUseVSync"))
})

test("an unknown modifier id is refused", () => {
  assert.throws(() => compose(request({ modifierId: "@korri:unreal/other" })), /Unknown Unreal modifier/)
})

test("the plugin declares one modifier and only the compose handler", () => {
  assert.equal(plugin.name, "unreal")
  assert.deepEqual(plugin.modifiers, { unreal: { id: "@korri:unreal/unreal" } })
  assert.deepEqual(Object.keys(plugin.handlers), ["launch.compose"])
})
