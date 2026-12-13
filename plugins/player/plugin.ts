// `@korri` player (Korri ADR 0112, ADR 0123), a plugin folder (ADR 0107) for
// the DEV route: `nix run .#korri-plugin-dev -- plugins/player` from a Korri
// checkout. It declares two programs and two players and nothing else.
//
// korrid starts a player as a unit of the runtime user, as
// `<program> <socket>`: korrid binds the socket, the player connects and
// speaks korri-player-treaty (Korri contracts/player). Listening takes the
// first audio player; watching takes the first player with `video: true`.
// See services/korri-player/README.md and
// services/korri-video-player/README.md.
export const name = "player"
export const title = "Player"
export const description =
  "Plays tracks and podcast episodes for listening without a gap between items, and movies and episodes for watching in a window of their own."

export const programs = {
  player: {
    nix: { flake: "../..#korri-player" },
    paths: { run: "bin/korri-player" },
  },
  "video-player": {
    nix: { flake: "../..#korri-video-player" },
    paths: { run: "bin/korri-video-player" },
  },
}

export const players = {
  player: { program: "player/run" },
  video: { program: "video-player/run", video: true },
}
