"""Compare three generated cores' programs to hold the frontend-override claim.

Called by frontend-override-check.nix with the program builds of the default
mGBA core, the same core with an explicit frontend, and an untouched second
core (Core ADR 0107: a core's folder names one program, `retroarch`).
"""

import os
import sys


def load(program, core):
    # The program's paths are links into the frontend and core builds.
    def real(relative):
        return os.path.realpath(os.path.join(program, relative))

    cores = os.path.join(program, "lib/retroarch/cores")
    (library,) = os.listdir(cores)
    return {
        "files": {
            "retroarch": real("bin/retroarch"),
            "retroarch-settings": real("share/retroarch/settings.json"),
            core: real(f"lib/retroarch/cores/{library}"),
        }
    }


def require(condition, message):
    if not condition:
        raise SystemExit(f"frontend override check failed: {message}")


def main():
    default_path, overridden_path, untouched_path = sys.argv[1:4]
    default = load(default_path, "mgba")
    overridden = load(overridden_path, "mgba")
    untouched = load(untouched_path, "gambatte")

    # The override reaches the program the runner actually starts.
    require(
        default["files"]["retroarch"] != overridden["files"]["retroarch"],
        "the overriding core kept the default frontend binary",
    )
    require(
        "retroarch-pinned" in overridden["files"]["retroarch"],
        f"expected the pinned build, got {overridden['files']['retroarch']}",
    )

    # The settings evidence is derived from the selected binary, so it moves
    # with it. A core answering settings.describe from the default build's
    # schema while running a different build would report the wrong keys.
    require(
        default["files"]["retroarch-settings"]
        != overridden["files"]["retroarch-settings"],
        "settings evidence did not follow the selected frontend",
    )

    # Only the frontend changed. The core library is the same file.
    require(
        default["files"]["mgba"] == overridden["files"]["mgba"],
        "overriding the frontend also changed the libretro core",
    )

    # No other plugin is replaced. A second core keeps the default frontend.
    require(
        untouched["files"]["retroarch"] == default["files"]["retroarch"],
        "overriding one core changed another core's frontend",
    )
    require(
        untouched["files"]["gambatte"] != default["files"]["mgba"],
        "the second core did not carry its own libretro core",
    )

    print("frontend override check passed")


if __name__ == "__main__":
    main()
