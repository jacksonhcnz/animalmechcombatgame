#!/usr/bin/env python3
"""Adds small drawn-only detail to the map editor's blocks in data/blocks.json: panel seams and
trims on walls and blocks, frames on crates, ribs and door bars on containers, braces and a ladder
on the watchtower, bands on the tank, rungs on the light pylon, firing slits on the pillbox and
rebar sticking out of broken walls.

Each detail part is a box with "solid": false (mechs and shots pass through it, and computer
pilots ignore it) and "detail": true, so running this again replaces the last lot. The rest of
the file is left exactly as it is.

    python3 tools/block_detail.py
"""
import json
import pathlib
import re

PATH = pathlib.Path(__file__).resolve().parent.parent / "data" / "blocks.json"


def box(lo, hi, tone):
    return {"shape": "box", "min": [round(v, 3) for v in lo], "max": [round(v, 3) for v in hi], "tone": tone, "solid": False, "detail": True}


def seams_x(x0, x1, y0, y1, z, out, step, tone="dark"):
    """Vertical seams across a face at depth z (facing out along z: out is +1 or -1)."""
    parts = []
    n = max(1, int(round((x1 - x0) / step)))
    for k in range(1, n):
        x = x0 + (x1 - x0) * k / n
        parts.append(box([x - 0.06, y0, min(z, z + out * 0.06)], [x + 0.06, y1, max(z, z + out * 0.06)], tone))
    return parts


def seams_z(z0, z1, y0, y1, x, out, step, tone="dark"):
    parts = []
    n = max(1, int(round((z1 - z0) / step)))
    for k in range(1, n):
        z = z0 + (z1 - z0) * k / n
        parts.append(box([min(x, x + out * 0.06), y0, z - 0.06], [max(x, x + out * 0.06), y1, z + 0.06], tone))
    return parts


def band(lo, hi, y0, y1, tone, proud=0.08):
    """A band round a box from lo to hi (x, z corners), from height y0 to y1."""
    (x0, z0), (x1, z1) = lo, hi
    return [
        box([x0 - proud, y0, z0 - proud], [x1 + proud, y1, z0], tone),
        box([x0 - proud, y0, z1], [x1 + proud, y1, z1 + proud], tone),
        box([x0 - proud, y0, z0], [x0, y1, z1], tone),
        box([x1, y0, z0], [x1 + proud, y1, z1], tone),
    ]


def face_seams(x0, x1, z0, z1, y0, y1, step, tone="dark"):
    return (seams_x(x0, x1, y0, y1, z0, -1, step, tone) + seams_x(x0, x1, y0, y1, z1, 1, step, tone)
            + seams_z(z0, z1, y0, y1, x0, -1, step, tone) + seams_z(z0, z1, y0, y1, x1, 1, step, tone))


def recipes():
    r = {}
    r["half_wall"] = seams_x(-4, 4, 0.2, 2.9, -0.8, -1, 2.0) + seams_x(-4, 4, 0.2, 2.9, 0.8, 1, 2.0)
    r["wall"] = (seams_x(-4, 4, 0.2, 7.3, -1, -1, 2.0) + seams_x(-4, 4, 0.2, 7.3, 1, 1, 2.0)
                 + [box([-4, 3.5, -1.08], [4, 3.7, -1], "dark"), box([-4, 3.5, 1], [4, 3.7, 1.08], "dark")])
    r["barrier"] = [box([-3.7, 0.6, -0.95], [3.7, 0.7, 0.95], "dark")] + seams_x(-3.7, 3.7, 0.7, 1.85, -0.45, -1, 2.5) + seams_x(-3.7, 3.7, 0.7, 1.85, 0.45, 1, 2.5)
    # A crate: a darker frame round each face and a band across the middle.
    crate = band((-2.2, -2.2), (2.2, 2.2), 0.0, 0.3, "bark") + band((-2.2, -2.2), (2.2, 2.2), 3.3, 3.6, "bark") + band((-2.2, -2.2), (2.2, 2.2), 1.65, 1.95, "bark")
    for x in (-2.2, 2.2):
        for z in (-2.2, 2.2):
            crate.append(box([x - 0.12, 0, z - 0.12], [x + 0.12, 3.6, z + 0.12], "bark"))
    r["crate"] = crate
    # A pillbox: a dark firing slit on each side and seams.
    r["pillbox"] = [
        box([-4, 2.2, -7.1], [4, 2.8, -7], "steel"), box([-4, 2.2, 7], [4, 2.8, 7.1], "steel"),
        box([-7.1, 2.2, -4], [-7, 2.8, 4], "steel"), box([7, 2.2, -4], [7.1, 2.8, 4], "steel"),
    ] + face_seams(-7, 7, -7, 7, 0.2, 2.1, 3.5)
    r["gate"] = [box([-8, 6.6, -1.3], [-6, 7.6, 1.3], "hazard"), box([-4, 6.6, -1.3], [-2, 7.6, 1.3], "hazard"),
                 box([0, 6.6, -1.3], [2, 7.6, 1.3], "hazard"), box([4, 6.6, -1.3], [6, 7.6, 1.3], "hazard")] + band((-12, -1.2), (-8, 1.2), 0, 0.5, "dark") + band((8, -1.2), (12, 1.2), 0, 0.5, "dark")
    r["cube"] = face_seams(-4, 4, -4, 4, 0.3, 3.7, 4.0) + band((-4, -4), (4, 4), 3.6, 4.0, "dark", 0.06)
    r["tall_block"] = face_seams(-4, 4, -4, 4, 0.3, 7.7, 4.0, "steel") + band((-4, -4), (4, 4), 3.8, 4.1, "steel", 0.06) + band((-4, -4), (4, 4), 7.6, 8.0, "steel", 0.06)
    # A deck: beams underneath and hazard stripes along its edges.
    r["deck"] = [box([-4, 2.8, -2.2], [4, 3.2, -1.8], "dark"), box([-4, 2.8, 1.8], [4, 3.2, 2.2], "dark"),
                 box([-4, 3.92, -4.06], [4, 4.0, -3.7], "hazard"), box([-4, 3.92, 3.7], [4, 4.0, 4.06], "hazard")]
    r["support"] = band((-1, -1), (1, 1), 0, 0.4, "dark", 0.15) + band((-1, -1), (1, 1), 3.6, 4.0, "dark", 0.15)
    r["railing"] = [box([-4, 1.6, -0.3], [4, 1.75, 0.3], "dark")] + [box([x - 0.12, 0, -0.3], [x + 0.12, 1.6, 0.3], "dark") for x in (-3.7, 0, 3.7)]
    r["pillar"] = sum((band((-1.6, -1.6), (1.6, 1.6), y, y + 0.35, "steel", 0.1) for y in (0, 4, 8, 11.65)), [])
    # A container: ribs along its long sides, door bars on one end.
    cont = []
    for k in range(1, 12):
        x = -7.3 + 14.6 * k / 12
        cont.append(box([x - 0.1, 0.3, -1.9], [x + 0.1, 3.5, -1.8], "container"))
        cont.append(box([x - 0.1, 0.3, 1.8], [x + 0.1, 3.5, 1.9], "container"))
    cont += [box([-7.3, 3.55, -1.86], [7.3, 3.7, 1.86], "steel")]
    cont += [box([7.8, 0.4, z - 0.07], [7.9, 3.4, z + 0.07], "dark") for z in (-1.2, -0.4, 0.4, 1.2)]
    r["container"] = cont
    # A watchtower: braces between the legs and a ladder up one.
    tower = []
    for y in (4, 8):
        tower += [box([-4.6, y, -5.5], [4.6, y + 0.35, -5.1], "steel"), box([-4.6, y, 5.1], [4.6, y + 0.35, 5.5], "steel"),
                  box([-5.5, y, -4.6], [-5.1, y + 0.35, 4.6], "steel"), box([5.1, y, -4.6], [5.5, y + 0.35, 4.6], "steel")]
    for k in range(24):
        y = 0.5 * k + 0.4
        tower.append(box([-0.8, y, 6.0], [0.8, y + 0.1, 6.15], "hazard"))
    tower += [box([-0.9, 0, 6.0], [-0.75, 12, 6.15], "steel"), box([0.75, 0, 6.0], [0.9, 12, 6.15], "steel")]
    r["tower"] = tower
    # A tank: steel bands and a ladder.
    tank = band((-6.5, -4), (6.5, 4), 2.3, 2.6, "steel", 0.1) + band((-4, -6.5), (4, 6.5), 2.3, 2.6, "steel", 0.1)
    tank += band((-6.5, -4), (6.5, 4), 5.0, 5.3, "steel", 0.1) + band((-4, -6.5), (4, 6.5), 5.0, 5.3, "steel", 0.1)
    for k in range(14):
        y = 0.5 * k + 0.4
        tank.append(box([6.5, y, -0.6], [6.62, y + 0.1, 0.6], "dark"))
    r["tank"] = tank
    r["light_pylon"] = [box([-0.75, y, -0.75], [0.75, y + 0.15, 0.75], "dark") for y in (0.0, 3.5, 7.0)] + [box([-2.3, 10.5, -1.1], [2.3, 10.6, 1.1], "dark")]
    # Broken walls: rusty rebar sticking up out of the top.
    r["ruin_wall"] = [box([x - 0.06, 6.0, -0.06], [x + 0.06, 7.8, 0.06], "rust") for x in (-2.8, -1.3, 1.6, 3.0)]
    r["ruin_block"] = [box([x - 0.06, 3.2, z - 0.06], [x + 0.06, 4.0, z + 0.06], "rust") for x, z in ((-2.5, -1.5), (1.8, 2.0), (2.6, -2.4))]
    return r


def main():
    text = PATH.read_text()
    data = json.loads(text)
    lines = text.split("\n")
    # Take out the last lot.
    lines = [line for line in lines if '"detail": true' not in line]
    # Put back commas the removal left hanging: a part line followed by the closing bracket.
    for i in range(len(lines) - 1):
        if lines[i].rstrip().endswith("},") and lines[i + 1].strip() == "]":
            lines[i] = lines[i].rstrip()[:-1]
    extra = recipes()
    out = []
    current = None
    in_parts = False
    for line in lines:
        m = re.search(r'"id": "([a-z_]+)"', line)
        if m and line.startswith("\t\t\t"):
            current = m.group(1)
        if line.strip() == '"parts": [':
            in_parts = True
        elif in_parts and line.strip() == "]":
            in_parts = False
            added = extra.get(current, [])
            if added:
                indent = "\t\t\t\t"
                out[-1] = out[-1].rstrip() + ","
                for k, part in enumerate(added):
                    out.append(indent + json.dumps(part, separators=(", ", ": ")) + ("," if k < len(added) - 1 else ""))
        out.append(line)
    result = "\n".join(out)
    json.loads(result)  # still valid
    PATH.write_text(result)
    count = sum(len(v) for v in extra.values())
    print(f"blocks.json: {count} detail parts on {len(extra)} blocks")


if __name__ == "__main__":
    main()
