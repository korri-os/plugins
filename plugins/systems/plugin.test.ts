// Offline checks of @korri:systems (plugins/systems/check.nix). korrid's own
// admission runs in the same check; these assert what korrid cannot know:
// the declaration is the one the per-game plugins made; on a device that
// also has a libretro core for gba, n64, nes or snes, files match as they
// did without this plugin; and ps2 gains only what the public PS2 runners
// lack.
import { describe, expect, test } from "bun:test"
import * as plugin from "./plugin"

type ByteRule = { offset: number; hex: string }
type Content = {
  extensions?: string[]
  evidence?: { bytes?: ByteRule[]; names?: string[] }
  header?: unknown[]
}
type System = { title?: string; content?: Content }

// What korrid matches files with: the union of every declaring plugin's
// content rules (Core services/korrid/src/plugin.rs, `union`).
type Rules = { extensions: Set<string>; bytes: Set<string>; names: Set<string>; header: Set<string> }
const rules = (): Rules => ({ extensions: new Set(), bytes: new Set(), names: new Set(), header: new Set() })
// The same rule whatever order its keys come in (systems.nix arrives
// through builtins.toJSON, which sorts them).
const canonical = (value: unknown): string =>
  JSON.stringify(value, (_, v) =>
    v !== null && typeof v === "object" && !Array.isArray(v)
      ? Object.fromEntries(Object.entries(v).sort(([a], [b]) => a.localeCompare(b)))
      : v,
  )
function addRules(into: Rules, system: System) {
  const content = system.content ?? {}
  for (const extension of content.extensions ?? []) into.extensions.add(extension)
  for (const rule of content.evidence?.bytes ?? []) into.bytes.add(canonical(rule))
  for (const name of content.evidence?.names ?? []) into.names.add(name)
  for (const rule of content.header ?? []) into.header.add(canonical(rule))
}
const sorted = (r: Rules) => ({
  extensions: [...r.extensions].sort(),
  bytes: [...r.bytes].sort(),
  names: [...r.names].sort(),
  header: [...r.header].sort(),
})

// The public plugins that declare systems in plugin.ts. libretro's systems
// come from plugins/libretro/systems.nix through PUBLIC_LIBRETRO_SYSTEMS.
const publicPlugins = [
  "android-app",
  "bitsybox",
  "cemu",
  "eden",
  "pyxel",
  "solarus",
  "steam",
  "zquest-classic",
]

type Public = { rules: Rules; titles: Set<string> }

// libretro's systems as one plugin: on a device each core is a plugin with
// its core's systems, and every record is the one in systems.nix.
async function publicSystems(): Promise<Map<string, Public>> {
  const libretro = JSON.parse(process.env.PUBLIC_LIBRETRO_SYSTEMS ?? "") as Record<string, System>
  const declared = new Map<string, Public>()
  const add = (id: string, system: System) => {
    const found = declared.get(id) ?? { rules: rules(), titles: new Set<string>() }
    addRules(found.rules, system)
    if (system.title !== undefined) found.titles.add(system.title)
    declared.set(id, found)
  }
  for (const [id, system] of Object.entries(libretro)) add(id, system)
  for (const name of publicPlugins) {
    const other = (await import(`../${name}/plugin.ts`)) as { systems?: Record<string, System> }
    for (const [id, system] of Object.entries(other.systems ?? {})) add(id, system)
  }
  return declared
}

describe("@korri:systems", () => {
  test("declares only systems", () => {
    expect(Object.keys(plugin).sort()).toEqual(["description", "name", "systems", "title"])
    expect(plugin.name).toBe("systems")
  })

  test("is the per-game plugins' declarations, unchanged", () => {
    expect(plugin.systems).toEqual({
      gba: {
        title: "Game Boy Advance",
        content: {
          extensions: ["gba", "agb"],
          evidence: { bytes: [{ offset: 4, hex: "24ffae51699aa2213d84820a84e409ad" }] },
        },
      },
      n64: { title: "Nintendo 64", content: { extensions: ["n64", "z64", "v64"] } },
      nes: { title: "Nintendo Entertainment System", content: { extensions: ["nes"] } },
      snes: { title: "Super Nintendo", content: { extensions: ["sfc", "smc"] } },
      ps2: { title: "PlayStation 2", content: { extensions: ["iso"] } },
      ps4: { title: "PlayStation 4", content: { extensions: ["bin", "elf"] } },
      "xbox-360": { title: "Xbox 360", content: { extensions: ["iso", "xex"] } },
      ps3: { title: "PlayStation 3" },
      pc: { title: "PC" },
    })
  })

  // A device with a libretro core for gba, n64, nes or snes matches the
  // same files with this plugin as without it, and shows the same title
  // whichever plugin id comes first.
  test("leaves matching unchanged for a system libretro declares in full", async () => {
    const declared = await publicSystems()
    const own = plugin.systems as Record<string, System>
    for (const id of ["gba", "n64", "nes", "snes"]) {
      const found = declared.get(id)
      expect(found).toBeDefined()
      const combined = rules()
      addRules(combined, own[id])
      for (const extension of found!.rules.extensions) combined.extensions.add(extension)
      for (const rule of found!.rules.bytes) combined.bytes.add(rule)
      for (const name of found!.rules.names) combined.names.add(name)
      for (const rule of found!.rules.header) combined.header.add(rule)
      expect(sorted(combined)).toEqual(sorted(found!.rules))
      expect([...found!.titles]).toEqual([own[id].title!])
    }
  })

  // A title-only system matches no file, and no public plugin declares it,
  // so its title is the only one a device shows.
  test("ps3 and pc are titles only, declared by no public plugin", async () => {
    const declared = await publicSystems()
    for (const id of ["ps3", "pc"] as const) {
      expect(Object.keys(plugin.systems[id])).toEqual(["title"])
      expect(declared.has(id)).toBe(false)
    }
  })

  test("adds to ps2 only what the public declaration lacks", async () => {
    const declared = await publicSystems()
    const shared = Object.keys(plugin.systems)
      .filter(id => declared.has(id))
      .sort()
    expect(shared).toEqual(["gba", "n64", "nes", "ps2", "snes"])
    for (const extension of plugin.systems.ps2.content.extensions) {
      expect(declared.get("ps2")?.rules.extensions.has(extension)).toBe(false)
    }
  })
})
