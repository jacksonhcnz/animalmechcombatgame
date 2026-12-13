"""Concept oasis_spine: writes map.json beside this file.

Bases in the north-west and south-east corners. Everything is given for one half and turned a
half-turn through the middle ((x, z) -> (-x, -z)); ramp bearings turn with it (d -> d + 180).
The spine runs from the south-west corner to the north-east one, across the line between bases.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def turn_mesa(m):
    out = dict(m, x=-m["x"], z=-m["z"])
    out["ramps"] = [dict(r, dir=(r["dir"] + 180) % 360) for r in m["ramps"]]
    return out


def turn_points(points):
    return [[-x, -z] for x, z in points]


def ramp(d, length, width):
    return {"dir": d, "length": length, "width": width}


# The centre rock sits on the turning point, so it is given whole: one ramp up from each side.
centre = {"x": 0, "z": 0, "rx": 85, "rz": 85, "height": 24, "cliff": 16, "ledge": True,
          "ramps": [ramp(315, 75, 28), ramp(135, 75, 28)]}
half = [
    # Spine rocks running out to the south-west corner. The gap between the centre rock and the
    # first of them is the pass (about 55 m); the rest overlap into one wall.
    {"x": -163, "z": 163, "rx": 55, "rz": 55, "height": 18, "cliff": 16, "ledge": False,
     "ramps": [ramp(315, 55, 30)]},
    {"x": -240, "z": 240, "rx": 62, "rz": 62, "height": 24, "cliff": 16, "ledge": False,
     "ramps": []},
    # The spine's end in the corner: tall, a perch for whoever climbs its one long ramp.
    {"x": -335, "z": 335, "rx": 62, "rz": 62, "height": 32, "cliff": 18, "ledge": True,
     "ramps": [ramp(0, 75, 24)]},
    # A rough outcrop in front of the base: cover on the way out.
    {"x": -230, "z": -250, "rx": 34, "rz": 26, "height": 12, "cliff": 10, "ledge": False,
     "ramps": [ramp(315, 40, 40)]},
    # A low hill outpost on the north-west team's flank, ramps east and west.
    {"x": 170, "z": -360, "rx": 40, "rz": 32, "height": 10, "cliff": 10, "ledge": False,
     "ramps": [ramp(90, 40, 40), ramp(270, 40, 40)]},
]
# Low hummocks in the open ground: cover to move between, with sides gentle enough to walk up
# anywhere (the slope runs over more than twice their height).
for x, z, rx, rz, h in [(-60, -200, 30, 26, 7), (-250, -60, 30, 24, 6), (20, -290, 26, 22, 6),
                        (-320, -160, 24, 28, 7), (-120, -60, 22, 20, 5)]:
    half.append({"x": x, "z": z, "rx": rx, "rz": rz, "height": h, "cliff": h * 2.3, "ledge": False, "ramps": []})
mesas = [centre] + half + [turn_mesa(m) for m in half]

# Oases: sunken basins (dry for now; see the concept note).
oases = [[-215, 95], [-215, -400]]
hollows = []
for at in oases + turn_points(oases):
    hollows.append({"at": at, "radius": 44, "floor_radius": 26, "depth": 6})

# Gullies along the edges, out from each base: shallow enough to walk out of anywhere.
gullies = [
    [[-250, -405], [-150, -395], [0, -410], [150, -398], [300, -405]],
    [[-405, -250], [-395, -140], [-410, 0], [-398, 140]],
]
trenches = []
for pts in gullies + [turn_points(g) for g in gullies]:
    trenches.append({"points": pts, "width": 18, "shoulder": 14, "depth": 6, "end_depth": 6})

nw = [[x, z] for z in (-390, -355) for x in (-390, -355, -320)]

concept = {
    "id": "oasis_spine",
    "name": "Oasis Spine",
    "notes": "Bases in opposite corners (north-west and south-east), split by a broken rock spine running from the south-west corner to the north-east one. The centre rock holds the middle with a ramp up from each side; two passes cut the spine either side of it; a low hill outpost sits on each team's flank; sunken oases and gullies along the edges hide walkers from the air. Half-turn symmetric through the middle.",
    "terrain": True,
    "cell": 8,
    "size": [1000, 1000],
    "ground": {"roll": 13, "wavelength": 120, "seed": 7},
    "edge": {"width": 70, "height": 60},
    "mesas": mesas,
    "hollows": hollows,
    "trenches": trenches,
    "boulders": {"count": 240, "seed": 4207, "size": [4, 12], "max_height": 30},
    "colors": {
        "floor": ["#d8b878", "#d4b373", "#dcbd7e", "#cfae6d"],
        "high": ["#b8915a", "#b08955", "#be9860"],
        "rock": ["#9c7a4c", "#8f6f45", "#a68455", "#86683f"],
        "high_from": 9,
    },
    "spawns": {
        "north": {"facing": "centre", "points": nw},
        "south": {"facing": "centre", "points": turn_points(nw)},
    },
}

with open(os.path.join(HERE, "map.json"), "w") as f:
    f.write(json.dumps(concept, indent="\t") + "\n")
print("wrote map.json")
