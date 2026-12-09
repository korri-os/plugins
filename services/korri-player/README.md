# korri-player

The `@korri` player (Korri ADR 0112): it plays what korrid hands it and tells
korrid what was heard. `plugins/player/plugin.ts` declares it as a program and
a player for the DEV plugin-folder route.

GStreamer's `playbin` decodes into an appsink; a 250 ms ring feeds the
player's own PipeWire stream (the player spike's approach B). The stream is
made once at start, INACTIVE, F32 48 kHz stereo, and connects natively, so
korrid finds its node through the client's `pipewire.sec.pid` and the unit's
cgroup. The node carries `state.restore-props=false` and `media.role=Music`.
Play and pause switch the stream on and off; the node never changes, so korrid
sets the music level while the player is paused, before the first sound.

## How korrid runs it

```text
korri-player <socket>
```

- korrid binds a Unix socket in a directory it owns and starts the player,
  as a unit of the runtime user, with the socket's path as its only argument.
- The player connects (it retries for 5 s), then speaks
  `korri-player-treaty` (Korri `contracts/player`): line-delimited JSON, one
  connection. Exit status 2 means a wrong argument list.
- The player starts paused, with no item. `load_current` loads and stays
  paused until `play`.
- It exits when korrid closes the connection, after `quit`, or when its
  PipeWire stream fails. korrid starts it again, paused.

`load_current` and `load_next` may include a `headers` map (ADR 0114).
Only the source created for that item URI receives those fields, including
on range reads. The separate next-item probe uses the same policy. A
protected HTTP source must be souphttpsrc; it refuses redirects. A load
without headers does not inherit another item's policy. After a failed
preroll the player tears down the failed source before accepting another
URI, without destroying its PipeWire output.

GStreamer debug and graph dumps are disabled because they can print headers.
Fetch errors report the item and kind, not the server's text. No command
or header is written to disk.

What each event means here:

| Event | When |
|---|---|
| `loaded {id, dur?, seekable}` | the current item prerolled. `dur` is absent when GStreamer cannot tell yet |
| `started {id}` | the first sound of a `load_current` item reached the PipeWire stream |
| `position {id, pos, dur?}` | once a second while playing; `id` is the item the stream plays |
| `switched {from, id, gapless}` | the stream moved from one item to the next. `gapless` is false only when the pipeline had to restart |
| `ended {id}` | the stream played the last sample and nothing followed. The player pauses itself. A next item that arrives too late is dropped: korrid loads it with `load_current` |
| `error {id, kind, message}` | `id` names the failed item, current or next. `kind`: `resource`, `stream`, `core`, `other`, `timeout`, `seek`, `state`; `protocol` (with no `id`) for a bad command |
| `buffering {percent}` | the network buffer ran low (below 100) and refilled (100). The pipeline is paced by the ring, so a stall is heard as silence |

A next item is probed (GStreamer's Discoverer, in a pipeline of its own, 15 s
limit) before `playbin` gets it. A next item that fails reports `error` with
its id, and the current item plays to its end. A next item that passes the
probe and then fails inside `playbin` still stops the pipeline: the current
item plays what the ring holds (up to 250 ms), then ends.

A seek and a jump (`load_current` while playing) flush the ring, so the new
position is heard at once.

## Measured (aka, GStreamer 1.28.7, PipeWire 1.6.8, 2026-12-09)

`bench/proof.sh` against the Nix build. Each seam joins `a` and `b`, one sine
sweep split at sample 150001; `gap` 0 means `b` follows `a` at the exact
sample. The level (0.25) was set while paused, after `loaded`, before `play`.

| Case | Result |
|---|---|
| FLAC seam | gap 0, longest silence 1 sample, gain 0.25, first 10 ms at the set level |
| AAC (m4a) seam | gap 0, longest silence 1 sample |
| Opus seam over HTTP | gap 0, longest silence 1 sample |
| MP3 seam, LAME CLI encode (`LAME3.100` tag) | gap 0 |
| MP3 seam, ffmpeg encode (`Lavc` tag) | gap 2063 samples (43 ms) |
| Bad next: 404, a text file, a refused connection | `error` for the next item; all 150001 samples of `a` heard; `ended a` |
| Seek while playing | new position heard within the measurement's resolution (about 20 ms) |
| Jump while playing | `b` heard 16 ms after the command; no sound of `a` after it |
| korrid closes the socket | the unit exits |
| https (production ossicle), 36 min episode | `loaded` 2167.8 s, seekable; seek to 30 s heard at 30.8 s in 0.8 s |

What remains:

- MP3 files encoded by ffmpeg keep a 43 ms gap. GStreamer's `mpegaudioparse`
  reads gapless information only from a LAME tag whose encoder string starts
  with `LAME`; ffmpeg writes the same delay and padding fields under `Lavc`.
  A fix belongs in GStreamer.
- GStreamer 1.28's `playbin3` loses most of an Ogg/Opus item over HTTP
  (`oggdemux` in push mode checks the duration at the end of the file and
  seeks back; about 1.1 s of a 3.1 s file is heard). The player uses
  `playbin`, which plays it whole and without a gap. `playbin3` with the
  `download` flag also plays it, at the cost of a temporary file for every item.
- A seek while a handed next item has not started yet is not measured.

## Build and bench

```sh
nix build .#korri-player                 # from the repository root; runs the ring's tests
services/korri-player/bench/sync.sh      # copy the crate, the bench and Korri's treaty to aka
ssh simon@aka 'cd korri-player-bench && bench/run.sh test'
ssh simon@aka 'cd korri-player-bench && PLAYER=/nix/store/…/bin/korri-player bench/proof.sh'
```

`treaty/` is a copy of Korri's `contracts/player` and is not committed:
`package.nix` takes it from `nix/default.nix`'s `korri-listening` argument,
and `bench/sync.sh` from a Korri checkout.

## Korri's treaty

The `korri-listening` input pins `github:korri-os/korri/87b4d7c88…` (the
slice 2 treaty branch). Move the pin to the landed commit when integrating.
The main Core input stays unchanged. Once that input includes ADR 0114,
remove `korri-listening`; `nix/default.nix` defaults it to `korri`.

## Per-item header bench (aka)

Run `bench/headers.py` with Python inside `bench/flake.nix`'s shell, `PLAYER`
set to the package binary, and `MEDIA` pointing to `gen_media.py`'s data.
It needs aka's PipeWire Dummy sink. Two local HTTP origins count requests;
random, per-run values protect two different tracks. No account token is
needed. The bench checks current, next probe, next GET, a seek's byte
range, two redirect refusals, a headerless item at another host, and the
player journal and socket events. It records the Dummy sink while an
unauthorized next fails, then checks the current track's head and tail.

On aka the current track played all 150001 samples after the failed next.
The live test used a private socket: pyxis refused a load without headers;
with the bearer the first track started and the next switched and advanced.
A headerless episode from the real ossicle also played after a protected
pyxis load. This is player evidence, not a handheld deployment.
