# Native programs (`@korri:native`)

A plugin folder (Korri ADR 0107) with one runner, `program`, which has no
program of its own. It starts the program that a game's release names in
`catalog/library.yaml` (Korri ADR 0100, owner changes of 2026-12-08):

```yaml
releases:
  - id: sces-50760
    system: ps2
    identity: {kind: hash, value: 'sha256:…'}
    program: /var/lib/korri/programs/ico/ico-pc
    saves:
      save: {kind: save, path: ico-pc/ico-pc/memcard}
      states: {kind: savestate, path: ico-pc/ico-pc/states}
```

A release with `program` runs through `@korri:native/program` unless a game,
release, profile or launch `runner` names another runner. korrid refuses the
launch when the program is missing or not executable.

The plan:

| Field | Value |
| --- | --- |
| command | the release's program |
| args | the game file |
| cwd | the program's folder |
| `XDG_DATA_HOME`, `XDG_CONFIG_HOME` | the save root when the release names saves; otherwise `<save root>/save` |
| `XDG_CACHE_HOME` | `<account root>/.cache` |
| `SDL_VIDEODRIVER`, `SDL_VIDEO_DRIVER` | `x11` |
| saveLocations | the release's `saves`; otherwise one location, `save`, at `<save root>/save` |

The library's existing place values change the plan as for any runner:
`args: {prepend, append}` wraps the game file, `cwd` replaces the folder,
`env` sets or removes variables.

Install on a device:

```sh
nix run .#korri-plugin-dev -- plugins/native --install @korri
```

(from a Korri checkout, with this repository's `plugins/native` path).
