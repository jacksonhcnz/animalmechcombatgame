"""Concept river_ford: writes map.json beside this file.

Half-turn symmetric through the middle ((x, z) -> (-x, -z); ramp bearings d -> d + 180).
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def turn_points(points):
    return [[-x, -z] for x, z in points]


def turn_mesa(m):
    out = dict(m, x=-m["x"], z=-m["z"])
    out["ramps"] = [dict(r, dir=(r["dir"] + 180) % 360) for r in m["ramps"]]
    return out


# The north hillside: a broad, low rise whose whole south face is one gentle slope to the valley.
hill = {"x": 0, "z": -390, "rx": 330, "rz": 110, "height": 18, "cliff": 22, "ledge": False,
        "ramps": [{"dir": 180, "length": 150, "width": 70}]}
# Rocky knolls on the hillside's flanks, part way down: cover on the way to the fords.
knolls = [
    {"x": -300, "z": -230, "rx": 40, "rz": 30, "height": 10, "cliff": 12, "ledge": False,
     "ramps": [{"dir": 90, "length": 40, "width": 45}]},
    {"x": 260, "z": -250, "rx": 34, "rz": 28, "height": 8, "cliff": 12, "ledge": False,
     "ramps": [{"dir": 225, "length": 40, "width": 45}]},
]
# The island in the middle: tall enough that the hilltops can't see each other over it, with a
# ramp up from the east and the west.
island = {"x": 0, "z": 0, "rx": 90, "rz": 55, "height": 30, "cliff": 18, "ledge": True,
          "ramps": [{"dir": 90, "length": 80, "width": 30}, {"dir": 270, "length": 80, "width": 30}]}
# Hummocks on the valley floor: cover to move between, with sides gentle enough to walk up.
hummocks = [{"x": x, "z": z, "rx": rx, "rz": rz, "height": h, "cliff": h * 2.3, "ledge": False, "ramps": []}
            for x, z, rx, rz, h in [(-150, -205, 30, 24, 6), (150, -215, 26, 22, 6), (-430, 30, 30, 26, 7),
                                    (300, -25, 28, 22, 6), (-60, -265, 24, 20, 5)]]
# Rocky outcrops on the north braid's bank: steep, so they are cover rather than perches.
outcrops = [{"x": x, "z": z, "rx": 22, "rz": 16, "height": 9, "cliff": 8, "ledge": False, "ramps": []}
            for x, z in [(-200, -172), (380, -172)]]
half = [hill] + knolls + hummocks + outcrops
mesas = [island] + half + [turn_mesa(m) for m in half]

# The river runs east to west in two braids, one each side of the island, with a short side
# channel off each; they run on past the battle area into the land beyond.
north_braid = [[-1000, -150], [-520, -115], [-260, -140], [0, -115], [260, -95], [520, -135], [1000, -105]]
side = [[-520, -115], [-390, -40], [-260, 30], [-150, 80]]
rivers = []
for pts in (north_braid, side):
    rivers.append({"points": pts, "width": 28, "depth": 3})
    rivers.append({"points": turn_points(pts), "width": 28, "depth": 3})

north = [[x, z] for z in (-440, -405) for x in (-60, -20, 20, 60)]

concept = {
    "id": "river_ford",
    "name": "River Ford",
    "notes": "Two hillsides face each other across a green valley. A braided river runs east to west through it, one braid each side of a rocky island hill that blocks the view between the hilltops. A ring of trees marks the battle area. Half-turn symmetric.",
    "terrain": True,
    "cell": 8,
    "size": [1400, 1400],
    "ground": {"roll": 5, "wavelength": 110, "seed": 12},
    "boundary": {"radius": 540, "warn": 50, "trees": {"spacing": 15, "min_height": 12, "max_height": 20, "seed": 21}},
    "beyond": "flat",
    "mesas": mesas,
    "rivers": rivers,
    "boulders": {"count": 220, "seed": 77, "size": [4, 12], "max_height": 40},
    "spawns": {
        "north": {"facing": "south", "points": north},
        "south": {"facing": "north", "points": turn_points(north)},
    },
}

with open(os.path.join(HERE, "map.json"), "w") as f:
    f.write(json.dumps(concept, indent="\t") + "\n")
