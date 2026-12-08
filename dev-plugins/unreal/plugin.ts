import { composeLaunch } from "./adapter"

export const name = "unreal"
export const title = "Unreal Engine settings"
export const description =
  "Writes Korri's vsync, render scale and anisotropic filtering into an Unreal game's GameUserSettings.ini."

export const modifiers = {
  default: {},
}

export const handlers = {
  "launch.compose": composeLaunch,
}
