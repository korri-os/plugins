// Offline checks of @korri:systems (plugins/systems/check.nix). korrid's own
// admission runs in the same check; these assert what korrid cannot know:
// the declaration is the one the per-game plugins made, and it adds nothing
// to a system a public plugin already declares except what that plugin
// lacks.
import { describe, expect, test } from "bun:test"
import * as plugin from "./plugin"

type Content = { extensions?: string[] }
type System = { title?: string; content?: Content }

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

async function publicSystems(): Promise<Map<string, Set<string>>> {
  const libretro = JSON.parse(process.env.PUBLIC_LIBRETRO_SYSTEMS ?? "") as Record<string, System>
  const declared = new Map<string, Set<string>>()
  const add = (id: string, system: System) => {
    const extensions = declared.get(id) ?? new Set<string>()
    for (const extension of system.content?.extensions ?? []) extensions.add(extension)
    declared.set(id, extensions)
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
      ps2: { title: "PlayStation 2", content: { extensions: ["iso"] } },
      ps4: { title: "PlayStation 4", content: { extensions: ["bin", "elf"] } },
      "xbox-360": { title: "Xbox 360", content: { extensions: ["iso", "xex"] } },
    })
  })

  test("adds to a public system only what the public declaration lacks", async () => {
    const declared = await publicSystems()
    const shared = Object.keys(plugin.systems).filter(id => declared.has(id))
    expect(shared).toEqual(["ps2"])
    for (const id of shared) {
      const own = (plugin.systems as Record<string, System>)[id].content?.extensions ?? []
      for (const extension of own) expect(declared.get(id)?.has(extension)).toBe(false)
    }
  })
})
