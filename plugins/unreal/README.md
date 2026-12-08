# Unreal Engine settings adapter

`@korri:unreal` contributes the launch modifier `@korri:unreal/default`
(config names it `@korri:unreal`) and
only the `launch.compose` handler. It is a Core ADR 0102 engine adapter: it
writes Korri's shared settings into an Unreal game's own
`GameUserSettings.ini`, for any runner. It declares no runner, files,
services, hosts or settings of its own.

## On by default, and how to turn it off

The adapter applies to every game it detects as Unreal while its modifier
record is enabled, as Gamescope's is (Core ADR 0008, ADR 0102). A person
turns it off for a game, a system or the device with `enabled: false` in the
existing `@korri:unreal` modifier record at that place.

Core enables a modifier only through such a record. A device image seeds
`enabled: true` for Gamescope (`services.korridLinuxDevice.initialModifiers`
in Core's `nix/product/image-plugins.nix`); the same seed for this adapter
belongs there once this plugin is published and in the image's catalog.

## What korrid gives it

korrid computes the facts before `launch.compose`, because a plugin reads no
files (`PluginComposeInput`, Core `plugin_launch.rs`):

- `sharedSettings`: the shared values for this launch that no more specific
  translator takes. A runner that declares a shared path in
  `settings.describe` keeps it; korrid does not pass it here. So a key the
  runner writes is never overwritten (Core ADR 0102 precedence).
- `game`: absent unless discovery confirms the game's install. It has the
  install folder, a bounded listing of it, and the existing files in the
  Ludusavi manifest's locations for the game. Each `.ini` file carries its
  section and key names, never a value.

## Detection

The game is Unreal when its install listing has one of:

- `Engine/Binaries/`
- `<Project>/Content/Paks/<name>.pak`
- `<Project>/Binaries/Win64/<name>-Win64-Shipping.exe`

`EOSSDK-Win64-Shipping.dll`, the Epic Online Services SDK, ships with games
on other engines too and is never a marker. Hot Wheels Unleashed on aka has
all three markers.

## Target file and section

The file is `GameUserSettings.ini` among the manifest's files.
`Saved/Config/Windows*/GameUserSettings.ini` wins when there is more than one.
Hot Wheels keeps it in `Saved/SaveGames/`, which the manifest tags `save`.

Korri never adds a section, and korrid's INI writer refuses one. For each key
the adapter uses the `/Script/...` section that already carries it, the
game's own subclass before the Engine one (Hot Wheels:
`[/Script/hotwheels.GameSpecificGameUserSettings]`). `bUseVSync` is a property
of Unreal's base class, so it falls back to
`[/Script/Engine.GameUserSettings]` when that section exists.
`ResolutionScale` and `Anisotropic` are Hot Wheels' own properties: they are
written only where the file already carries them. When no section fits, the
adapter writes nothing for that setting and warns.

## Settings

| Shared setting | Native value |
| --- | --- |
| `video.vsync` | `bUseVSync=True` or `False` |
| `video.render-scale` | Whole percent, 10 to 100: `ResolutionScale=<n>` where carried, and `[ScalabilityGroups] sg.ResolutionQuality=<n>.000000` when that section exists |
| `video.anisotropic-filtering` | `2x`, `4x`, `8x`, `16x` → `Anisotropic=2`, `4`, `8`, `16` where carried; `off` is skipped with a warning |

Hot Wheels saves `ResolutionScale` and `sg.ResolutionQuality` with the same
number (`100` and `100.000000` on aka). A read-only check cannot show which
one the game reads at start: its binary has the game's own
`SetResolutionScale` and `GetResolutionScale` functions and the engine's
`sg.ResolutionQuality` with the help text "10..100, default: 100". So the
adapter writes both with the same value, as the game's own save does. The
adapter rounds a multiplier to a whole percent within 10 to 100 and warns
when that changes the value.

`off` for anisotropic filtering has no observed native value, so the adapter
skips it with a warning.

Every warning names the setting's path (Core ADR 0057). korrid shows it with
the launch. Shared settings outside these three are not this adapter's; it
leaves them alone and adds no warning, since the runner already warns about
a value it does not support.

## One-launch values

A one-launch value lasts only that session. korrid writes it with a receipt
and restores it after the game, key by key, keeping every later change the
game's menu made (Core ADR 0056).

## Tests

`plugin.test.ts` covers detection (including the EOS SDK false positive), the
file and section choice from Hot Wheels' real structure, each conversion, the
warnings, and that a runner's key is not overwritten. The flake check
`korri-unreal-plugin` runs `tsc --strict`, the tests, and host admission.
