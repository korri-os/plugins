"""Run the folder's plugin.ts in Core's real sandbox/executor, never install a plugin.

nix/folder-check.nix admits the folder as a device does (Core ADR 0107)."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

folder, program, korrid, record = sys.argv[1:]
files = {"eden/eden": program + "/bin/eden"}
assert Path(files["eden/eden"]).is_file()
with tempfile.TemporaryDirectory(prefix="eden-contract-") as work:
    for account in ("Player One", "Player Two"):
        home = str(Path(work) / account)
        saves = str(Path(work) / account / "saves/game")
        content = "/games/Title '; $(exit 21).nsp"
        launch = dict(runnerId="@korri:eden/eden", program=record, contentPath=content,
                      accountRoot=home, saveRoot=saves, cacheRoot=work + "/cache",
                      files=files, artifacts={})
        def run(value):
            return subprocess.run([korrid, "plugin-run", folder + "/plugin.ts", json.dumps(value),
                                   '{"modifiers":[]}', "fixture"],
                                  capture_output=True, text=True, timeout=30)
        result = run(launch)
        assert result.returncode == 0, result.stderr
        assert result.stdout.split("\0") == ["-f", "-g", content,
                                              home, home + "/.local/share", home, ""]
        assert Path(saves + "/nand/user/save").is_dir()
        for invalid in [dict(runnerId="wrong"), dict(corePath="/core.so"),
                        dict(contentPath="relative"), dict(saveRoot="relative"),
                        dict(overrides={"settings": {"plugin": {"fullscreen": False}}})]:
            rejected = run(launch | invalid)
            assert rejected.returncode != 0 and not rejected.stdout
print("Eden folder: real sandbox launch passed for two accounts")
