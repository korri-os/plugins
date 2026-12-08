# Native programs (`@korri:native`)

A plugin folder (Korri ADR 0107) with one runner, `program`, which has no
program of its own. It starts the program that a game's release names in
`catalog/library.yaml` (Korri ADR 0100, owner changes of 2026-12-08):

```yaml
releases:
  - id: sces-50760
    system: ps2
    identity: {kind: hash, value: 'sha256:…'}
    program: /var/lib/korri/programs/ico/ico
    paths:
      save: ico-pc/ico-pc/memcard
      states: ico-pc/ico-pc/states
      screenshots: ico-pc/ico-pc/screenshots
      logs: ico-pc/ico-pc/logs
```

A release with `program` runs through `@korri:native/program` unless a game,
release, profile or launch `runner` names another runner. korrid refuses the
launch when the program is missing or not executable.

`paths` names the program's folders by fixed keys (Korri ADR 0100); korrid
checks them and resolves them to absolute paths:

| Key | Base | List | Korri does |
| --- | --- | --- | --- |
| `save` | the save root | yes | save location, kind save |
| `states` | the save root | yes | save location, kind savestate |
| `screenshots` | the save root | yes | save location, kind screenshot |
| `config` | the save root | yes | save location, kind save |
| `cache` | the game's cache folder, `<account root>/caches/<game>` | no | `XDG_CACHE_HOME` |
| `logs` | the save root | yes | writable, never synced |
| `cwd` | the program's folder | no | the working folder |

A single path keeps the bare key as its save location key; every entry of a
list takes `<key>:<path>`. Going from one path to a list changes the key.

The plan:

| Field | Value |
| --- | --- |
| command | the release's program |
| args | the game file |
| cwd | `paths.cwd`; otherwise the program's folder |
| `XDG_DATA_HOME`, `XDG_CONFIG_HOME` | the save root when the release names a save location; otherwise `<save root>/save` |
| `XDG_CACHE_HOME` | `paths.cache`; otherwise the game's cache folder |
| `SDL_VIDEODRIVER`, `SDL_VIDEO_DRIVER` | `x11` |
| directories | every save location, the cache folder and every `logs` folder |
| saveLocations | the release's save locations; otherwise one location, `save`, at `<save root>/save` |

The library's existing place values change the plan as for any runner:
`args: {prepend, append}` wraps the game file, `env` sets or removes
variables.

Install on a device:

```sh
nix run .#korri-plugin-dev -- plugins/native --install @korri
```

(from a Korri checkout, with this repository's `plugins/native` path).
