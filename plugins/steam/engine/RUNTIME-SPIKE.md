# Spike: Proton-CachyOS in the Steam Linux Runtime (2026-12-05)

The question: can the engine runner start Proton through Valve's Steam Linux
Runtime (pressure-vessel) instead of the plugin's FHS, on the AYN Thor
(aarch64) and aka (x86_64)? Evidence below is from Thor unless it says aka.

## Which runtime

`@korri:proton`'s unpack drops `require_tool_appid` from the release's
`toolmanifest.vdf`. The unmodified release archives name:

| Release | `require_tool_appid` | Runtime |
|---|---|---|
| `proton-cachyos-11.0-20260601-slr-arm64.tar.xz` | 4185400 | Steam Linux Runtime 4.0 - Arm64 |
| `proton-cachyos-11.0-20260601-slr-x86_64.tar.xz` | 4183110 | Steam Linux Runtime 4.0 |

## Where Korri gets it

Valve publishes versioned images at
`https://repo.steampowered.com/steamrt4/images/<version>/` with a
`SHA256SUMS`. Korri hosts nothing (ADR 0042); the device downloads from Valve,
as it does the engine package. Pinned: `4.0.20261021.265997`
(`latest-public-stable` on 2026-12-05).

| File | Bytes | sha256 |
|---|---|---|
| `SteamLinuxRuntime_4-arm64.tar.xz` | 98928800 | `a6a6a6e9…7455061` |
| `SteamLinuxRuntime_4.tar.xz` | 175077288 | `aa9dd1aa…0a910` |

Unpacked, the arm64 runtime is 462 MB. Download and unpack on Thor: 15 s.

## Starting it

- `_v2-entry-point --verb=run` inside `korri-steam-engine-fhs` (bubblewrap)
  works: pressure-vessel nests in the FHS's sandbox, as korri, from a
  systemd unit.
- A read-only runtime fails: `openat(.../files/.ref): Permission denied`,
  also with `PRESSURE_VESSEL_COPY_RUNTIME=1` and a separate
  `PRESSURE_VESSEL_VARIABLE_DIR`. korrid's artifacts are read-only, so the
  session runs a korri-owned copy (3 s cold copy on Thor, 467 MB).
- Start time of an empty container, three runs each:

| Setting | ms |
|---|---|
| default | 6357, 5592, 5898 |
| `PRESSURE_VESSEL_GENERATE_LOCALES=0` | 1380, 1074, 1273 |
| `PRESSURE_VESSEL_COPY_RUNTIME=1` | 6183, 6053, 6200 |
| both | 1188, 1021, 1482 |

## Graphics

pressure-vessel imported Mesa 26.2.3 from `/run/opengl-driver`.
`steam-runtime-system-info` in the container: GLX and EGL GL 4.6 and GLES 3.2
on FD740. `vulkaninfo --summary` lists Turnip Adreno 740 (Mesa 26.2.3) and
llvmpipe. The tool's own X11 Vulkan draw test reports `cannot-draw`; Vulkan
itself loads.

## Controllers

- Proton in the container with a scratch copy of Balatro's prefix: the second
  `winedevice.exe` maps `winebus.sys`, `winexinput.sys` and holds
  `/dev/input/event9` to `event12` open. The prefix registers four
  `WINEBUS\VID_045E&PID_028E` devices (Xbox 360). Balatro itself did not start
  there: no engine was running (`steamclient_init unable to load native
  steamclient library`).
- The runtime's SDL2 (sdl2-compat 2.32.74 over SDL3 3.4.18) with Proton's
  `files/lib/aarch64-linux-gnu` first and `SDL_JOYSTICK_DISABLE_UDEV=1`:
  `SDL_Init` 0, four `Xbox 360 Controller`.
- The same load outside a container, with the runtime's own loader, on aka
  (x86_64) and fuji (aarch64): `SDL_Init` ok (`korri-steam-runtime-sdl`).
  Proton's x86_64 folder holds ten libraries the runtime also has
  (libxkbcommon, libwebp, libnghttp2 and others); they load together.

## Not shown by the spike

- A game picture through the engine and the container: a second Balatro
  beside a live release-17 session reached `steam.exe` but no game process.
  The first device launch of the change is the proof.
- Your Average Bear's opening video, a FEX game, aka launches, launch times
  against the FHS runner. Neither game is installed on Thor.
- Audio through the per-game PipeWire inside the container.
