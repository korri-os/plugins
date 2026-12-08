# Dev plugins (DEV-ONLY, not for publication)

A stress test of Korri's proposed plugin model (Korri ADR 0107, proposed;
`docs/briefs/2026-12-08-public-plugins-on-programs.md` in Korri). Each folder is
the installed plugin source of `plugins/<name>` with a placeholder `programs`
export: one program per `plugin.nix` file key, named
`../..#dev.<name>.<key>` (`nix/dev-programs.nix`). The program is the exact
store output that holds `files.<key>`, so `plugin.nix` stays the one source.

- Plugins with no `files` (providers, declarations only) have no `programs`.
- `hosts`, `ports`, `credentialHost`, `services` units and `requires` stay in
  `plugin.nix`: the dev route cannot express them.
- The 5 libretro folders (`mgba`, `fake08`, `gambatte`, `melonds`, `wasm4`)
  are generated: `nix/dev-plugins-libretro.sh <core>...` writes them from
  `plugins/libretro/core-plugin.nix` `devSource`. Do not edit them by hand.

Put one on a development device with Korri's `nix run .#korri-plugin-dev --
dev-plugins/<name>`.
