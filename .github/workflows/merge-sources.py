#!/usr/bin/env python3
"""Merge one plugin source per system into one (PUBLICATION.md).

  merge-sources.py OUTPUT_DIR SOURCE_DIR...

Each SOURCE_DIR is `korri-plugins-publish` output for one system. A record
must have the same archive in every source; its programs' builds are
combined. Every other file is copied; a file in two sources must be the
same bytes (a narinfo or NAR both systems share). The index's fields are
Core's (ADR 0107 amendment); this script adds none.
"""
import filecmp
import json
import shutil
import sys
from pathlib import Path


def main() -> None:
    output, *sources = map(Path, sys.argv[1:])
    if not sources:
        raise SystemExit(__doc__)
    output.mkdir(parents=True, exist_ok=False)
    index = None
    records = {}
    for source in sources:
        current = json.loads((source / "catalog.json").read_text())
        if index is None:
            index = {key: value for key, value in current.items() if key != "records"}
        elif {k: v for k, v in current.items() if k != "records"} != index:
            raise SystemExit(f"{source}: cache_url or publicKey differs")
        for record in current["records"]:
            known = records.get(record["plugin_id"])
            if known is None:
                records[record["plugin_id"]] = record
                continue
            for field in ("archive_url", "archive_sha256", "release_version", "title", "description"):
                if known.get(field) != record.get(field):
                    raise SystemExit(f"{record['plugin_id']}: {field} differs between systems")
            for program, builds in record.get("programs", {}).items():
                merged = known.setdefault("programs", {}).setdefault(program, {})
                for system, build in builds.items():
                    if merged.get(system, build) != build:
                        raise SystemExit(f"{record['plugin_id']}: {program} {system} differs")
                    merged[system] = build
        for path in source.iterdir():
            if path.name == "catalog.json":
                continue
            target = output / path.name
            if target.exists():
                if not filecmp.cmp(path, target, shallow=False):
                    raise SystemExit(f"{path.name} differs between sources")
                continue
            shutil.copyfile(path, target)
    index["records"] = sorted(records.values(), key=lambda record: record["plugin_id"])
    (output / "catalog.json").write_text(json.dumps(index, indent=2) + "\n")
    print(f"merged {len(records)} records from {len(sources)} sources into {output}")


if __name__ == "__main__":
    main()
