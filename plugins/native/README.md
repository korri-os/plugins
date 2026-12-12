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
      save: "{saves}/ico-pc/ico-pc/memcard"
      states: "{saves}/ico-pc/ico-pc/states"
      screenshots: "{saves}/ico-pc/ico-pc/screenshots"
      logs: "{saves}/ico-pc/ico-pc/logs"
      cache: "{cache}"
      cwd: "{program-dir}"
```

A release with `program` runs through `@korri:native/program` unless a game,
release, profile or launch `runner` names another runner. korrid refuses the
launch when the program is missing or not executable.

`paths` names the program's folders by fixed keys (Korri ADR 0100). Every
value names its base folder: it starts with a token, the recommended form,
or it is an absolute path. korrid refuses a bare relative path such as
`memcard`, an unknown token, `..` and `{content}`. Quote a value that starts
with a token, because YAML reads `{` as the start of a map.

| Token | Folder |
| --- | --- |
| `{saves}` | the game's save folder, `<account>/saves/<game>` |
| `{cache}` | the game's cache folder, `<account>/caches/<game>` |
| `{account}` | the account folder |
| `{program-dir}` | the folder that holds `program` |

| Key | Must resolve | List | Korri does |
| --- | --- | --- | --- |
| `save` | inside the game's save folder | yes | save location, kind save |
| `states` | inside the game's save folder | yes | save location, kind savestate |
| `screenshots` | inside the game's save folder | yes | save location, kind screenshot |
| `config` | inside the game's save folder | yes | save location, kind save |
| `cache` | inside the account, not inside any game's saves | no | `XDG_CACHE_HOME`; default `{cache}` |
| `logs` | not inside a save location or another game's saves | yes | writable, never synced |
| `cwd` | anywhere | no | the working folder; default `{program-dir}` |

korrid checks every resolved path at launch, symlinks included, and
refuses with the key, the written value and the reason. A single path keeps
the bare key as its save location key; every entry of a list takes
`<key>:<path>`, the path relative to the save folder. Going from one path
to a list changes the key.

`korri library paths <game>` shows each key, its written form and the folder
it names on the device.

The plan:

| Field | Value |
| --- | --- |
| command | the release's program |
| args | none: korrid passes exactly the entry's `args` |
| cwd | `paths.cwd`; otherwise `{program-dir}` |
| `XDG_DATA_HOME`, `XDG_CONFIG_HOME` | `{saves}` when the release names a save location; otherwise `{saves}/save` |
| `XDG_CACHE_HOME` | `paths.cache`; otherwise `{cache}` |
| `SDL_VIDEODRIVER`, `SDL_VIDEO_DRIVER` | `x11` |
| directories | every save location, the cache folder and every `logs` folder |
| saveLocations | the release's save locations; otherwise one location, `save`, at `{saves}/save` |

A release program gets exactly the `args` and `env` its entry writes
(Korri ADR 0100, owner decision 2026-12-11): korrid adds no game file
argument, so an entry that wants one writes `{content}` in its `args`.
`env` sets or removes variables.

Install on a device:

```sh
nix run .#korri-plugin-dev -- plugins/native --install @korri
```

(from a Korri checkout, with this repository's `plugins/native` path).
