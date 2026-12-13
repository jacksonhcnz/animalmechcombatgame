"""Concept canyon_fork: writes map.json beside this file.

Four-way symmetric: everything is mirrored east to west (x -> -x) and north to south (z -> -z).
The ground is the rim (height about 0); the canyon is dug 28 m down with trenches, and ramps
out of it are trenches that rise from the canyon floor (end_depth 0).
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
DEPTH = 28


def four(points):
    """The line and its mirrors (east-west, north-south and both), without repeats."""
    out = []
    for sx in (1, -1):
        for sz in (1, -1):
            line = [[sx * x, sz * z] for x, z in points]
            if line not in out:
                out.append(line)
    return out


def canyon(points, width, shoulder=12):
    return {"points": points, "width": width, "shoulder": shoulder, "depth": DEPTH, "end_depth": DEPTH}


def climb(points, width=22):
    """A ramp out of the canyon: from the canyon floor at its first point up to the rim at its last."""
    return {"points": points, "width": width, "shoulder": 10, "depth": DEPTH, "end_depth": 0}


trenches = []
# The west branch from the north stem round the island and back to the south stem; mirrored east.
for line in four([[0, -620], [0, -300], [-170, -170], [-195, 0]]):
    trenches.append(canyon(line, 56))
# Wide basins at each end, where the teams start.
for line in four([[0, -470], [0, -380]]):
    trenches.append(canyon(line, 120))
# Ramps: from each branch's outer bend up to the outer rim, from its inner side up onto the
# island, and from each stem up to the rims either side of it.
for line in four([[-205, 0], [-340, 20]]):
    trenches.append(climb(line))
for line in four([[-180, 30], [-70, 60]]):
    trenches.append(climb(line))
for line in four([[-20, -330], [-150, -360]]):
    trenches.append(climb(line))

north = [[x, z] for z in (-455, -420) for x in (-40, 0, 40)]

concept = {
    "id": "canyon_fork",
    "name": "Canyon Fork",
    "notes": "Each team starts in a basin deep in a canyon that splits round a high island of rock and joins again at the far end. Ramps climb from the canyon floor to the outer rims, onto the island and up beside each stem. Four-way symmetric.",
    "terrain": True,
    "cell": 8,
    "size": [900, 1100],
    "ground": {"roll": 6, "wavelength": 100, "seed": 5},
    "edge": {"width": 60, "height": 40},
    "trenches": trenches,
    "boulders": {"count": 150, "seed": 515, "size": [4, 11], "max_height": 30},
    "colors": {
        "floor": ["#b8643a", "#b26038", "#bd6a40", "#ad5c35"],
        "high": ["#c98552", "#c27e4c", "#cf8b58"],
        "rock": ["#8e4a2c", "#9a5232", "#84442a", "#a05a38"],
        "high_from": -10,
    },
    "spawns": {
        "north": {"facing": "south", "points": north},
        "south": {"facing": "north", "points": [[x, -z] for x, z in north]},
    },
}

with open(os.path.join(HERE, "map.json"), "w") as f:
    f.write(json.dumps(concept, indent="\t") + "\n")
