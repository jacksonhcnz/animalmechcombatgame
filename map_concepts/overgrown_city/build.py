"""Concept overgrown_city: a dead city swallowed by green. Writes map.json beside this file.

The ruins are the game's scattered town (random, like Crater Town's, so not mirrored); the rest is
half-turn symmetric ((x, z) -> (-x, -z)). Fallen slabs are straight ramps that climb to a ledge
and stop: perches where a tower came down.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def turn(p):
    return [-p[0], -p[1]]


# The heap where the central tower fell, in the old plaza: a walkable hill that blocks the
# avenue between the spawns.
mesas = [{"x": 0, "z": 0, "rx": 42, "rz": 42, "height": 16, "cliff": 34, "ledge": False, "ramps": []}]
# Rubble mounds, walkable all round.
for x, z, rx, rz, h in [(-90, -200, 30, 24, 8), (150, -40, 26, 22, 7), (-230, -60, 24, 20, 6)]:
    for cx, cz in ([x, z], turn([x, z])):
        mesas.append({"x": cx, "z": cz, "rx": rx, "rz": rz, "height": h, "cliff": h * 2.3, "ledge": False, "ramps": []})

# Fallen slabs: tilted floors of toppled towers, climbing 18 m and stopping.
slopes = []
for a, b in [([60, -70], [105, -115]), ([-210, -40], [-210, -105])]:
    slopes.append({"from": a, "to": b, "width": 14, "from_height": 0, "to_height": 18})
    slopes.append({"from": turn(a), "to": turn(b), "width": 14, "from_height": 0, "to_height": 18})

# Bomb craters, grassed over.
hollows = []
for at in ([-140, 40], [70, -250]):
    for p in (at, turn(at)):
        hollows.append({"at": p, "radius": 34, "floor_radius": 18, "depth": 6})

north = [[x, z] for z in (-385, -350) for x in (-75, -40, 40, 75)]

concept = {
    "id": "overgrown_city",
    "name": "Overgrown City",
    "notes": "A dead city 500 years on, swallowed by green: ruined towers of every height on rolling, grassed-over streets, fallen slabs leaning up as perches, rubble mounds, bomb craters, and a forest closing in at the edge. The ruins are scattered at random (as in Crater Town); everything else is half-turn symmetric.",
    "terrain": True,
    "cell": 8,
    "size": [1000, 1000],
    "ground": {"roll": 4, "wavelength": 90, "seed": 500},
    "boundary": {"radius": 460, "warn": 50, "trees": {"spacing": 13, "min_height": 14, "max_height": 24, "seed": 500}},
    "beyond": "flat",
    "town": {"radius": 330, "layout": "scatter", "gap": 16, "size": [14, 34], "pack": 0.5,
             "lane_width": 26, "lanes": [[[0, -330], [0, 330]], [[-330, -130], [330, -130]], [[-330, 130], [330, 130]]],
             "square": 90, "tries": 20000, "height": [6, 60], "seed": 500},
    "roads": [{"points": [[0, -460], [0, 460]], "width": 16}],
    "mesas": mesas,
    "slopes": slopes,
    "hollows": hollows,
    "boulders": {"count": 160, "seed": 500, "size": [3, 9], "max_height": 20},
    "colors": {
        "buildings": ["#7d8a74", "#6f7d68", "#8a9480", "#99a08f", "#5f6b5a"],
        "road": "#4a4d47",
        "road_line": "#7d7f6a",
    },
    "spawns": {
        "north": {"facing": "south", "points": north},
        "south": {"facing": "north", "points": [turn(p) for p in north]},
    },
}

with open(os.path.join(HERE, "map.json"), "w") as f:
    f.write(json.dumps(concept, indent="\t") + "\n")
