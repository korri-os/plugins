import type {
  PluginLaunchInput,
  PluginLaunchOutput,
} from "../../contracts/generated/korrid"

export const name = "zquest-classic"
export const title = "ZQuest Classic"
export const description =
  "Plays Zelda Classic .qst quests with account-owned saves."

// Retain the system and runner names from Korri legacy's producer.
export const systems = {
  "zelda-classic": {
    title: "Zelda Classic Quest",
    // Native unpacked quest files only; packed quest archives are not claimed.
    content: { extensions: ["qst"] },
    // Public ids (Core ADR 0090), checked 2026-11-20 on wikidata.org: the
    // ZQuest Classic engine that runs the quests. The other authorities
    // have no checked id.
    externalIds: { wikidata: ["Q122171496"] },
  },
}
// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "zplayer": { nix: { flake: "../..#dev.zquest-classic.zplayer", run: "bin/zplayer" } },
}
export const runners = {
  zplayer: {
    program: "zplayer",
    systems: ["zelda-classic"],
  },
}

function prepareLaunch(input: PluginLaunchInput): PluginLaunchOutput {
  if (input.corePath !== undefined) {
    throw new Error("ZQuest Classic is standalone and loads no core")
  }
  if (
    input.overrides?.config !== undefined ||
    Object.keys(input.overrides?.settings ?? {}).length > 0
  ) {
    throw new Error("ZQuest Classic does not implement Korri launch overrides")
  }
  // Provider-ref routes carry no file. ZQuest Classic always loads one quest.
  if (!input.contentPath) {
    throw new Error("ZQuest Classic requires a quest file")
  }
  // Account-owned storage follows Zelda3. The launcher owns native state files.
  return {
    command: input.program,
    args: ["--", input.contentPath, `${input.accountRoot}/zquest-classic`],
    env: {},
  }
}

export const handlers = { "launch.prepare": prepareLaunch }
