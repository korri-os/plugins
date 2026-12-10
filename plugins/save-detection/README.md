# Save detection

`@korri:save-detection` proposes where a native game keeps its saves (Core
ADR 0122). After a session of a game whose release names a `program` and
no save location in `paths` (`save`, `states`, `screenshots`), korrid runs
its `saves.detect` handler in the background. The handler asks Korri's AI
interface (Core ADR 0121) with the game's own folders and the read and list
tools, then turns the answer into proposed locations in token form
(`{saves}/…`). It proposes save data only: never a folder inside the
sandbox's layer (`{saves}/.layer`, `{saves}/.layer-work`), never a path
outside the game's save folder, and never a settings file.

The plugin declares `usesAi`: each run sends the game's file names and some
file contents to the device's AI provider (for example `@korri:llm`).
korrid refuses the AI interface to a plugin that does not declare it.

The plugin performs no effects. A proposal changes nothing until a person
accepts a location; that writes it into the release's `paths`.

## Use

```sh
nix run <korri>#korri-plugin-dev -- plugins/save-detection --install @korri --host <device>
korri saves proposals                      # each game's proposed paths, kinds and reasons
korri saves accept GAME_ID '{saves}/…'     # write one into the release's paths
korri saves reject GAME_ID '{saves}/…'     # drop one
korri saves no-saves GAME_ID               # the game never saves; detection stops
```

Detection runs after every session until the release names a save
location or the game is marked "no saves". A proposal with no locations is
the model's "nothing here yet"; it does not stop the runs.
