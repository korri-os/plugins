// `@korri:systems`, a plugin folder (Korri ADR 0107) that declares systems
// and nothing else: no programs, no runners, no games. Owner decision
// 2026-12-09 (Korri issue #690, option B): a system exists on a device
// whether or not a game's plugin or a runner for it is installed, so that a
// library folder can be paired with it and discovery finds its games
// (Korri ADR 0111: a game is a library entry, not a plugin).
//
// Each record is copied unchanged from the per-game plugins that declared
// it (korri-plugins-private main, 1ef9dfb). korrid unions the extensions,
// evidence and header rules of every enabled plugin that declares the same
// system (Core SCRIPTING.md), so a device that still has those plugins
// matches the same files as before. README.md lists the sources.
export const name = "systems"
export const title = "Systems"
export const description =
  "Declares the systems that only single-game plugins used to declare, so their library folders work without them."

export const systems = {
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
