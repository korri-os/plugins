import type {
  LaunchSettingValue,
  PluginComposeInput,
  PluginGameFile,
  PluginIniStructure,
  PluginLaunchOutput,
  PluginSettingsDiagnostic,
  PluginSettingsDiagnosticSeverity,
} from "../../contracts/generated/korrid"

// The modifier id in plugin.ts's `modifiers`.
const modifierId = "@korri:unreal/default"

class ComposeError extends Error {
  readonly retryable = false
  constructor(
    readonly code: string,
    message: string,
  ) {
    super(message)
    this.name = "PluginError"
  }
  toJSON() {
    return { code: this.code, message: this.message, retryable: this.retryable }
  }
}

// Unreal's markers in an install folder, as korrid lists it (relative paths,
// a folder ends in `/`). Hot Wheels Unleashed on aka has all three. The Epic
// Online Services DLL (`EOSSDK-Win64-Shipping.dll`) ships with games on other
// engines too, so it is never a marker.
const markers = [
  /^Engine\/Binaries\/$/i,
  /^[^/]+\/Content\/Paks\/[^/]+\.pak$/i,
  /^[^/]+\/Binaries\/Win64\/[^/]+-Win64-Shipping\.exe$/i,
]

export function isUnreal(paths: readonly string[]): boolean {
  return paths.some(path => markers.some(marker => marker.test(path)))
}

const settingsFileName = /(^|\/)GameUserSettings\.ini$/i
const preferredFile = /\/Saved\/Config\/Windows[^/]*\/GameUserSettings\.ini$/i

// The game's GameUserSettings.ini among the files the Ludusavi manifest
// names. Hot Wheels keeps it in `Saved/SaveGames/` (tagged `save`); the
// usual place, `Saved/Config/Windows*/`, wins when both exist.
export function settingsFile(files: readonly PluginGameFile[]): PluginGameFile | undefined {
  const candidates = files.filter(file => settingsFileName.test(file.path))
  return candidates.find(file => preferredFile.test(file.path)) ?? candidates[0]
}

// The base class's section. `bUseVSync` is a UGameUserSettings property, so
// this section takes it when no subclass section carries it. `ResolutionScale`
// and `Anisotropic` are Hot Wheels' own properties (listed before the base
// ones in its file), so they go only where the file already carries them.
const engineSection = "/Script/Engine.GameUserSettings"
// The engine's scalability state. `sg.ResolutionQuality` is its render-scale
// value; the engine's own help text in the Hot Wheels binary says
// "10..100, default: 100".
const scalabilitySection = "ScalabilityGroups"
const minimumPercent = 10
const maximumPercent = 100

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase()

function carries(section: { keys: string[] }, key: string) {
  return section.keys.some(known => same(known, key))
}

function writable(name: string) {
  return !name.includes("[") && !name.includes("]")
}

// The class section that already carries `key`: the game's own subclass
// (Hot Wheels: `/Script/hotwheels.GameSpecificGameUserSettings`) before the
// Engine one. With `engineFallback`, the Engine section when it exists and no
// section carries the key. Korri never adds a section.
function sectionFor(
  structure: PluginIniStructure,
  key: string,
  engineFallback: boolean,
): string | undefined {
  const classes = structure.sections.filter(
    section => section.name.startsWith("/Script/") && writable(section.name),
  )
  const carrying = classes.filter(section => carries(section, key))
  const own = carrying.find(section => !same(section.name, engineSection))
  if (own !== undefined) return own.name
  const engine = classes.find(section => same(section.name, engineSection))
  if (engine !== undefined && (carries(engine, key) || (engineFallback && !structure.truncated))) {
    return engine.name
  }
  return undefined
}

function leaf(tree: Record<string, LaunchSettingValue> | undefined, path: string): unknown {
  let node: unknown = tree
  for (const part of path.split(".")) {
    if (node === null || typeof node !== "object") return undefined
    node = (node as Record<string, unknown>)[part]
  }
  return node
}

const vsyncPath = "video.vsync"
const renderScalePath = "video.render-scale"
const anisotropyPath = "video.anisotropic-filtering"
const anisotropy: Record<string, number> = { "2x": 2, "4x": 4, "8x": 8, "16x": 16 }

// Render scale as the integer percent both of the game's keys hold, and
// whether it had to change the requested value.
export function renderPercent(multiplier: number): { percent: number; changed: boolean } {
  const exact = multiplier * 100
  const percent = Math.min(maximumPercent, Math.max(minimumPercent, Math.round(exact)))
  return { percent, changed: Math.abs(percent - exact) > 1e-9 }
}

export function composeLaunch(input: PluginComposeInput): PluginLaunchOutput {
  if (input.modifierId !== modifierId) {
    throw new ComposeError("unreal-modifier", "Unknown Unreal modifier contribution")
  }
  const shared = input.sharedSettings
  const requested = [vsyncPath, renderScalePath, anisotropyPath].filter(
    path => leaf(shared, path) !== undefined,
  )
  // Not an Unreal game, no confirmed install, or nothing to translate: the
  // plan is unchanged.
  if (requested.length === 0 || input.game === undefined || !isUnreal(input.game.paths)) {
    return input.plan
  }
  const diagnostics: PluginSettingsDiagnostic[] = []
  // The enum is imported as a type only, so its value is written as text.
  const warning = "warning" as PluginSettingsDiagnosticSeverity.Warning
  const skip = (path: string, code: string, message: string) =>
    diagnostics.push({ code, severity: warning, message, path: path.split(".") })
  // ADR 0102: the paths written, so korrid drops the runner's "not
  // supported" warning for them.
  const applied: string[] = []
  const file = settingsFile(input.game.files)
  if (file === undefined || file.ini === undefined) {
    for (const path of requested) {
      skip(
        path,
        "unreal-no-settings-file",
        file === undefined
          ? `The Unreal adapter found no GameUserSettings.ini for this game, so ${path} was not applied.`
          : `The Unreal adapter could not read GameUserSettings.ini, so ${path} was not applied.`,
      )
    }
    return { ...input.plan, diagnostics }
  }
  const structure = file.ini
  const writes = new Map<string, [string, string][]>()
  const write = (section: string, key: string, value: string) => {
    const keys = writes.get(section) ?? []
    keys.push([key, value])
    writes.set(section, keys)
  }
  const noSection = (path: string, keys: string) =>
    skip(
      path,
      "unreal-no-section",
      `GameUserSettings.ini has no section with ${keys}, and Korri adds none, so ${path} was not applied.`,
    )

  const vsync = leaf(shared, vsyncPath)
  if (typeof vsync === "boolean") {
    const section = sectionFor(structure, "bUseVSync", true)
    if (section === undefined) noSection(vsyncPath, "bUseVSync")
    else {
      write(section, "bUseVSync", vsync ? "True" : "False")
      applied.push(vsyncPath)
    }
  }

  const scale = leaf(shared, renderScalePath)
  if (typeof scale === "number" && Number.isFinite(scale) && scale > 0) {
    // The game saves both keys with the same number: its own
    // `ResolutionScale` (integer percent) and the engine's
    // `sg.ResolutionQuality` (decimal percent). Korri writes both alike, so
    // the file agrees with itself whichever one the game reads at start.
    const { percent, changed } = renderPercent(scale)
    const own = sectionFor(structure, "ResolutionScale", false)
    const scalability = structure.sections.find(section => same(section.name, scalabilitySection))
    if (own === undefined && scalability === undefined) {
      noSection(renderScalePath, "ResolutionScale or sg.ResolutionQuality")
    } else {
      if (own !== undefined) write(own, "ResolutionScale", String(percent))
      if (scalability !== undefined) {
        write(scalability.name, "sg.ResolutionQuality", `${percent}.000000`)
      }
      applied.push(renderScalePath)
      if (changed) {
        skip(
          renderScalePath,
          "unreal-rounded",
          `Unreal takes render scale in whole percent from ${minimumPercent}% to ${maximumPercent}%; applying ${percent}% for ${scale}x.`,
        )
      }
    }
  }

  const filtering = leaf(shared, anisotropyPath)
  if (typeof filtering === "string") {
    const factor = anisotropy[filtering]
    if (factor === undefined) {
      // No observed value proves what the game does with 0 or 1.
      skip(
        anisotropyPath,
        "unreal-unsupported-value",
        `The Unreal adapter does not know the game's value for ${filtering}, so ${anisotropyPath} was not applied.`,
      )
    } else {
      const section = sectionFor(structure, "Anisotropic", false)
      if (section === undefined) noSection(anisotropyPath, "Anisotropic")
      else {
        write(section, "Anisotropic", String(factor))
        applied.push(anisotropyPath)
      }
    }
  }

  const output: PluginLaunchOutput = { ...input.plan }
  if (writes.size > 0) {
    const content = [...writes]
      .map(([section, keys]) =>
        [`[${section}]`, ...keys.map(([key, value]) => `${key}=${value}`)].join("\n"),
      )
      .join("\n")
    output.iniUpdates = [...(input.plan.iniUpdates ?? []), { path: file.path, content: `${content}\n` }]
  }
  if (applied.length > 0) output.appliedSettings = applied
  if (diagnostics.length > 0) output.diagnostics = diagnostics
  return output
}

