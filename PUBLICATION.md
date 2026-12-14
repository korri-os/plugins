# Publication

This repository publishes one **plugin source** (Core ADR 0107, amendment
"plugin sources", owner 2026-12-11): a flat folder of static files that any
web server, file share, USB stick or release page can serve. Nothing in it
names a host.

| File | What it is |
|---|---|
| `catalog.json` | The index: `cache_url`, `publicKey` and one record per plugin (`plugin_id`, `title`, `description`, `release_version`, `archive_url`, `archive_sha256`, `programs`) |
| `<name>-<hash>.tar` | One per plugin: the plugin folder's source files, as a device unpacks them |
| `nix-cache-info`, `*.narinfo`, `*.nar.zst` | The programs' signed Nix binary cache (`cache_url` is `.`) |

A device reads `catalog.json`, fetches the record's archive and checks its
SHA-256, then fetches each program's build for its system with Nix, from
this cache and from its own configured caches; Nix checks every signature
(`publicKey`). `korri-plugin repository install SOURCE ID`, `repository
update ID`, `repository switch ID SOURCE` and `restore ID` are the device's
commands. A source URL may be `https://`, `http://` or `file://`.

## Publish

`korri-publish repository` (Core) writes the whole source. The libretro cores
are generated folders (option B2): `nix run .#korri-plugins-publish` copies
this checkout, materializes each core's `korri-<core>-folder` beside the
others under `plugins/<core>`, and runs the Core command with the folders
this source publishes:

```sh
nix run .#korri-plugins-publish -- OUTPUT_DIR \
  --secret-key KEY_FILE \
  --upstream-cache https://cache.nixos.org \
  --override-input steam-engine-map path:<private map folder>
```

- `--release` is `build-<first 12 digits of the commit>`; the namespace is
  `@korri`.
- Both systems are published. A program with no build for a system has no
  record for that system; a device of that system cannot install it.
- `--upstream-cache` leaves out every path that cache already serves. A
  device substitutes those from its own configured caches; Korri devices
  configure `https://cache.nixos.org`.
- Steam's engine host is built from the private engine map (Core ADR 0083),
  which is in no repository: pass it with `--override-input`. Without it the
  published engine host reports `engine_map_missing`.
- Every plugin folder is published (Core ADR 0042: each is licensed for
  redistribution, and each acquisition provider and gallery lists only
  what its upstream site publishes), except `bitsybox` (restricted
  license) and `player` (a development folder). `@korri:itchio` acquires
  `.bitsy` files, which only `bitsybox` runs, so it finds games that a
  device from this source cannot start.
- A folder ships only `plugin.ts` and what it imports (`korri-publish
  sources FOLDER` lists them): tests, fixtures and benchmark data stay in
  the repository.
- A GitHub release holds at most 1,000 assets; the workflow fails before
  any upload when the source has more files.

The output is flat on purpose, so a release page serves it as it is.
`.github/workflows/plugin-source.yml` publishes a dispatched commit as a
GitHub release `source-build-<12 digits>` (drafted, filled, then published:
the repository's releases are immutable); the first one,
`source-build-3ab3e3beec09`, was published from aka on 2026-12-11 (116
plugins, 802 files, 308 MB, key `korri-plugins-source-1`); `https://github.com/korri-os/plugins/releases/latest/download/catalog.json`
is the official source URL. Any other host works the same way: copy the folder.

## Checks

`plugin-checks.yml` runs every `checks.<system>` output on both systems.
`nix/folder-check.nix` admits each plugin folder with korrid's own evaluator
(`korrid-dev-declaration`) and checks each program path; launch checks run
`plugin.ts` through `korrid plugin-run`. Core's check `korri-plugin-sources`
publishes to a local folder and installs from it over `file://` and over a
plain HTTP server.

The catalog batches (`plugin-repository.yml`, `plugin-publish.yml`, the Pages
cache index, `korri-cache`, the churn and publication-scope checks) are gone.
Their history, including the evidence of every batch, is in Git before this
change. Catalog packages already on a device keep loading until Core drops
packages (after the per-game plugins move).
