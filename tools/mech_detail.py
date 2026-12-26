#!/usr/bin/env python3
"""Puts the small detail pieces (bolts, vents, seams, lights, hydraulic lines, joint hubs, tail
collars, wing ribs) on the mechs in data/mechs/*.json.

tools/mech_detail.gd works out where they go, by casting rays at each part's own shaped pieces, and
this script adds them to each part's "visual", marked "detail": true, after taking out the last
lot. Change the recipes in mech_detail.gd and run this again:

    GODOT=~/godot/godot python3 tools/mech_detail.py [mech ...]

Needs xvfb-run (the shapes are read through the renderer).
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
MECHS = sys.argv[1:] or ["lion", "velociraptor", "pterodactyl"]


def main():
    godot = os.environ.get("GODOT", "godot")
    with tempfile.TemporaryDirectory() as folder:
        out = pathlib.Path(folder) / "detail.json"
        subprocess.run(["xvfb-run", "-a", godot, "--path", str(ROOT), "--rendering-driver", "opengl3",
                        "--audio-driver", "Dummy", "--script", "tools/mech_detail.gd", "--", str(out), *MECHS], check=True)
        detail = json.loads(out.read_text())
    for mech in MECHS:
        path = ROOT / "data" / "mechs" / f"{mech}.json"
        data = json.loads(path.read_text())
        added = 0
        for part in data["parts"]:
            if "visual" not in part:
                continue
            part["visual"] = [p for p in part["visual"] if not p.get("detail")]
            extra = detail.get(mech, {}).get(part["id"], [])
            part["visual"].extend(extra)
            added += len(extra)
        path.write_text(json.dumps(data, indent="\t") + "\n")
        print(f"{mech}: {added} detail pieces")


if __name__ == "__main__":
    main()
