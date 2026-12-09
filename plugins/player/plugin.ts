// `@korri` player (Korri ADR 0112), a plugin folder (ADR 0107) for the DEV
// route: `nix run .#korri-plugin-dev -- plugins/player` from a Korri
// checkout. It declares one program and one player and nothing else.
//
// korrid starts the player as a unit of the runtime user, as
// `<player/run> <socket>`: korrid binds the socket, the player connects and
// speaks korri-player-treaty (Korri contracts/player). See
// services/korri-player/README.md.
export const name = "player"
export const title = "Player"
export const description =
  "Plays tracks and podcast episodes for listening through its own PipeWire stream, without a gap between items."

export const programs = {
  player: {
    nix: { flake: "../..#korri-player" },
    paths: { run: "bin/korri-player" },
  },
}

export const players = {
  player: { program: "player/run" },
}
