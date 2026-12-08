// ADR 0100 (Korri), with the owner's changes of 2026-12-08: a library
// release may name its own program as an absolute path. Such a release runs
// through this plugin's runner, `@korri:native/program`. The runner has no
// program of its own: korrid passes the release's program as
// `input.program`, after it checks that the program exists and is
// executable, and the release's own save locations as `input.saveLocations`.
// korrid checks every path this plan returns, as for any plugin.
import type {
  PluginLaunchInput,
  PluginLaunchOutput,
  SaveKind,
  SaveLocation,
} from "../../contracts/generated/korrid"

type Save = Omit<SaveLocation, "kind"> & { kind: `${SaveKind}` }
type LaunchOutput = Omit<PluginLaunchOutput, "saveLocations"> & {
  saveLocations: Save[]
}

export const name = "native"
export const title = "Native programs"
export const description =
  "Runs the program that a game's release names in the library file."

export const runners = { program: {} }

function prepareLaunch(input: PluginLaunchInput): LaunchOutput {
  const { program, contentPath, saveRoot, accountRoot } = input
  if (contentPath === undefined || input.ref !== undefined || input.corePath !== undefined) {
    throw new Error("a release program needs the release's game file")
  }
  // The release's saves, under saveRoot. Without them the program gets one
  // location, `save`, and keeps its data and settings there.
  const declared = (input.saveLocations ?? []) as Save[]
  const data = declared.length > 0 ? saveRoot : `${saveRoot}/save`
  const saveLocations: Save[] =
    declared.length > 0 ? declared : [{ key: "save", kind: "save", path: data }]
  // Writable and outside every save location; the shared cache root is
  // read-only to games (as cemu and eden).
  const cache = `${accountRoot}/.cache`
  return {
    command: program,
    args: [contentPath],
    env: {
      XDG_DATA_HOME: data,
      XDG_CONFIG_HOME: data,
      XDG_CACHE_HOME: cache,
      // SDL draws on Korri's X11 display (Gamescope's on the Thor).
      SDL_VIDEODRIVER: "x11",
      SDL_VIDEO_DRIVER: "x11",
    },
    // The program's folder, as Steam and Lutris start a game.
    cwd: program.slice(0, program.lastIndexOf("/")) || "/",
    directories: [...saveLocations.map(location => location.path), cache],
    saveLocations,
  }
}

export const handlers = { "launch.prepare": prepareLaunch }
