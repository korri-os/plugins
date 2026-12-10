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
(korri-plugins-private `main` at `1ef9dfb`). korrid unions the extensions,
evidence and header rules of every enabled plugin that declares the same
system, and takes the title of the first declaring plugin in plugin id
order (Korri `services/korrid/SCRIPTING.md`). So a device that still has
those plugins matches the same files as before.

| System | Title | Extensions | Copied from |
| --- | --- | --- | --- |
| `ps2` | PlayStation 2 | `iso` | `@simonwjackson:ico` |
| `ps4` | PlayStation 4 | `bin`, `elf` | `@simonwjackson:sotc`, `bloodborne`, `gr2`, `grr`, `lbp3`, `tlg` (`bin`); `@simonwjackson:uncharted` (`bin`, `elf`) |
| `xbox-360` | Xbox 360 | `iso`, `xex` | `@simonwjackson:skate-3`, `fable-ii-recomp`, `the-simpsons-game` (`iso`); `@simonwjackson:nocturne` (`xex`) |

None of these declarations has layouts, evidence, headers or `externalIds`,
so this plugin has none.

`ps2` is also declared by the public PS2 runners `@korri:pcsx2` and
`@korri:play` (`plugins/libretro/systems.nix`: `ciso`, `cue`, `chd`). They
lack `iso`, so this plugin adds only `iso`. On a device with one of those
runners, a `ps2` folder now also matches `.iso` files. This is intended: an
`.iso` in a `ps2` folder is a PS2 game.

## What it leaves out

Systems that a public plugin already declares, where the per-game
declaration adds nothing the public one lacks:

| System | Per-game plugin | Public declaration that covers it |
| --- | --- | --- |
| `gba` | `@simonwjackson:ffta-recomp`, `wario-land-4` (`gba`, `agb`, logo evidence) | libretro `systems.nix` (identical) |
| `nes` | `@simonwjackson:vegas-dream` (`nes`) | libretro `systems.nix` (`nes` and more) |
| `snes` | `@simonwjackson:actraiser` (`sfc`, `smc`) | libretro `systems.nix` (`sfc`, `smc` and more) |
| `n64` | `@simonwjackson:2ship` (`n64`, `z64`, `v64`; on aka, source only in the archived public history) | libretro `systems.nix` (`z64`, `n64`, `v64`, `ndd`) |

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
`plugin.test.ts` asserts that the declaration is the one above and that it
adds to a public system only extensions the public declaration lacks.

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
