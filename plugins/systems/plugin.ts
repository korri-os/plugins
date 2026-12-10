// `@korri:systems`, a plugin folder (Korri ADR 0107) that declares systems
// and nothing else: no programs, no runners, no games. Owner decision
// 2026-12-09 (Korri issue #690, option B): a system exists on a device
// whether or not a game's plugin or a runner for it is installed, so that a
// library folder can be paired with it and discovery finds its games
// (Korri ADR 0111: a game is a library entry, not a plugin).
//
// Each record is copied unchanged from the per-game plugins that declared
// it (korri-plugins-private main, 1ef9dfb). That includes the systems a
// public runner also declares (gba, n64, nes, snes): a device without that
// runner still has the system. korrid unions the extensions,
// evidence and header rules of every enabled plugin that declares the same
// system (Core SCRIPTING.md), so a device that still has those plugins
// matches the same files as before. README.md lists the sources.
export const name = "systems"
export const title = "Systems"
export const description =
  "Declares the systems that single-game plugins used to declare, so their library folders work without them or a runner."

export const systems = {
  // @simonwjackson:ffta-recomp (and wario-land-4, the same record). The
  // public libretro declaration is identical (plugins/libretro/systems.nix).
  gba: {
    title: "Game Boy Advance",
    content: {
      extensions: ["gba", "agb"],
      evidence: {
        bytes: [{ offset: 4, hex: "24ffae51699aa2213d84820a84e409ad" }],
      },
    },
  },
  // @simonwjackson:2ship (installed on aka). libretro declares the same
  // extensions and `ndd`.
  n64: {
    title: "Nintendo 64",
    content: { extensions: ["n64", "z64", "v64"] },
  },
  // @simonwjackson:vegas-dream. libretro declares `nes` with byte evidence
  // and a header rule.
  nes: {
    title: "Nintendo Entertainment System",
    content: { extensions: ["nes"] },
  },
  // @simonwjackson:actraiser. libretro declares `sfc`, `smc` and more.
  snes: {
    title: "Super Nintendo",
    content: { extensions: ["sfc", "smc"] },
  },
  // @simonwjackson:ico. The public PS2 runners (@korri:pcsx2, @korri:play)
  // declare ps2 without `iso`; this adds only `iso`.
  ps2: {
    title: "PlayStation 2",
    content: { extensions: ["iso"] },
  },
  // @simonwjackson:sotc, bloodborne, gr2, grr, lbp3 and tlg declare `bin`;
  // @simonwjackson:uncharted declares `bin` and `elf`.
  ps4: {
    title: "PlayStation 4",
    content: { extensions: ["bin", "elf"] },
  },
  // @simonwjackson:skate-3, fable-ii-recomp and the-simpsons-game declare
  // `iso`; @simonwjackson:nocturne declares `xex`.
  "xbox-360": {
    title: "Xbox 360",
    content: { extensions: ["iso", "xex"] },
  },
}
