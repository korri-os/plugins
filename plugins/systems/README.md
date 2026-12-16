# Systems (`@korri:systems`)

A plugin folder (Korri ADR 0107) that declares systems and nothing else: no
programs, no runners, no games. Owner decision 2026-12-09 (Korri issue #690,
option B): systems live in one shared plugin.

Why: under Korri ADR 0111 a game is a library entry, not a plugin. Before
this plugin, some systems were declared only by a single game's plugin. With
that plugin disabled or absent, the system was unknown on the device:
`korri library folders add <folder> xbox-360` answered `UnknownSystem`, and
discovery found no new games in a `ps4` folder.

## What it declares

Each record is copied unchanged from the per-game plugins that declared it
(korri-plugins-private `main` at `1ef9dfb`; `2ship` from its installed copy
on aka). korrid unions the extensions, evidence and header rules of every
enabled plugin that declares the same system, and takes the title of the
first declaring plugin in plugin id order (Korri
`services/korrid/SCRIPTING.md`). So a device that still has those plugins
matches the same files as before.

| System | Title | Extensions | Copied from |
| --- | --- | --- | --- |
| `gba` | Game Boy Advance | `gba`, `agb`; logo byte evidence at offset 4 | `@simonwjackson:ffta-recomp` (`wario-land-4` declares the same) |
| `n64` | Nintendo 64 | `n64`, `z64`, `v64` | `@simonwjackson:2ship` |
| `nes` | Nintendo Entertainment System | `nes` | `@simonwjackson:vegas-dream` |
| `snes` | Super Nintendo | `sfc`, `smc` | `@simonwjackson:actraiser` |
| `ps2` | PlayStation 2 | `iso` | `@simonwjackson:ico` |
| `ps4` | PlayStation 4 | `bin`, `elf` | `@simonwjackson:sotc`, `bloodborne`, `gr2`, `grr`, `lbp3`, `tlg` (`bin`); `@simonwjackson:uncharted` (`bin`, `elf`) |
| `xbox-360` | Xbox 360 | `iso`, `xex` | `@simonwjackson:skate-3`, `fable-ii-recomp`, `the-simpsons-game` (`iso`); `@simonwjackson:nocturne` (`xex`) |
| `ps3` | PlayStation 3 | none | new, owner decision 2026-12-16 |
| `pc` | PC | none | new, owner decision 2026-12-16 |

### Title-only systems: `ps3` and `pc`

Owner decision 2026-12-16: a native port, recomp or decomp names the
system of its original machine in its library release. 3D Dot Game Heroes
and Tokyo Jungle came from the PS3; Diablo II and The Simpsons: Hit & Run
from the PC. No plugin declared either system, so the library showed the
bare id. These two records have a title and no content rules: their games
are hand library entries identified by hash, and no file in a library
folder should match them. `pc` is the id Korri's shell already draws a PC
card for (Core `clients/shell/packages/velvet/src/systems.ts`, where
`windows`, `dos` and `steam` are aliases of it).

None of the copied declarations has layouts, name evidence, headers or
`externalIds`, so this plugin has none.

### Systems a public runner also declares

A system exists on a device whether or not a runner for it is installed.
aka has no libretro core for `gba`, `nes` or `ps2`: when their per-game
plugins were disabled, korrid showed "system unavailable" for their library
folders. So this plugin also declares `gba`, `n64`, `nes` and `snes`.

On a device that also has a libretro core for one of them, matching does
not change. Each record here is a subset of libretro's
(`plugins/libretro/systems.nix`), with the same title: `gba` is identical,
and libretro adds to the others (`n64`: `ndd`; `nes`: byte evidence and a
header rule; `snes`: more extensions and a copier header rule). The union
is libretro's record, whichever plugin id comes first. `plugin.test.ts`
checks this.

`ps2` is also declared by the public PS2 runners `@korri:pcsx2` and
`@korri:play` (`ciso`, `cue`, `chd`). They lack `iso`, so this plugin adds
only `iso`. On a device with one of those runners, a `ps2` folder now also
matches `.iso` files. This is intended: an `.iso` in a `ps2` folder is a
PS2 game.

## What it leaves out

Systems that public plugins declare and no per-game plugin does (for
example `switch` by `@korri:eden`, `wiiu` by `@korri:cemu`, `gamecube` and
`wii` by `@korri:dolphin`) stay with those plugins.

Not included: `switch2` (`nup`), declared by `@simonwjackson:ocarina-of-time-switch2`
on aka. Its source is in neither plugin repository, so there is no reviewed
declaration to copy.

## Checks

`nix build .#checks.<system>.korri-systems-plugin` (`check.nix`):
korrid admits the folder under `@korri` (`korrid-dev-declaration`, the
first step of `korri-plugin-dev`), `plugin.ts` type-checks, and
`plugin.test.ts` asserts that the declaration is the one above, that a
device with libretro's `gba`, `n64`, `nes` or `snes` matches the same files
with this plugin as without it, that `ps2` gains only extensions the
public declaration lacks, and that `ps3` and `pc` have only a title and no
public plugin declares them.

## Install

From a Korri checkout:

```sh
nix run .#korri-plugin-dev -- <this repository>/plugins/systems --install @korri --host <device> --port <port>
```

It has no programs, so nothing is built or copied except the source.

## Publication

The plugin is not in the official catalog yet. The next catalog publish
should include it as `@korri:systems`; until then, install it as a plugin
folder as above.
