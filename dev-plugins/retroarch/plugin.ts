export const name = "retroarch"
export const title = "RetroArch"
export const description = "Shared RetroArch settings family."
// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "autoconfig": { nix: { flake: "../..#dev.retroarch.autoconfig", run: "share/libretro/autoconfig" } },
  "retroarch": { nix: { flake: "../..#dev.retroarch.retroarch", run: "bin/retroarch" } },
  "retroarch-settings": { nix: { flake: "../..#dev.retroarch.retroarch-settings", run: "settings.json" } },
}
export const families = {
  retroarch: { id: "@korri:retroarch", title: "RetroArch" },
}
