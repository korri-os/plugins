# Signed plugin repository and Nix cache publication

Each batch publishes two independent forms from the same tested source:

- `korri-publish repository` uses slim archives for signed native plugins:
  it keeps input-addressed paths, omits shared paths verified at
  `https://cache.nixos.org`, and signs retained paths with the existing
  `korri-plugins-1` key. Source-only plugins remain self-contained and
  content-addressed. Core selects these defaults; the workflow must not force
  `--self-contained`. Exact requirements stay exact; publication adds no
  floating requirements.
- The existing signed Nix cache keeps the original input-addressed outputs,
  metadata, path lists and offline proofs unchanged for current devices and
  rollback. No cache record or old release is removed.

Core at `f3aafc91f2e5d5ef485c4329e83df84764574883` supplies slim publication,
the catalog schema, content-address conversion and in-archive signatures
(ADRs 0042–0049). Nix owns
signatures and verifies downloaded contents. Catalogs contain per-record
`publicKey`, `archive_url` and `archive_sha256`, plus explicit `latest` marks.
Publication grants neither device-owner approval nor automatic installation.

## Hosting setup

Use GitHub Pages for metadata and GitHub Releases for payloads:

| Location | Contents | Change policy |
|---|---|---|
| `build-*` release | `catalog.json`, signed plugin closure archives, compressed raw-cache NAR files, architecture path lists, offline metadata and full source revision. | Upload while draft, then publish. Never replace existing assets. |
| `cache-index` branch, served by Pages | Moving `catalog.json`, `nix-cache-info` and signed `.narinfo` files. | Replace only the catalog. Cache metadata stays append-only: keep the first NAR URL and reject conflicting signed fields. |

The cache URL is `https://korri-os.github.io/plugins/`. NAR URLs still name
absolute GitHub release assets. The signing key and package paths do not change.
The old `cache` release is frozen and retained for old devices and rollback.
New metadata is not copied back to that release.

Install `.github/workflows/cache-pages.yml` on the default branch. Configure
Pages with GitHub Actions as its build source. The workflow checks out the
latest `cache-index` branch and uploads cache metadata plus the moving catalog. Its concurrency
queue never cancels an active deployment. The publisher explicitly dispatches
this workflow after an index push, because a `GITHUB_TOKEN` push does not
trigger another workflow. CI publication therefore needs `actions: write` as
well as `contents: write`; only the Pages job has `pages: write` and `id-token: write`.
Publication waits until Pages serves the exact committed metadata bytes.

The one-off move and device rollback are described in [PAGES-MIGRATION.md](PAGES-MIGRATION.md).

## Catalogs and archives

Each architecture job runs:

```sh
korri-publish repository --secret-key "$KEY_FILE" --release "$BATCH_TAG" \
  --base-url "https://github.com/korri-os/plugins/releases/download/$BATCH_TAG/" \
  --platform "$SYSTEM" "$OUTPUT_DIR" "${STORE_PATHS[@]}"
```

The release label is the batch tag. Archives are assets of that immutable
`build-*` release; each `archive_url` names its actual release asset. Eligible
source-only outputs receive `platform: "any"` from Core. Native outputs retain
`x86_64-linux` or `aarch64-linux`. The final job merges both architecture catalogs,
deduplicates byte-identical `any` records and archives, and refuses conflicting
records, latest marks, archive names, hashes, or native/`any` ambiguity.

The merged catalog has two locations:

- Immutable: `https://github.com/korri-os/plugins/releases/download/<batch-tag>/catalog.json`.
  Product images pin this URL **and its SHA-256**, not the moving catalog.
- Moving official catalog: `https://korri-os.github.io/plugins/catalog.json`.
  It is the same catalog bytes as the most recently published batch, not a
  historical union of all batches. `latest` applies to the plugins in that batch.

Dry runs require the existing `NIX_CACHE_SIGNING_KEY` secret too. They prepare
both signed forms, merge and verify the architecture artifacts, print the catalog
SHA-256, and retain `merged-catalog` as a workflow artifact. They perform no release
or Pages writes. Publication (`plugin-publish.yml`) builds nothing and runs no
gate again. It ships the passed dry run's own signed artifacts (#392). It
uploads all archives and the catalog while the release is still a draft. It then
publishes the release, updates Pages, and waits for the exact catalog and cache
metadata bytes to be served. Retries never replace release assets.

Use only plugin outputs in catalog batches, not standalone native tools or host
binaries. License restrictions still apply; `@korri:bitsybox` remains excluded
pending its separate eligibility and redistribution decision.

Before building or uploading in any checkout, check the recorded tested SHA:

```sh
test "$(git rev-parse HEAD)" = "$EXPECTED_SOURCE_SHA"
```

Tag the tested source, dispatch `plugin-repository.yml` (the dry run) from
`main` with `expected_source_sha`, `tag`, the selected `packages`, and
`selection_sha256`, the SHA-256 of the exact UTF-8 `packages` input without an
added newline. Wait for success. Then dispatch `plugin-publish.yml` from `main` with the dry run's
run ID as `dry_run_id` and the same three inputs, `packages` exactly as
dispatched. A source change needs a new tag and a new dry run. Both workflows
accept only `simonwjackson` as both actor and triggering actor. Publication
retains the `plugin-release` environment's approval gate.

Publication reuses the tested bytes only after `.github/workflows/dry-run.py`
proves what they are, from GitHub's own run records:

- The run is `plugin-repository.yml`, dispatched on `main` by `simonwjackson`
  (actor and triggering actor), completed with success in its latest attempt.
- Every job of that attempt (both builds, `lifecycle`, `assemble`) succeeded.
  A skipped job would also leave the run successful, so this is checked per job.
- The run title equals the dry run's `run-name`, which GitHub renders from the
  dispatch inputs. It names the tag, the full source SHA and the SHA-256 of
  the exact packages input. Both architecture jobs verify this digest before
  building. The publisher recomputes it from its packages input. GitHub
  truncates long titles at 512 characters, so listing every package in the
  title cannot bind a full image batch. A changed package or whitespace must
  still fail the exact title check.
- Each artifact (`cache-x86_64-linux`, `cache-aarch64-linux`, `merged-catalog`)
  exists, has not expired, and its downloaded bytes match the SHA-256 digest
  GitHub recorded at upload. A mismatch stops publication;
  `actions/download-artifact` only warns, so the script downloads them itself.

Publication then checks that both `revision.txt` files name the source SHA,
merges the two architectures again, and requires the merged catalog to equal
the dry run's `merged-catalog` byte for byte. `korri-cache publish` keeps its
own revision and tag checks.

Cost: dry-run artifacts expire after seven days. An older dry run cannot be
published; dispatch a new one. A dry run from before this cut has neither the
title nor the `assemble` job, so it is refused. The published bytes are the
bytes the dry run built, signed and checked. Before this cut, publication
rebuilt them and ran every gate again, about 85 more minutes per batch.

Cost: slim native installation needs `https://cache.nixos.org` for shared
paths not already present on the device. Self-contained source-only archives
need no shared paths. Both architecture artifacts and the assembled release
still need space for every retained native path.
Each asset must remain below 2 GiB and each release below 1,000 assets; preparation
fails before upload when a limit is exceeded. Archive availability still depends
on GitHub, and a moving catalog is not an immutable image pin.

## Signing key

The build jobs also read the `STEAM_ENGINE_MAP_TGZ_B64` Actions secret: the
private Steam engine map that `@korri:steam`'s engine host is compiled from.
Without it the Steam host builds with the empty public map. See
`plugins/steam/README.md`, "The private engine map in publication".

Reuse the existing `korri-plugins-1` key in the `NIX_CACHE_SIGNING_KEY` Actions
secret for both forms. Create no new key for this cut. Keep it out
of Git, the Nix store and workflow artifacts. Configure the public key as an
additional trusted key on each device through its approved host configuration.
Keep `require-sigs = true`. Never use a signature bypass to make an install work.

Core's builder writes `publisher.namespace` into the generated manifest before
this exporter signs the Nix closure. The namespace is fixed by trusted build
composition, not by `plugin.ts` or by reading a signature name. This repository
builds each game package through that builder. Never rewrite a manifest after
build.

The device must bind `@korri` to the full public key and the exact cache URL in
`services.korri.pluginHost.publishers` (or core's root-owned publisher file on
non-NixOS). The new host checks the actual NAR signature with that bound key.
A matching signature label or another globally trusted signer is insufficient.
Administrator approval to start the plugin remains a separate step.

## Core updates and plugin publication

The locked Core input supplies the supported builder and generated contract.
Publisher-owned Nixpkgs and flake-utils supply plugin dependencies and tools.
A new Core commit does not require new plugin publication. Keep this pin for
unrelated Core changes. Current Core tests the unchanged published packages
with `nix run .#korri-published-plugins-check` in the Core repository. That gate
checks both architecture selections and offline closure proofs. Its x86 VM
checks image receipts, approval refusal, SSH lifecycle and the game registry.
The packaged mGBA callback test checks route and `launch.prepare` behavior,
not emulator gameplay. A host-only operation-name break must fail that test.

Advance the Core pin only for a consumed builder or contract change that needs
adoption. Update publisher dependencies and native recipes independently.
Evaluate the candidate package outputs on a build machine. Compare their exact paths with prior
published outputs, using the existing architecture path lists and verified
host declarations. The lists do not map IDs to paths. Select only affected
outputs in the workflow's existing `packages` input. An unchanged output
needs no publication. Batch 1's source-mutation assertions remain intact.

Current Core images retain their exact raw-cache output pins and offline proof
assets until the explicit image cut-over. New images pin the immutable catalog
URL and SHA-256, carry its signed archives, and seed repository receipts. They
must not import publisher recipes or use the moving Pages catalog as an image pin.
A plugin update requires an explicit image pin edit and acceptance before
image delivery. Publication and deployment need separate approval; a
successful Core test grants neither. Independent closures can retain old dependency versions and use
more disk. A Core dependency update does not update those plugin dependencies;
security updates to them still require deliberate plugin publication.

## Publication validation scope (#267)

Publication validates its selected outputs, not every native frontend in this
repository. `nix/publication-checks.nix` lists the existing package consumers
that gate each output. The libretro entries come from the actual catalogue;
composed Steam and starter-pack entries retain their dependency gates. The
selector rejects unknown outputs. Its regression test checks coverage and valid
check names against both real architecture output sets. Add reviewed gates when
adding a package; do not silently fall back to no tests.

Libretro package selection also reads each core's existing Nix platform
metadata, through the derived `publicationPlatforms` output. It does not force
an unsupported plugin manifest merely to inspect availability. A requested core
is built only on architectures where `lib.meta.availableOn` accepts its actual
core package. The selector also skips an output on an architecture whose flake
`packages` do not export it: `korri-plugin-viewer` and `korri-viewer` exist
for x86_64 only, the `sunshine-korri-v4l2m2m` tools for aarch64 only. Each
system's `publicationChecks` has exactly that system's package outputs, so a
name that is in neither system's set is still refused as unknown. The selector
refuses a package unavailable on both publication architectures, and logs each
architecture-specific omission with its reason. Other outputs are not skipped.
Each architecture job still requires at least one supported selected output, and
publication still requires both architecture artifacts. A batch with an
x86_64-only output therefore also selects an output that aarch64 exports; the
first `@korri:viewer` batch adds the unchanged `korri-plugin-moonlight`.
No platform restriction, plugin ID, recipe, signature check or runtime gate is
changed by filtering.

In particular, BlastEm, LRPS2 (`pcsx2`) and ParaLLEl N64 retain their existing
IDs and x86_64 outputs without inventing ARM builds. Nixpkgs restricts the first
two to x86; this catalogue already documents ParaLLEl N64's ARM link failure.
Supported ARM outputs still run all their existing publication gates.

The publisher tests, signed-cache configuration, scoped source authentication,
churn regression and cold-host lifecycle acceptance still gate every batch.
Matching native/admission/package checks also gate the batch. In particular,
publishing Pyxel still runs its native window check; publishing the four fantasy
runners still runs their native frontend check. Publishing SNES cores and
RetroArch does not run Pyxel or Cemu. Neither signing nor source pinning changes.

The cold-host lifecycle gate is two Nix checks, `korri-runtime-plugin-host` and
`sunshine-korri-input-presence`. Their run takes about 80 minutes on hosted
runners. The dry run evaluates both derivation paths. When a passed record exists
for exactly those paths and the installed Nix version, it skips the VM run
(#392). Otherwise it runs the gate and, on success, saves the record as an
Actions cache entry. A derivation path names every input of its check, so
the record covers only bytes that already passed. On 2026-11-09 a local
evaluation gave identical paths for both checks at plugins `2d4e681`, `97c2803` (Steam), `bdf6509` (Sunshine
input-seat group) and `7f230e2` (workflows); a release of any of them would
have skipped the run. A change to Core, the plugin host, Sunshine's input-seat
check or the tests gives new paths and runs the gate.

Only the dispatched dry run on `main` saves a record. GitHub scopes caches by
branch, so a pull-request run cannot write one that `main` reads. Cost: a
check that fails only sometimes, for example on a slow hosted runner, stays
recorded as passed until its inputs change. An evicted record (seven days
unused) only means the gate runs again.

`plugin-checks.yml` runs **all** `ci.checks` on both architectures for pushes to
main, pull requests and manual checks. It has no publication environment or
signing key and is not a dependency of publication. Both workflows run one check
build at a time with `--max-jobs 1`, so unrelated compilations cannot compete
with window startup or emulated VM boot in that job. Dependency tests inside a
single derivation can still run in parallel. Architecture failures no longer
cancel the other architecture; both must still pass before publication.

Cost: full regression CI consumes a separate pair of runners, and unrelated
regressions no longer block release of a different package. The package-to-gate
mapping needs review when dependencies change. Serial checks can take longer
when the runner has spare capacity. This is not a claim that every graphical
check is now reliable on hosted hardware.

### Evidence from 2026-10-27

The failed job logs, rather than only the run summaries, show:

| Run / attempt | Failed job | Actual failure |
| --- | --- | --- |
| 40506803721 / 1 | 122198073004, x86 | Pyxel visible-window search expired after **15 s** |
| 40519385709 / 1 | 122288734345, x86 | The same search expired after 60 s at `554884f` |
| 40549543073 / 1 | 122349417989, ARM | SDL 3.4.18 **`testrwlock`** exceeded its 20 s CTest deadline; Cemu and its package check then failed as dependencies |
| 40549543073 / 2 | 122393841811, x86 | The same Pyxel search expired after 60 s |

`test.util` is the failed build target, not the SDL test name. The SDL source
creates six reader threads and one writer. Readers hold the lock for one
second, then pause for 10 ms; the source explicitly warns about starvation.
The writer can remain inside its blocking lock call and miss the test's own
10-second shutdown condition. On this build machine, the exact-version nixpkgs
installed test timed out at 20 s once without competing workers and once with
six CPU workers; two other loaded runs passed in 12.11 s and 12.19 s. All four
runs were restricted to two CPUs. This proves scheduling sensitivity, not a
Cemu frontend fault or a simple need for more CPU. SDL's tests remain enabled.

Pyxel's exact hosted failure is **not proved**. Its probe already forces
llvmpipe software GL, opens a real GLX connection before launch, starts Openbox,
and waits for its root property. Software GL is therefore not unique to CI,
and an initial Xvfb startup race is not supported by these failures. A local
no-window-manager experiment still found Pyxel with `--onlyvisible`: SDL maps
its own window. Three unchanged probe runs restricted to two CPUs with six
competing workers passed. The revised complete native check, including the
Start-event probe, also passed with that load (50.71 s for the entire check,
not window startup alone). These experiments do not reproduce hosted Pyxel
failure, so no longer timeout or GPU claim is justified.

The window wait now fails immediately if the frontend exits, reports whether
any matching (possibly hidden) X windows exist on expiry, and includes native
output in Nix's final error tail. The display setup explicitly refuses a missing
or dead window manager instead of continuing after its readiness loop. A live
process that never maps a window still fails at the unchanged 60-second bound;
real-process regression tests cover both early exit and no window.

These workflow, test and diagnostic changes do not require publishing game
plugins. Compare package output paths before landing. A future batch still
needs a new pinned-source dry run at its own tested SHA; an old dry run does not
approve publication from this branch. No hosted run was dispatched or retried
as part of this investigation.

## Starter pack

`korri-plugin-starter-pack` builds `@korri:starter-pack` with the title
`Starter pack`. Its exact `@korri:fake08` and `@korri:solarus` dependencies come
from this repository. `starter-pack-cartridges` exposes the player-free payload
separately. The payload retains 24 games and 25 unchanged PICO-8 cartridges
licensed under noncommercial CC BY-NC-SA 4.0, and adds the two owner-selected
Solarus quests. Keep the credits, individual licenses, corresponding source
links and notices with it. The mixed pack remains noncommercial because of
the retained PICO-8 content; that does not relicense the Solarus quests.
Installed and enabled, the pack's games appear in the library through `packageFile` declarations.
Into Ruins remains a known failure.

The publication validation list includes cartridge integrity, rejection controls
and host seeding for all three exact plugin roots. The Solarus gate also checks
native save isolation and the installed controller database; bounded startup
checks do not establish full game, display, audio or physical-input acceptance. Seeding is an admission check,
not signature, device lifecycle or gameplay acceptance.
The locked Core supports exact `requires` and `seed-graph`. The check supplies
the existing publisher-binding format and selects all three exact plugin roots.
The original leaf `seed` still refuses the pack.

For a signed batch, select `korri-plugin-starter-pack korri-plugin-fake08` in the
workflow's `packages` input for the prior PICO-8-only version. For this update,
select the affected `korri-plugin-starter-pack` and `korri-plugin-solarus`
outputs. FAKE-08 remains an exact dependency in their exported closure and its
unchanged published output needs no replacement. Product images must pin the resulting output paths
and offline archive hashes after checking the actual release evidence.
The earlier owner approval covered the published PICO-8-only move and its
product-image defaults. The Solarus source move and two quest selections are
approved, but this does not replace separate approval for a new signed binary
publication, product-image pin update or existing-device installation.
No firmware write is authorized.

The Starter pack also requires `@korri:zquest-classic`, moved on 2026-10-17
from the personal repository, and adds Lantern Hollow, an original CC0 ZQuest
Classic quest made for the pack (`plugins/starter-pack/lantern-hollow/`). For
that update, select `korri-plugin-zquest-classic korri-plugin-starter-pack`.
Upload both architectures' `zquest-classic-source` archives as release assets
of this repository first: the player is GPLv3 with a cleaned resource set, and
its corresponding source must sit next to the binaries. The ZQuest checks are
`korri-zquest-classic-plugin` and `korri-starter-pack-lantern-hollow`.

## Workflow

Only `simonwjackson` can dispatch or rerun `main`. Review the `plugin-release`
environment before the first run. Jobs use standard x86_64 and ARM runners.
The installer is pinned to Nix 2.34.1, matching verified local native checks.
A run using the unpinned Nix 2.35.1 installer failed the administrative retirement
fixture on both architectures. The version is an observed difference, not a
proven cause. Retest the native and lifecycle gates before changing this pin.
The pin does not relax state ownership, permissions, metadata or signature checks.

Inputs to `.github/workflows/plugin-repository.yml`:

- `packages` selects one or more flake package output names, separated by spaces.
  The tool rejects expressions, flags and paths. It does not hardcode a plugin ID.
  Defaults: `korri-tailscale korri-plugin-retroarch korri-plugin-mgba korri-plugin-ssh korri-plugin-sunshine`.
  RetroArch, game packages, SSH and Sunshine are built from this repository.
  Sunshine retains its approved source, base derivation, ordered patch and ABI
  refusals. Native producer and host lifecycle gates must pass before publication.
- `tag` identifies the build batch. Before publication, this tag must already
  resolve to the workflow's exact source commit. The publisher never creates or
  moves a tag.
- `expected_source_sha` is the full tested commit; every job checks out exactly it.

Inputs to `.github/workflows/plugin-publish.yml`: `dry_run_id`, plus the dry
run's `expected_source_sha`, `tag` and `packages`. It is the only workflow that
publishes a signed plugin-catalog batch: its release, assets and `cache-index`
metadata. `CACHE_URL` identifies that branch's Pages site.
`publish-core-main-cache.yml` keeps its own raw-cache publication path.

Build jobs read the signed publisher cache before their test and build commands.
Lifecycle verification also reads Core's signed cache through `--include-core`.
`nix/ci-cache-settings.nix` reads URLs from the locked Core product requirements,
Core keys from `korri.cache`, and publisher trust from the existing `@korri`
binding. The helper preserves stock and inherited settings, verifies the
effective configuration, and requires signatures. Publishing builds refuse an
inherited Core cache, including a URI with priority parameters.

### GitHub source authentication

Both architecture builds and lifecycle use only `contents: read`. Their existing
job token also reaches GitHub fixed-output fetches through the daemon sandbox.
The build matrix uses `fail-fast: true`; it no longer has an Actions-write token
or cancels the whole run. Lifecycle can therefore continue after a build failure.
The publication job retains its separate write token and receives no source
credential mount.

Pure `ci.packages`, `ci.checks` and `ci.apps` outputs use Nixpkgs'
`gitConfigFile` option with a constant path string. Normal outputs do not change.
The job creates that native Git config and a native netrc outside the checkout
and Nix store, under `/run/korri-github-source-auth`. Only root, the job runner
and the Nix build group can read their contents. Header values are masked. `NIX_CONFIG` contains
only paths, never credentials. An `always()` step removes the files and settings.

Setup mounts a dedicated 1 MiB tmpfs at that path before it writes the files.
Nix executes the pre-build hook from there. Runner image
`ubuntu24/20261111.127` mounts `/run` with `noexec`; there the hook could
not start, and Nix reported only `failed with exit code 1` (dry run
43888141736, x86 build and lifecycle). The tmpfs keeps the credentials in
memory and lets the hook run whatever the host's `/run` options are. Setup
refuses a `noexec` result. Cleanup overwrites every file there with zeros and
deletes it while the tmpfs is still mounted, then unmounts it. If a process
still has its current directory or a file there, cleanup detaches the empty
tmpfs with `umount --lazy`; that process can then read neither the token nor
the hook.

A pre-build hook mounts these files only for fixed-output derivations whose
source URLs name `github.com`, `api.github.com` or `codeload.github.com` over
HTTPS. Those source builders can read the token; ordinary derivations cannot.
The fixed `/homeless-shelter/.netrc` mount survives fetchgit's temporary HOME.
Curl fetchers also get a native curlrc that enables host-scoped netrc use.
Runner system Git config is insufficient: this fetchgit explicitly sets
`GIT_CONFIG_NOSYSTEM=1`. Netrc alone is also insufficient for HTTP 403: Git waits
for a 401 challenge. The mounted Git config supplies a host-scoped Basic header
before the first request. Tokens never enter source URLs or derivation values.

Sunshine's exact approved upstream derivation remains canonical; authentication
must not bypass its base-recipe or provenance checks. Core also composes its own
host dependencies. A GitHub fetchgit without the CI config path is refused before
network access, so these unchanged sources must be substituted. Check their
exact source and package paths against the configured signed caches before a run.
A cache outage can now stop such a build instead of causing an anonymous fetch.

`korri-cache build --ci-source-auth` evaluates each selected CI and canonical
output path, refuses differences before building, and checks Nix's actual build
outputs again before writing the path list. Source revisions and hashes stay
unchanged. The workflow refuses credential markers in prepared artifacts and
does not retry build or preparation failures. Keep signatures and mutable-cache
protection enabled.

Local daemon regression (synthetic credentials only):

```sh
nix shell --inputs-from . nixpkgs#python3 nixpkgs#git nixpkgs#acl -c python3 .github/workflows/test-source-auth.py --integration
python3 nix/github-cache-test.py CliInputs.test_build_refuses_expression_inputs
```

The first test uses a real Git HTTP backend that rejects anonymous requests with
403, plus a curl download. It checks the actual fetchgit derivation, build log and
NAR for credential leakage, ordinary-build isolation, and refusal of an
unconfigured fetchgit. This is local transport proof, not GitHub availability
proof. Publication still requires one successful pinned-source dry run.

Core cache imports can retain Core signatures when Nix exports the same path
with a publisher signature. This makes an unchanged path fail the publisher's
strict append-only metadata comparison. A real isolated-store fixture reproduced
that conflict on Nix 2.31 and 2.34. On 2026-09-29, the owner chose publisher-only
build reuse and both caches for lifecycle verification. Export, signature checks,
and the upstream filter remain unchanged. Build jobs lose Core-only reuse.
Missing outputs still require builds on CI. Cache outages can stop downloads.

Each build job runs `korri-plugin-churn-check` for its architecture. The check
evaluates the real Thor selection from Core (the Mini V2 until Core retired it,
#642), rather than maintaining another
package list. It proves an unrelated documentation change preserves the selected
package paths and the libretro typecheck, plugin-host, and settings check paths.
Contract, helper, settings-producer, and RetroArch source changes must invalidate
only their expected outputs. Runtime roots are identified by their actual
`retroarch-settings` package declarations. Exact `requires` edges also invalidate
data-only wrappers such as starter-pack, without inventing runtime settings in them.
A real builder derivation change must invalidate
all selected plugins and the shared builder gate. A host-free case refuses all
Core host recipes and checks the actual build dependency graph for host inputs.
Copies retain executable bits and symlinks. A caller-owned OpenSSH compiler-flag
fixture also checks declared native dependencies. On 2026-10-20 it changed 25
wrapper drv files but only SSH's wrapper output on each architecture. Steam is
one of them: its FHS rootfs reaches Netpbm's fixed-output SVN fetch through
zenity and sdl2-compat. Fixed-output fetches can
change a drv file without changing the downstream output path. The report records
these separately, so drv churn alone does not imply compilation or publication.
This is an evaluation check, not a build or device acceptance test.

The libretro typecheck copies only the consumed contract file into the store.
It uses Core's supported `pluginContract` reference to the existing generated
`korrid.ts`. Changes elsewhere in Core no longer invalidate it. Changes to the contract bytes
still invalidate the check. Generated contract source remains read-only.

Builds run before the signing key is exposed. Signed exports use `nix copy` with
zero build jobs and no remote builders. The secret is removed before artifacts
upload. Both dry runs and publication require the existing signing secret.

The workflow prepares against `https://cache.nixos.org` by default. It uploads
only paths not already verified there, normally custom plugin wrappers and their
Nix metadata. It retains any dependencies genuinely absent upstream. This saves
hosted assets, not CI disk: the local signed export still contains the full closure.

Each architecture artifact contains prepared cache files, the exact output
paths emitted by `nix build --print-out-paths` in `paths-SYSTEM.txt`, and the
workflow's full `GITHUB_SHA` in `revision.txt`. These are generated build outputs,
not manually maintained metadata. Combine preserves both architecture lists and
refuses conflicting revisions or same-named files. `publish` requires these
files and checks their revision against both its argument and the batch tag.
Actions artifacts expire after seven days; the same text files are uploaded
with the NARs **before the batch is published**, so published lookup evidence
does not expire with Actions. They never enter the Pages index.

The workflow combines both architectures, then uploads NARs, path listings, and
one `offline-metadata-SYSTEM.tar.gz` asset per architecture to the batch draft.
Each archive contains the signed, Nix-produced `nix-cache-info` and `.narinfo`
files for the full selected closure, including paths omitted from the public
cache because a trusted upstream already serves them. It contains no NAR or
private key. An image builder pins the immutable asset by hash; the device
registers these proofs only after its shipped paths are in the local Nix store.
Nix must still verify each package's bound publisher key and closure contents.
The archive alone grants no trust. This adds archive bytes and a first-boot
verification step; it does not make network-dependent plugin features work
without internet.

The publisher checks GitHub's reported SHA256 and size for each uploaded asset.
It publishes that exact release ID before adding any metadata that refers to it.
Existing release settings determine whether publication makes it immutable.

## Commands on a build machine

Build the package outputs you want. Pass their exact store paths to the export
command. Do not pass flake references to export.

```sh
nix run .#korri-cache -- build --system aarch64-linux --paths-file paths.txt korri-plugin-tailscale
nix run .#korri-cache -- export file-cache --key-file cache.secret /nix/store/EXACT_OUTPUT
nix run .#korri-cache -- prepare file-cache prepared --nar-base-url https://github.com/OWNER/REPO/releases/download/BATCH_TAG/ --upstream-cache https://cache.nixos.org
```

`EXACT_OUTPUT`, repository, tag and key path above are operator inputs, not real
published values. `export` can take several store paths. Nix exports and signs
their full dependency closure. Repeat `prepare --upstream-cache HTTPS_URL` to
check more than one upstream. Each matching path must have the same store path,
NAR hash, NAR size and references as the local signed export. Nix verifies the
fetched metadata's signatures against the build machine's configured
`trusted-public-keys`. No trust is granted by naming an upstream URL. Configure
extra upstream keys through Nix's normal configuration, not through this tool.

Preparation first fetches each upstream's `nix-cache-info` over HTTPS and has Nix
parse it. Missing, invalid or unavailable cache info stops preparation. Only a
narinfo HTTPS 404 from a cache that passed this check means a path is absent.
Authentication, TLS, network, server, malformed metadata, conflicting identity
and signature failures stop preparation without leaving a prepared output.
Every configured upstream is checked, even if another supplies the path.
Preparation checks metadata, not upstream payload availability; Nix checks
payload contents during installation.

For verified upstream paths, `prepare` omits both the narinfo and its compressed
NAR from the public mutable cache. The offline metadata archive keeps the
original signed narinfo for every path. For retained public cache paths,
`prepare` changes only each narinfo's `URL:` line; that field is outside Nix's
signed fingerprint. All signatures remain unchanged. Without
`--upstream-cache`, the explicit command keeps the complete public closure.

For manual batches, retain each architecture's `build --paths-file` output as
`prepared/paths-SYSTEM.txt` and write the exact checked source commit plus a
newline to `prepared/revision.txt`. Do not create these from guessed paths.
For example, copy `paths.txt` from the build above to
`prepared/paths-aarch64-linux.txt`. These files describe the build, not the
signing identity. After approval, `publish` performs the GitHub writes:

```sh
nix run .#korri-cache -- publish prepared --repo OWNER/REPO --tag BATCH_TAG --index-branch cache-index --cache-url https://OWNER.github.io/REPO/ --revision EXACT_COMMIT
```

The lower-level `upload --part nars` and `upload --part metadata` commands allow
separate operator stages. Metadata upload refuses draft NAR releases.

## Device installation

**This ownership move grants no publication or device acceptance.** SSH and
Sunshine are now publisher recipes, not Core package outputs. Batch 3 validation
uses the candidate Core interface through a temporary input override. Before
production use, the lock must pin the reviewed, reachable Core revision that
exports that interface. Never commit a developer path. Each device still
needs one compatible host update and explicit publisher trust configuration.
The old host cannot inspect the named-export source and manifest contract.
After that update, approved SSH enable/disable commands need no system
generation switch.

Partial caches also require core's multi-cache importer. Devices combine the
plugin cache with configured trusted upstream caches. This repository does not
change device configuration.

Devices must configure the same upstream caches and their trusted public keys,
with signatures required and builds disabled. Use the exact store path from the
immutable batch's architecture-specific path list and the Pages metadata URL:

```sh
sudo korri-plugin inspect CACHE_URL EXACT_STORE_PATH
sudo korri-plugin install CACHE_URL EXACT_STORE_PATH APPROVAL_FROM_INSPECTION
```

Read the approval report before installing. Enable the plugin separately. This
uses the raw-cache CLI with the updated core importer, not `repository install`. The cache protocol
cannot list plugins. Browsing and source-pinned catalog operations are unchanged;
they still need their existing catalog contract. No new discovery file is
introduced here.

## Exact commit lookup evidence

For the brief's `build-<rev12>` convention, the full commit identifies the batch
tag by its first 12 characters. Publication requires that tag to resolve to the
full checked commit. Existing custom batch tags remain supported; supply their
exact names rather than assuming they follow this convention. No `latest`,
stable pointer, or tag-moving operation is introduced.

| Batch asset | Producer | Contents |
|---|---|---|
| `revision.txt` | Workflow checkout (`GITHUB_SHA`) | One full 40-character commit and a newline |
| `paths-x86_64-linux.txt` | `korri-cache build` / Nix stdout | One selected output store path per line |
| `paths-aarch64-linux.txt` | `korri-cache build` / Nix stdout | One selected output store path per line |

These lists do not map plugin IDs to paths, and they are not signed catalogs.
They are durable lookup evidence from the existing publication path. The new
host must still verify and inspect a selected store output to determine its
identity, permissions and bound publisher. Downloading a list grants no trust.
The locked core implements `install CACHE ID --release COMMIT` as an
inspection-only lookup for `build-<rev12>` batches. It verifies `revision.txt`,
reads the host architecture's path list, and imports and inspects every
candidate with the bound publisher key. It rejects ambiguous plugin IDs.
Despite the command name, it does not install or enable anything: review its
report, then use the exact-path approval command above. Custom batch tags still
use the exact-path route. No new catalog schema is introduced.

The consumer refuses duplicate paths and lists larger than 64 KiB. The
publisher's list validation does not impose those two limits, and arbitrary
package selections can include non-plugin outputs that inspection refuses.
Keep commit-lookup batches to distinct plugin outputs; the workflow's default
five-plugin selection satisfies that contract. Raw-cache exact-path installation
remains available independently.

## Retries and failures

Release lookup uses GraphQL's release connection, selecting only database ID,
tag and draft status. It lists drafts without REST's embedded assets, scans
all cursor pages and still refuses duplicate tags. REST's by-tag endpoint does
not find drafts. GraphQL does not expose immutable status, so the existing
per-upload check reads just the selected release by ID and checks its identity
against the scan before using its immutable status.

Read-only GraphQL queries and REST GETs retry transient HTTP 5xx, stream errors
and subprocess timeouts at most three times, after 1, 2 and 4 seconds. Each
attempt has a 60-second limit. Permission, not-found and malformed-response
errors fail closed, not as an absent release. Release and asset mutations are
never automatically retried. Asset digests and signatures are unchanged.

The manual `plugin-checks.yml` `release_lookup_only` probe exercises the live
lookup on a GitHub-hosted runner with publication's `GITHUB_TOKEN` permissions.
Only the owner can run that job. It reads an operator-specified draft tag and
ID; it has no signing environment and performs no release or index writes.

All publications share one concurrency group. Dry runs write nothing and share
no group, so a publication never queues behind a dry run. Uploads never use `--clobber`
or delete assets. A retry skips assets whose reported SHA256 and size match.
A different file under an existing name stops publication before that upload set
writes anything. Partial uploads remain available for an identical retry.

Different batches often contain the same dependencies. If their narinfos differ
only in the NAR URL, retain the first published metadata and URL. Every other
field, including signatures, must match. Key changes require a separate migration;
this publisher does not replace existing signatures.

Failure can leave a partial draft, a published NAR release, or some added cache
metadata. It cannot make a cache-wide update atomic. Nix sees missing paths as
cache misses, and devices must refuse builds. A retry repairs missing assets;
it does not remove valid assets from another batch. An administrator can still
change releases outside the workflow. Do not edit them during publication.

## CI reuse verification

Run these checks on a build host, never on a handheld:

```sh
nix run .#korri-plugin-churn-check
python3 nix/ci-cache-config-test.py
python3 nix/ci-cache-substitution-test.py "$CORE_STORE_OUTPUT" "$PUBLISHER_STORE_OUTPUT"
```

The churn command checks both supported architectures by default. Use
`-- --system x86_64-linux` or `-- --system aarch64-linux` for one architecture.
The substitution command needs two existing, input-addressed published outputs
without references. It downloads each into an empty isolated store, verifies signatures and content,
and proves unsigned and wrong-key exports fail without registering paths.
It neither builds nor installs the fetched outputs in the host store.
Source evaluation uses the normal Nix store. The test depends on live cache access.

The 2026-09-29 verification passed all five source mutations on both architectures,
with 21 selected packages per architecture. The original typecheck failed the
unrelated-change assertion on both architectures before the contract-file fix.
The final source-copy fixture preserves the original NAR hash before mutation.
Two real signed cache downloads and four signature refusals passed. Both job
configurations passed effective-configuration tests. Publishing also refuses an
inherited Core cache before writing the GitHub environment.

Read-only metadata probes found coverage for seven of twelve queried current
outputs across both architectures. Both Tailscale outputs, both Sunshine outputs,
and the x86 plugin-host output lacked metadata in either custom cache. These
probes did not verify their complete closures. A later live probe received HTTP
403 from GitHub. Cache coverage and availability still limit reuse.

Before this batch, [run 36588085951](https://github.com/korri-os/plugins/actions/runs/36588085951)
measured these CI steps. Jobs overlap, so these durations are not additive.

| CI step | Measured time |
| --- | --- |
| Cold-host lifecycle gate | 38m04s |
| Broad x86 validation | 20m24s |
| Selected x86 package builds | 5m54s |
| x86 signing and preparation | 2m47s |

Local mutation evaluations took 72.37 seconds for x86 and 55.54 seconds for ARM.
All eleven x86 check outputs were reused without builds on two subsequent runs,
at 49.21 and 48.05 seconds. The existing cold-host lifecycle gate passed locally
in 1285.35 seconds. Its unchanged rerun reused the result in 10.63 seconds.
The typecheck's actual derivation inputs contain the consumed contract file,
not the Core source root.

These local numbers are build-host measurements, not CI timings. The regression
adds an evaluation gate. Identical uncached checks still run, and changed
dependencies still require builds.

Post-change [run 36651820275](https://github.com/korri-os/plugins/actions/runs/36651820275)
passed on 2026-09-30 at `dc51e438e97b31c6f35d7adf382086676b963416` with
`publish=false`. Both architecture jobs passed the real cache-configuration and
source-invalidation gates, all existing checks, selected package builds, signing,
and preparation. The cold-host lifecycle passed. Publication was skipped.
Logs show publisher-cache downloads in both build jobs and lifecycle verification.
This run shows no Core-cache download; the isolated-store test separately verifies
that source. The downloaded architecture artifacts combine locally without
metadata or signature conflicts. This is not live publication acceptance.

| CI step | x86 | ARM |
| --- | --- | --- |
| Cache configuration | 3s | 3s |
| Cache-configuration regression | 6s | 5s |
| Source-invalidation regression | 1m23s | 1m07s |
| Broad validation | 26m16s | 7m35s |
| Selected package builds | 7s | 6s |
| Signing and preparation | 4m09s | 3m32s |
| Cold-host lifecycle | 49m31s | Not run |

These step durations come from GitHub's completed-job timestamps. Jobs overlap.
Selected builds follow broad validation, which can already build their outputs;
that step's short duration alone does not prove a cache speedup. This run did not
show an overall speedup: x86 validation and lifecycle both took longer than the
recorded baseline. The Core input also changed between the two runs, so this is
not a controlled comparison. No live publication or handheld operation belongs
to this batch.

## Capacity and verification limits

[GitHub's release limits](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases)
are 1,000 assets per release and less than 2 GiB per asset. Each NAR batch
still observes these limits. The metadata lives in Git and Pages, not a single
release. Pages and GitHub repository limits still apply; this is not unlimited
storage. No automatic rotation or deletion is implemented.

Metadata points to immutable NAR locations, but signing is the trust mechanism.
Deletion or account loss can still cause an outage. There is no storage bill in
this public-Release design; there is no uptime or unlimited-capacity guarantee.

Local checks cover Nix signature and byte verification, TLS redirects, multiple
packages, merging architecture outputs, shared dependencies, partial-upload
retry, wrong-commit refusal and conflicting assets. Local HTTPS upstream tests
also cover omitted NARs and metadata, dependency reuse in an empty store, healthy
empty caches, missing or invalid cache info, genuine narinfo 404s,
authentication/server/TLS/network failures, untrusted and damaged signatures,
and mismatched metadata. GitHub operations use a
file-backed test process. Live release downloads and physical ARM installation
remain separate acceptance gates. No claim of live verification follows from
these tests.

## Steam acquisition ownership cut (#110, #113)

This repository owns Steam, FEX and Proton declarations, native recipes,
scripts and plugin tests. Core keeps mechanically copied declaration snapshots
for its consumer integration tests, with the producer commit and SHA-256 hashes.
Refresh those snapshots from the committed producer, never from a working tree.

The acquisition port is grounded in Core base
`129e4381154622579e38819852ee935195ab8161` (ADR 0012). The tool-name check also
needs Core's `korri-publish declaration` command. The committed Core input is now
`github:korri-os/korri/f3aafc91f2e5d5ef485c4329e83df84764574883`,
which provides that command, the current launch contract and netplay runner
declarations. Run the checks against
the checked-in lock, without an input override:

```sh
nix build --no-link \
  .#checks.x86_64-linux.korri-steam-declaration \
  .#checks.x86_64-linux.korri-proton-tool-name \
  .#checks.x86_64-linux.korri-steam-package
```

Publication still needs both architectures to pass again at the exact
publication source, and separate approval.

The #387 follow-up advances the checked-in Core pin to
`f3aafc91f2e5d5ef485c4329e83df84764574883`. Publisher typechecks copy Core's
isolated `pluginContract` and its generated `surface.ts` import together. Only
those consumed files enter the shared contract directory; unrelated Core files
do not invalidate the typechecks. This is a pin and check repair, not publication
or device acceptance. Steam's session step keys and labels
are now generated from the declaration at build time. `korri-steam-source` runs
the session against fixture logs and compares its emitted steps with that
declaration; it also covers failure-status reporting. `korri-steam-declaration`
typechecks the declaration and its step-data generator.

Proton's declaration alone defines the artifact version. Nix evaluation reads
its tool name from `plugin.ts` and feeds the string to both Proton and Steam
builders. `korri-proton-tool-name` checks that Core's evaluator derives the same
name. The packages take no Core host build, so a Core host change does not
change their output paths. The existing
`proton-cachyos-11.0-20260601-slr-arm64` name and per-game selections stay intact.
The regression check changes the declaration version and checks both consumers.
The publisher retains its architecture-specific FEX packaging and Steam's
second-SIGTERM cleanup and daemon-read-access fixes.

Native package checks are not device or deployment proof. This batch performs
no publication, VM tests, device tests, deployment, or operational cache reset.
ADR 0012's cache reset remains an operator action in a later coordinated window.

## RetroArch startup stall cause (2026-11-11, korri-os/korri#431)

The intermittent netplay fixture failures were a RetroArch defect, not a slow
runner. Every setting constructor in `menu/menu_setting.c` of 1.22.2 returns
`ui_type` unassigned, so it holds whatever the stack held. This Qt 6 build
has `desktop_menu_enable` on by default and builds the desktop menu at every
start, where `FormLayout::add` switches on `ui_type` for each listed setting.

A stalled host in the Nix sandbox had its main thread in
`UIntRadioButtons::UIntRadioButtons` under `ui_companion_qt_init`, at 91% CPU.
The setting was the action `rewind_settings` with `ui_type` 5 (radio buttons)
and `step` 0: a loop that makes radio buttons and never ends. Outside the
sandbox the same defect crashed in `StringLineEdit::StringLineEdit` for
`updater_settings`, with `ui_type` 15 and an unassigned target.

It affects every RetroArch start, with or without netplay and with any audio
backend. That matches the earlier failures: a host that never reached its
frame, a client that never connected, and a client that never synchronized.
The launch configuration in `plugins/libretro/retroarch.ts` does not set
`desktop_menu_enable`, so the published frontend has the same defect. Its rate
on a device is not measured.

| Program, one host start per run | Runs | Stalled | Crashed |
| --- | --- | --- | --- |
| Unpatched, Nix sandbox, fresh Xvfb per run | 1,200 | 7 | 0 |
| Patched, Nix sandbox, fresh Xvfb per run | 1,200 | 0 | 0 |
| Unpatched, outside the sandbox | 600 | 0 | 3 |
| Patched, outside the sandbox | 1,200 | 0 | 0 |

`retroarch-setting-zero-init.patch` declares each result as
`rarch_setting_t result = {0};`, as RetroArch master does.
`retroarch-setting-zero-init-check.nix` compiles the ten extracted constructors
with a pattern fill for unassigned locals. It requires the unpatched source to
fail and the patched source to pass, and it gates the RetroArch build. The
fixture assertions and deadlines are unchanged. The earlier dummy-audio and
serial-precheck changes did not address this cause.

The patch changes the RetroArch output path, and each libretro core package
carries its frontend. Devices get the correction only after a new tested tag,
dry run and publication of those packages.

A later commit sets `desktop_menu_enable = "false"` in the launch
configuration and in both netplay fixtures. RetroArch then does not build the
desktop menu at all. On the x86_64 build host, 30 starts for each value gave a
median of 1.375 s to the first frame and 221 MiB with the menu, and 1.199 s and
174 MiB without it. No device was measured. The patch stays, because a raw
`overrides.config` line can turn the desktop menu on again. This second change
alters every libretro core package again and needs its own publication.

## Lock and password-fixture republish cut (2026-10-30)

Core `14de9e3e5aa17e967b0747cba3e407c886438d83` ends the state lock at
`State::drop`, before a concurrent pre-exec child can prolong its inherited
file description. Its deterministic regression and final `korri-plugin-check`,
including the x86 cold-host VM, passed on aka at that exact source.

The password fixture uses `audio_driver = "sdl2"` with
`SDL_AUDIODRIVER=dummy`. Its native correct-secret connection, frame-advancement
and wrong-secret rejection assertions are unchanged. Both architecture checks
passed for the isolated fixture repair. This is a test-fixture repair, not
proof of the underlying startup stall's cause; product audio is unchanged.

Earlier dry run `40980117267` failed the x86 password fixture and the Core
power-loss test's busy-lock reopen before VM startup. Its ARM build passed,
including slim archive preparation. Neither failure is the ARM lifecycle
exception #346. The old `build-40bbbaa7cb7a-plugin-direction` tag stays fixed.
This changed source requires its own tested tag, dry run and publication.
Earlier ARM artifacts are evidence, not reusable payloads for the new source.
The signed Nix cache and temporary raw-cache workflow remain unchanged.

At consuming source `2d2ad9ce0e7d7ce150f5c9cd2bd0fbbb5e117841`, the complete
132-check path comparison found 23 changed outputs per architecture relative
to the tested password-fixture repair. The other 86 check outputs, including
both password checks, retained their tested derivation and output paths. All
33 selected plugin package paths on each architecture were unchanged.

The combined affected set ran once, serially: all 23 x86 checks and 22 ARM
checks passed. The distinct plugins x86 integration VM passed; its output is
not the same as Core's final VM, so Core's gate alone did not replace it.
The remaining ARM runtime VM ran on fuji, reported KVM initialization failures
for both guests, then failed `Shell did not start in time` in the initial
`wait_for_unit`, before plugin assertions. Only this observed boot timeout uses
#346. No other failure was skipped and no fleet configuration changed.
Together with the unchanged results, this accounts for 131 passing checks and
one narrow ARM lifecycle exception, not a green full suite.

A fresh mGBA slim measurement with the integrated Core publisher produced
5,844,480 bytes (5.57 MiB) in 40.24 seconds on aka. The timer covered only the
publisher, with inputs prebuilt. A throwaway `/tmp` key was deleted afterward;
nothing was uploaded. Its independently checked archive SHA-256 was
`7ee078fd53b4157360ca0eb643149156b721d3f55ded43c40ec8ea6c36b42462`.

Publication scope, effective signed-cache configuration, daemon-sandboxed
source authentication, actionlint, Python syntax, Ruff and Nix formatting also
passed. The final documentation-only source is re-evaluated before tagging to
prove all tested check and selected package paths remain identical.

## Earlier slim archive republish verification (2026-10-29)

The slim batch consumes Core `79977b4383e9be5e74ceefae544a0dbbb925f447`
and retains the same 33 plugin outputs as the earlier full-archive batch.
`bitsybox`, standalone native tools and the temporary
`publish-core-main-cache.yml` workflow are outside this cut.

On aka, the real x86 mGBA `korri-publish repository` command produced a
**5,844,480-byte archive (5.57 MiB)** in **46.45 seconds**. The timer covered
publication preparation only, with inputs already built. The command used
`--platform x86_64-linux`, the default slim mode, and a throwaway key below
`/tmp`; it uploaded nothing. Its catalog retained the input-addressed output
`/nix/store/v091793jn2zrk1m8nh7pqnjds8lp4ybf-korri-plugin`.
The archive SHA-256 was independently checked against the generated catalog:
`453873590bee69714ece1fa76666a5344d557e23528b2f2132687f028769ebf5`.
This is not a production-key archive or a publication claim.

Run `40844588188` exhausted the old lifecycle job's 90-minute budget while
building the uncached Core pin, including korrid, before the VM could finish.
The lifecycle budget is now 150 minutes. Archive preparation uses Core's slim
default instead of repeating full content-addressed native closures.

The full `ci.checks` list ran once on aka for x86 and through aka on fuji/yari
for ARM, at source `33e7e3f6d571076b1237bd1d75fce4a415b24493`. All 66 x86
checks have passing results, including the cold-host VM. The first native
fantasy-runner attempt failed TIC-80 frontend startup with
`failed_to_start_audio_driver`; its unchanged isolated retry passed. This does
not prove a timing cause. Source authentication (4 tests), publication scope
(8 tests), cache configuration (2 tests), actionlint, RetroArch's source
precheck, and both architecture churn checks also passed.

The first ARM pass completed 63 of 66 checks. Three could not schedule:
`korri-runtime-plugin-host` requires `kvm` and `nixos-test`;
`sunshine-korri-input-presence` requires `nixos-test`; and
`sunshine-korri-input-seat-patch` depends on that Sunshine VM. The aka helper's
builder list omitted both test features. These are scheduler failures before
VM assertions, not three failing plugin behaviors and not three uses of the
[korri-os/korri#346](https://github.com/korri-os/korri/issues/346) exception.

Direct SSH probes found that both fuji/yari daemons report `nixos-test` and
`kvm`, while neither SSH session could find `/dev/kvm`. Retrying only the two
Sunshine checks with the verified `nixos-test` feature advertised passed. Its
committed ARM VM already selects software emulation and does not require KVM.
The runtime VM was then retried alone with both daemon-reported features
advertised. It ran on fuji. Both QEMU guests reported
`Could not access KVM kernel module` and `failed to initialize kvm: No such
file or directory`; guest boot fell back to software emulation. The test
failed with `Shell did not start in time` before plugin assertions. The
existing #346 exception applies only to this ARM lifecycle boot timeout,
not to Sunshine or to the earlier scheduler failures.

Final evidence is **66 x86 checks passed** (one isolated startup retry) and
**65 ARM checks passed** (two scheduler retries), with **one ARM lifecycle
exception**. The full suite is not green. No host virtualization, fleet
configuration, feature requirement, signature, approval or lifecycle assertion
was changed.

## Earlier full-archive republish verification (2026-10-29)

This batch republishes only the 33 plugin outputs pinned in Core's
`nix/product/published-plugins.nix`. Standalone tools and every other plugin
output are excluded. Bitsybox also retains its separate eligibility and
redistribution block.

The code was checked at `7dd7daaa3e1aa6147f014799bf134bb5d87311e0` against
Core `3c103bdae02ac65e751599e49d3f5fb870401b5e`. The publication revision also
carries these batch notes; its exact SHA is recorded in `revision.txt` and the
workflow's `expected_source_sha` input.

The approved gate for this batch is:

- All **66 x86 checks**, including the cold-host lifecycle VM.
- The other **65 ARM checks** on fuji/yari. ZQuest's first X-server capture
  failure passed its isolated retry.
- Core's own `korri-plugin-check` VM at `3c103bdae`, reported passed by the
  Core integration verification.

The ARM `korri-runtime-plugin-host` VM is an explicit exception, **not a passing
check**. Both its first local run and its isolated retry failed with
`Shell did not start in time` before plugin assertions. Neither configured ARM
builder exposes `/dev/kvm`; QEMU reported KVM initialization failure and used
software emulation.

This gate gap predates this batch. The previous five `plugin-checks.yml` pushes
to main all failed the ARM cold-host VM because the hosted ARM runner lacked
its required `kvm` system feature:

| Source commit | CI run |
| --- | --- |
| `764de30` | [40623650164](https://github.com/korri-os/plugins/actions/runs/40623650164) |
| `d3c7f98` | [40755126482](https://github.com/korri-os/plugins/actions/runs/40755126482) |
| `be4eaa9` | [40781948136](https://github.com/korri-os/plugins/actions/runs/40781948136) |
| `25759b1` | [40795348076](https://github.com/korri-os/plugins/actions/runs/40795348076) |
| `6281afe` | [40813067698](https://github.com/korri-os/plugins/actions/runs/40813067698) |

[korri-os/korri#346](https://github.com/korri-os/korri/issues/346) tracks the ARM
VM gap. Earlier batches were published with the same gap. This exception does
not weaken signatures, publisher trust, permission approval, or the existing
raw-cache checks. It does not establish ARM cold-host lifecycle acceptance or
physical-device acceptance. Images and devices are a separate cut-over.

### Serial RetroArch precheck

The automatic main run [40837024962](https://github.com/korri-os/plugins/actions/runs/40837024962)
failed its x86 netplay-host-during-play precheck. Its log shows the host,
password, overlay and settings checks building concurrently. A fresh isolated
run of the exact CI-variant netplay check passed with the same program and test.
This does not prove that concurrency caused the CI failure.

The RetroArch helper now passes `--max-jobs 1` and `--print-build-logs` to its
native check build. This applies the existing serial-check policy to the
precheck too, and retains full diagnostics if a check fails. All three native
gates, assertions and deadlines stay unchanged. A subprocess-contract regression
checks the job limit, diagnostics and gate selection, including checkout paths
with spaces.

## Moonlight Embedded removal preparation (2026-11-24)

Core ADR 0099 removes `@korri:moonlight` and `moonlight-embedded-korri` now.
Their declarations, recipe, 14 vendored patch files, native checks and publication gates
are removed. The Rust viewer owns the unchanged settings source and its
15-leaf regression tests. Protocol, pairing, Sunshine and certificate rules
are unchanged. No old release or cache metadata is deleted.

The `korri` input is pinned to removal commit
`a27386cb0d2efcd7bf2e20dc909f30b19ae0fee0`, available on Core's preparation
branch; the owner must land that exact commit before production cutover.
The viewer treaty is `834af1f4a4f1f2beecf6a75bbe2d1ef69933a5c34d62ccca7b1cb1014c9c9cc9`,
matching that korrid. ibuki's old installed viewer has the different treaty
`e9178296902fad5842fdd2d5eac1d7111ba14851a2c0e1d98a87b07df3fd8565`.

The proposed full catalog batch is the 35 plugin IDs in Core's pinned
`build-e3343461a76e-engine-default-2` catalog, minus `@korri:moonlight`:
34 outputs, retaining `@korri:viewer` on x86_64. This replaces the moving
catalog without silently dropping unrelated product plugins. The exact UTF-8
`packages` input below, with no newline, has SHA-256
`99ebcd9368c68883f456c167a6eab9058e17d9025584624b861e8ed7566714ed`.

```sh
PACKAGES='korri-plugin-beetle-ngp korri-plugin-beetle-pce-fast korri-plugin-beetle-wswan korri-plugin-fake08 korri-plugin-fbneo korri-plugin-fex korri-plugin-flycast korri-plugin-gambatte korri-plugin-gamescope korri-plugin-genesis-plus-gx korri-plugin-gw korri-plugin-handy korri-plugin-homebrewhub korri-plugin-melonds korri-plugin-mgba korri-plugin-mupen64plus korri-plugin-nestopia korri-plugin-pcsx-rearmed korri-plugin-pico8 korri-plugin-picodrive korri-plugin-prosystem korri-plugin-proton korri-plugin-retroarch korri-plugin-retrobrews korri-plugin-snes9x korri-plugin-solarus korri-plugin-ssh korri-plugin-starter-pack korri-plugin-steam korri-plugin-stella korri-plugin-sunshine korri-plugin-tailscale korri-plugin-viewer korri-plugin-zquest-classic'
```

Local preparation passes the moved viewer's 9 settings tests (94 assertions),
strict TypeScript, publication-scope tests and both architectures' output
selection checks. Neither architecture exports a Moonlight client. These are
not a release dry run, publication, or proof of streaming on ibuki.
Use the normal tested-SHA/tag and dry-run workflow above. Publication still
needs owner approval, then Core's immutable catalog pin, then ibuki's deploy
and a `korri` CLI stream from aka. Do not deploy the removal there with its
old viewer.


### Canonical Tailscale output repair

Dry run `45468344890` failed the scoped input-invalidation gate on both
architectures: Core's product selection requires `korri-plugin-tailscale`,
but the publisher exported `korri-tailscale`.

This mismatch predates the Moonlight removal. The last successful dry run,
`45358023735` (`e3343461a76eff0aa0e8ef7b8a8761d3c359918a`), pinned Core
`7ad834303cef21a85d949969f22fdf788e571db6`, whose image selection did not
include Tailscale. Against that unchanged publisher, the Core selection at
`fc314766e4957e337490101e54bef83a99862b7f` already fails on both architectures;
so does `a27386cb0`. Advancing the Core pin exposed the mismatch.

The publisher now exports only `korri-plugin-tailscale`, consistent with
Core's catalog-key selection and the other plugin outputs. Publication gate
selection, workflow defaults, current commands and the host-free churn check
use that name. No alias, fallback, special-case selection mapping or Core
change is added. `@korri:tailscale`, its program names and native service
identity do not change. The exact batch input and digest above are updated.

The new regression evaluates every product image's actual selection against
both architectures' publisher outputs. It failed before the rename and
passes after it, including Tailscale in every selected image.
