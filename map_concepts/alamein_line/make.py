"""Concept alamein_line: writes map.json beside this file.

Mirrored across the middle (z -> -z), so both teams have the depression on their west and the
coast road on their east, as on the real line. Ramp bearings mirror as d -> 180 - d.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def mirror_mesa(m):
    out = dict(m, z=-m["z"])
    out["ramps"] = [dict(r, dir=(180 - r["dir"]) % 360) for r in m["ramps"]]
    return out


def mirror_line(points):
    return [[x, -z] for x, z in points]


# North half (negative z); each is mirrored to the south.
ridges = [
    # The long ridge (after Miteirya), broken at the railway.
    {"x": -170, "z": -230, "rx": 110, "rz": 28, "height": 12, "cliff": 14, "ledge": False,
     "ramps": [{"dir": 0, "length": 60, "width": 30}, {"dir": 180, "length": 60, "width": 30}]},
    {"x": 110, "z": -240, "rx": 70, "rz": 24, "height": 10, "cliff": 14, "ledge": False,
     "ramps": [{"dir": 0, "length": 55, "width": 35}, {"dir": 180, "length": 55, "width": 35}]},
    # A tel by the coast road: the best look-out on the east side.
    {"x": 240, "z": -110, "rx": 45, "rz": 35, "height": 16, "cliff": 12, "ledge": True,
     "ramps": [{"dir": 270, "length": 70, "width": 40}]},
]
mesas = ridges + [mirror_mesa(m) for m in ridges] + [
    # A low ridge in the middle (after Ruweisat), west of the halt.
    {"x": -190, "z": 0, "rx": 75, "rz": 24, "height": 9, "cliff": 12, "ledge": False,
     "ramps": [{"dir": 0, "length": 50, "width": 40}, {"dir": 180, "length": 50, "width": 40}]},
]

# Trench lines in front of each side's start, with a gap at the railway.
trench_lines = [
    [[-260, -380], [-230, -395], [-230, -375], [-180, -395], [-130, -375], [-60, -390]],
    [[50, -390], [110, -375], [170, -395], [230, -378], [300, -392]],
]
trenches = []
for line in trench_lines:
    for pts in (line, mirror_line(line)):
        trenches.append({"points": pts, "width": 10, "shoulder": 10, "depth": 4, "end_depth": 4})
# The depression: a broad sunken flat down the west side, with slopes gentle enough to walk.
trenches.append({"points": [[-335, -560], [-350, -220], [-315, 0], [-350, 220], [-335, 560]],
                 "width": 100, "shoulder": 34, "depth": 14, "end_depth": 14})

xs = [-210, -170, -130, -90]
north = [[x, -520] for x in xs] + [[x, -485] for x in xs]

concept = {
    "id": "alamein_line",
    "name": "Alamein Line",
    "notes": "Open desert between a coast railway and a sunken salt-flat flank. Two long low ridges and trench lines guard each side, a small station halt holds the middle, and the depression gives a hidden low route round the west. Inspired by the real El Alamein line of 1942. Mirrored across the middle (z -> -z).",
    "terrain": True,
    "cell": 8,
    "size": [1000, 1240],
    "ground": {"roll": 3, "wavelength": 110, "seed": 42},
    "edge": {"width": 60, "height": 46},
    "town": {"radius": 120, "layout": "scatter", "gap": 9, "size": [10, 20], "pack": 0.9,
             "lane_width": 14, "lanes": [[[0, -120], [0, 120]], [[-120, 0], [120, 0]]],
             "square": 30, "tries": 20000, "height": [5, 12], "seed": 3},
    "roads": [
        {"points": [[0, -620], [0, 620]], "width": 12},
        {"points": [[360, -620], [350, -200], [365, 200], [360, 620]], "width": 14},
        {"points": [[0, 0], [360, 0]], "width": 12},
    ],
    "mesas": mesas,
    "trenches": trenches,
    "boulders": {"count": 160, "seed": 1942, "size": [3, 9], "max_height": 16},
    "colors": {
        "floor": ["#d8b878", "#d4b373", "#dcbd7e", "#cfae6d"],
        "high": ["#c9a463", "#c49f5e", "#ceaa69"],
        "rock": ["#a88a5c", "#9c7f53", "#b39462", "#94784e"],
        "high_from": 8,
        "road": "#5a554c", "road_line": "#e8dcb0",
        "buildings": ["#e6dcc4", "#ddd2b8", "#d2c6aa", "#efe6d0"],
    },
    "spawns": {
        "north": {"facing": "south", "points": north},
        "south": {"facing": "north", "points": mirror_line(north)},
    },
}

with open(os.path.join(HERE, "map.json"), "w") as f:
    f.write(json.dumps(concept, indent="\t") + "\n")
print("wrote map.json")
