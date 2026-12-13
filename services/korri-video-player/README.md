# korri-video-player

The `@korri` video player (Korri ADR 0123): it plays a movie or an episode
for watching and tells korrid what plays. `plugins/player/plugin.ts`
declares it as `players.video = { program: "video-player/run", video: true }`,
after the audio player.

It is a program of its own, not the audio player with a picture: the audio
player has no clock (its ring paces it), and a movie needs picture and sound
on one clock.

## How korrid runs it

```text
korri-video-player <socket>
```

- korrid binds a Unix socket and starts the player as
  `korri-watching-player.service`, a transient unit of the runtime user,
  with `DISPLAY=:0`, the render node, the V4L2 decoder devices and the
  runtime user's PipeWire socket (`PIPEWIRE_PROPS={ state.restore-props =
  false }`).
- The player connects (it retries for 5 s) and speaks
  `korri-player-treaty` (Korri `contracts/player`). Exit status 2 means a
  wrong argument list. It exits when korrid closes the connection, after
  `quit`, when its PipeWire stream fails, or when the X server goes away.
- At start it opens one ordinary X11 window (`Korri video`, class
  `Korri-video-player`, `_NET_WM_PID` set, black, no pointer) and keeps it
  until it exits, across items. korrid finds it by the unit's PIDs and makes
  it full screen; the player never asks for full screen. A close from the
  window manager is ignored.
- At start it also makes its PipeWire stream, inactive. The same node plays
  every item, so korrid sets the media level once, before the first sound.

## The pipeline

`playbin` with:

| Part | What |
|---|---|
| Picture | `glimagesink` into the player's window through `VideoOverlay`, GLES 2 on EGL with an X11 window (`GST_GL_API=gles2`, `GST_GL_PLATFORM=egl`, `GST_GL_WINDOW=x11`; the environment may override them). It scales the picture to the window and keeps its aspect ratio |
| Sound and clock | `audioconvert ! audioresample !` a `GstAudioSink` of the player's own (`src/audiosink.rs`) that writes F32 48 kHz stereo into a 21 ms ring; the stream's process callback empties it (`src/audio.rs`). GStreamer's audio base sink takes its clock from that, so picture and sound follow the device |
| Decode | by rank: a hardware decoder first (on the Thor the stateful `v4l2h264dec` and `v4l2h265dec` from Iris; on aka VA-API's `vah264dec`), libav (`avdec_*`) otherwise |
| Flags | `video+audio+buffering`: no soft volume (korrid sets the level), no subtitles (not in this build) |

When an error comes before the item started and the pipeline holds a
hardware decoder, the player builds a software-only `playbin` (every decoder
whose class says `Hardware` loses its rank) and loads the item again, at
the last requested position; korrid does not see a second `loaded`. The
next `load_current` goes back to hardware first.

`pipewiresink` is not used. Measured on aka (GStreamer 1.28, PipeWire
1.6.8): its clock jumped ahead by as long as the pipeline stayed paused
before the first play (1 s paused: +1.02 s; 3 s: +3.0 s), then stood still
as long, and it makes a new node for every item.

## The treaty here

| Event | When |
|---|---|
| `loaded {id, dur?, seekable}` | the item prerolled, paused, with its first picture in the window |
| `started {id}` | the pipeline first reached playing for this item |
| `position {id, pos, dur?}` | once a second while playing |
| `ended {id}` | end of stream; the player pauses itself. A `seek` and `play` play again |
| `error {id, kind, message}` | `kind`: `resource` (fetch: 404, refused, a redirect), `stream` (cannot decode or demux), `core`, `other`, `state`, `seek`; `protocol` for a bad command, an invalid HTTP load or a `load_next` (the video player takes no next item) |
| `buffering {percent}` | the network buffer ran low (below 100) and refilled (100). The pipeline pauses while it refills and goes on when korrid still wants it playing |

A `seek` before `loaded` waits for the preroll. Seeks are accurate.

`load_current` may carry `headers` (ADR 0114), handled as the audio player
does: only the source made for that item's URL gets them, on every range
read; a protected item must be HTTP(S) through `souphttpsrc`, and it
refuses redirects. GStreamer debug output and graph dumps are disabled, and
the player's own lines name decoders, sizes and frame counts, never a URL
or a header.

The journal gets one line at `loaded`, `started`, `ended`, a replaced item
and `quit`: `decoders=… size=WxH rendered=N dropped=N software_only=…`.
The video sink counts frames since its last pause or seek.

## Build and bench

```sh
nix build .#korri-video-player     # from the repository root, both systems
```

`treaty/` is a copy of Korri's `contracts/player` and is not committed:
`package.nix` takes it from the Core input. For a cargo build on aka, copy
it there from a Korri checkout at the flake.lock `korri` revision.

`bench/` proves the program without korrid:

- `bench/aka.sh PLAYER` (on aka, inside `bench/flake.nix`'s shell): a
  headless Sway with Xwayland and Korri's scratchpad rule, a 30 s 1080p30
  H.264 + AAC file behind `bench/origin.py` (it serves only with a
  per-run `Authorization` value, counts every request, and answers
  `/redirect` with a 302), and `bench/drive.py` in a user unit named
  `korri-watching-player` with `DISPLAY` and `PIPEWIRE_PROPS` set.
- `bench/drive.py PLAYER BASE SECRET_FILE` is korrid's side: it starts the
  player, places its window with korrid's Sway command, and checks three bad
  loads, load, play, started, position, seek, pause, resume, ended, the
  clock against wall time, one PipeWire node before and after, quit, that
  the header reached the origin, that no redirect was followed, and that
  the player's output never held the header. `packages.aarch64-linux.drive`
  carries it and the origin for a device.
