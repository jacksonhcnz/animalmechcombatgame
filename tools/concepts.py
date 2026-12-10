#!/usr/bin/env python3
"""Map concepts for the map-builder skill: quick top-down designs to choose from before a map is
built properly. Each concept lives in map_concepts/<id>/:

    concept.json   its idea: title, pitch, inspiration, style, status and notes
    map.json       the map itself (a block map, or a terrain map of organic ground)
    build.py       for block maps: the mapkit script that writes map.json (so it can be redone)
    sketch.png     the top-down picture, drawn by the game's own code (tools/map_sketch.gd)

Concepts stay out of data/maps, so nothing here ships until one is promoted.

    tools/concepts.py new <id> --style blocks|terrain --title "..." --pitch "..." [--inspiration "..."]
    tools/concepts.py sketch <id>|all         runs build.py (if any), then draws sketch.png
    tools/concepts.py pick <id> [--note ...]  chosen for development
    tools/concepts.py flag <id> [--note ...]  kept for later development
    tools/concepts.py reject <id> [--note ...]
    tools/concepts.py list [--status flagged]
    tools/concepts.py board                   map_concepts/BOARD.md and board.html, every concept
    tools/concepts.py promote <id> [--as map_id]   copies it into data/maps to build out

Set GODOT to the Godot binary (default: godot).
"""
import argparse
import datetime
import html
import json
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOME = os.path.join(ROOT, "map_concepts")
STATUSES = ["picked", "flagged", "new", "built", "rejected"]
BADGE = {"picked": "#2e9e5b", "flagged": "#e0a21a", "new": "#5b7fa6", "built": "#7a5cc2", "rejected": "#9a9a9a"}


def folder(cid):
    return os.path.join(HOME, cid)


def load(cid):
    path = os.path.join(folder(cid), "concept.json")
    if not os.path.exists(path):
        sys.exit("no concept '%s' (map_concepts/%s/concept.json)" % (cid, cid))
    return json.load(open(path))


def save(concept):
    concept["updated"] = datetime.date.today().isoformat()
    with open(os.path.join(folder(concept["id"]), "concept.json"), "w") as f:
        f.write(json.dumps(concept, indent="\t") + "\n")


def every():
    if not os.path.isdir(HOME):
        return []
    found = []
    for name in sorted(os.listdir(HOME)):
        if os.path.exists(os.path.join(HOME, name, "concept.json")):
            found.append(json.load(open(os.path.join(HOME, name, "concept.json"))))
    return found


BLOCK_TEMPLATE = '''"""Concept {id}: {title}. Writes map.json beside this file."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tools"))
from mapkit import MapKit  # noqa: E402

m = MapKit("{id}", "{title}", size=48, shape="square", notes="{pitch}")
m.spawn(22, 2)  # north pad, mirrored to a south one
# ... build the concept here (see tools/mapkit.py) ...
m.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "map.json"))
'''

TERRAIN_TEMPLATE = {
    "terrain": True,
    "cell": 8,
    "size": [1200, 1200],
    "ground": {"roll": 4, "wavelength": 90, "seed": 1},
    "edge": {"width": 60, "height": 60},
    "spawns": {
        "north": {"facing": "south", "points": [[-40, -500], [0, -500], [40, -500], [-40, -530], [0, -530], [40, -530]]},
        "south": {"facing": "north", "points": [[40, 500], [0, 500], [-40, 500], [40, 530], [0, 530], [-40, 530]]},
    },
}


def cmd_new(a):
    if os.path.exists(folder(a.id)):
        sys.exit("concept '%s' already exists" % a.id)
    os.makedirs(folder(a.id))
    concept = {
        "id": a.id,
        "title": a.title,
        "pitch": a.pitch,
        "inspiration": a.inspiration or "",
        "style": a.style,
        "status": "new",
        "note": "",
        "created": datetime.date.today().isoformat(),
    }
    save(concept)
    if a.style == "blocks":
        with open(os.path.join(folder(a.id), "build.py"), "w") as f:
            f.write(BLOCK_TEMPLATE.format(id=a.id, title=a.title.replace('"', "'"), pitch=a.pitch.replace('"', "'")))
    else:
        terrain = dict(TERRAIN_TEMPLATE, id=a.id, name=a.title, notes=a.pitch)
        with open(os.path.join(folder(a.id), "map.json"), "w") as f:
            f.write(json.dumps(terrain, indent="\t") + "\n")
    print("made map_concepts/%s (%s): now write its %s, then: tools/concepts.py sketch %s" % (a.id, a.style, "build.py" if a.style == "blocks" else "map.json", a.id))


def sketch_one(concept):
    here = folder(concept["id"])
    build = os.path.join(here, "build.py")
    if os.path.exists(build):
        run = subprocess.run([sys.executable, build], capture_output=True, text=True)
        if run.returncode != 0:
            print("FAIL  %s: build.py failed:\n%s" % (concept["id"], run.stderr.strip()[-1500:]))
            return False
    godot = os.environ.get("GODOT", "godot")
    run = subprocess.run([godot, "--headless", "--path", ROOT, "--script", "tools/map_sketch.gd", "--",
                          os.path.join(here, "map.json"), os.path.join(here, "sketch.png")], capture_output=True, text=True)
    lines = [l for l in (run.stdout + run.stderr).splitlines() if l.startswith(("SKETCH", "FAIL", "SCRIPT ERROR"))]
    print("\n".join("%s: %s" % (concept["id"], l) for l in lines) or "%s: no output (is GODOT set?)" % concept["id"])
    return run.returncode == 0


def cmd_sketch(a):
    targets = every() if a.id == "all" else [load(a.id)]
    ok = all([sketch_one(c) for c in targets if c["status"] != "rejected" or a.id != "all"])
    sys.exit(0 if ok else 1)


def set_status(cid, status, note):
    concept = load(cid)
    concept["status"] = status
    if note:
        concept["note"] = note
    save(concept)
    print("%s is now %s%s" % (cid, status, (": " + note) if note else ""))


def cmd_list(a):
    rows = [c for c in every() if not a.status or c["status"] == a.status]
    rows.sort(key=lambda c: (STATUSES.index(c["status"]), c["id"]))
    for c in rows:
        print("%-9s %-24s %-8s %s%s" % (c["status"], c["id"], c["style"], c["title"], ("  [" + c["note"] + "]") if c.get("note") else ""))
    if not rows:
        print("no concepts" + (" marked %s" % a.status if a.status else ""))


def cmd_board(a):
    concepts = every()
    concepts.sort(key=lambda c: (STATUSES.index(c["status"]), c["id"]))
    md = ["# Map concepts", "", "Made by `tools/concepts.py board`. Statuses: picked (develop next), flagged (later), new, built, rejected.", ""]
    for status in STATUSES:
        group = [c for c in concepts if c["status"] == status]
        if not group:
            continue
        md.append("## %s (%d)" % (status.capitalize(), len(group)))
        md.append("")
        for c in group:
            md.append("### %s (`%s`, %s)" % (c["title"], c["id"], c["style"]))
            md.append("")
            md.append(c["pitch"])
            if c.get("inspiration"):
                md.append("")
                md.append("Inspiration: " + c["inspiration"])
            if c.get("note"):
                md.append("")
                md.append("Note: " + c["note"])
            if os.path.exists(os.path.join(folder(c["id"]), "sketch.png")):
                md.append("")
                md.append("![%s](%s/sketch.png)" % (c["title"], c["id"]))
            md.append("")
    with open(os.path.join(HOME, "BOARD.md"), "w") as f:
        f.write("\n".join(md) + "\n")
    cards = []
    for c in concepts:
        img = "%s/sketch.png" % c["id"]
        has = os.path.exists(os.path.join(HOME, img))
        cards.append(
            '<article class="card %s"><div class="pic">%s</div><div class="body">'
            '<span class="badge" style="background:%s">%s</span><h2>%s</h2><p class="id">%s · %s</p><p>%s</p>%s%s</div></article>'
            % (c["status"], '<img src="%s" alt="">' % img if has else "<span>no sketch yet</span>", BADGE[c["status"]], c["status"],
               html.escape(c["title"]), html.escape(c["id"]), c["style"], html.escape(c["pitch"]),
               '<p class="insp">Inspiration: %s</p>' % html.escape(c["inspiration"]) if c.get("inspiration") else "",
               '<p class="note">%s</p>' % html.escape(c["note"]) if c.get("note") else ""))
    page = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>Map concepts</title><style>
body{font-family:system-ui,sans-serif;background:#16181b;color:#e8e8e8;margin:24px}
h1{font-weight:600}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:18px}
.card{background:#202429;border-radius:8px;overflow:hidden}.card.rejected{opacity:.45}
.pic{aspect-ratio:1;background:#0e1012;display:flex;align-items:center;justify-content:center;color:#777}
.pic img{width:100%;height:100%;object-fit:contain;image-rendering:pixelated}
.body{padding:12px 14px}.body h2{margin:6px 0 2px;font-size:18px}.id{color:#999;font-size:12px;margin:0 0 8px}
.badge{color:#fff;font-size:11px;text-transform:uppercase;letter-spacing:.06em;padding:2px 8px;border-radius:10px}
.insp{color:#aab;font-size:13px}.note{color:#e0c060;font-size:13px}</style></head><body>
<h1>Map concepts</h1><p>Picked first, then flagged for later, then new. North is at the top of every sketch; the white bar is 100 m.</p>
<div class="grid">{cards}</div></body></html>""".replace("{cards}", "".join(cards))
    with open(os.path.join(HOME, "board.html"), "w") as f:
        f.write(page)
    print("wrote map_concepts/BOARD.md and map_concepts/board.html (%d concepts)" % len(concepts))


def cmd_promote(a):
    concept = load(a.id)
    target = a.as_id or a.id
    dest = os.path.join(ROOT, "data", "maps", target + ".json")
    if os.path.exists(dest):
        sys.exit("data/maps/%s.json already exists" % target)
    data = json.load(open(os.path.join(folder(a.id), "map.json")))
    data["id"] = target
    data["name"] = data.get("name") or concept["title"]
    with open(dest, "w") as f:
        f.write(json.dumps(data, indent="\t") + "\n")
    concept["status"] = "built"
    concept["map_id"] = target
    save(concept)
    print("copied to data/maps/%s.json; now: tools/map_check.sh %s --write --bots 90 --shots /tmp/%s" % (target, target, target))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    n = sub.add_parser("new")
    n.add_argument("id")
    n.add_argument("--style", choices=["blocks", "terrain"], required=True)
    n.add_argument("--title", required=True)
    n.add_argument("--pitch", required=True)
    n.add_argument("--inspiration")
    s = sub.add_parser("sketch")
    s.add_argument("id")
    for name in ("pick", "flag", "reject"):
        x = sub.add_parser(name)
        x.add_argument("id")
        x.add_argument("--note", default="")
    l = sub.add_parser("list")
    l.add_argument("--status", choices=STATUSES)
    sub.add_parser("board")
    pr = sub.add_parser("promote")
    pr.add_argument("id")
    pr.add_argument("--as", dest="as_id")
    a = p.parse_args()
    os.makedirs(HOME, exist_ok=True)
    if a.cmd == "new":
        cmd_new(a)
    elif a.cmd == "sketch":
        cmd_sketch(a)
    elif a.cmd in ("pick", "flag", "reject"):
        set_status(a.id, {"pick": "picked", "flag": "flagged", "reject": "rejected"}[a.cmd], a.note)
    elif a.cmd == "list":
        cmd_list(a)
    elif a.cmd == "board":
        cmd_board(a)
    elif a.cmd == "promote":
        cmd_promote(a)


if __name__ == "__main__":
    main()
