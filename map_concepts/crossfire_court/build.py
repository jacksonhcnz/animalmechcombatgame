"""Concept crossfire_court: a four-way symmetric tournament square. Writes map.json beside this file."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tools"))
from mapkit import MapKit  # noqa: E402

N = 48
m = MapKit("crossfire_court", "Crossfire Court", size=N, shape="square",
           notes="A compact, four-way symmetric tournament square. An 8 m central block with stairs east and west is the king of the hill, with walled flank lanes either side and low cover to trade shots over.")


def quad(kind, i, layer, k, turn=0):
    """Places a block, its east-west mirror, and (through mapkit) both their north-south mirrors."""
    m.place(kind, i, layer, k, turn)
    fx = m.footprint(kind, turn)[0]
    twin_i, twin_turn = N - i - fx, (4 - turn) % 4
    if twin_i != i or twin_turn != turn:
        if not set(m.cells(kind, i, layer, k, turn)) & set(m.cells(kind, twin_i, layer, k, twin_turn)):
            m.place(kind, twin_i, layer, k, twin_turn)


# Spawns, each behind a screen of pillboxes and a low wall.
m.spawn(22, 1)
quad("pillbox", 17, 0, 6)
quad("half_wall", 21, 0, 7)
quad("half_wall", 22, 0, 7)
quad("half_wall", 23, 0, 7)

# The king of the hill: an 8 m block in the middle, stairs up from the east and the west, and
# low walls on top to fight from.
m.platform(21, 21, 6, 6, layers=2)
m.stairs(30, 23, 2, rises="west")
m.stairs(17, 23, 2, rises="east")
quad("half_wall", 21, 2, 21)
quad("half_wall", 21, 2, 22)
quad("half_wall", 22, 2, 21)

# Four pillars round the middle: tall cover to break the long sight lines.
quad("pillar", 16, 0, 16)

# The flank lanes: a full wall either side of the middle, with a gap halfway along.
for k in (11, 12, 13, 14, 16, 17, 18):
    quad("wall", 11, 0, k)
# Low cover down the outer lanes.
quad("container", 3, 0, 12)
quad("crate", 6, 0, 17)
quad("barrier", 4, 0, 21)
quad("barrier", 5, 0, 21)
quad("half_wall", 7, 0, 23)
# Cover in the inner lanes, between the flank walls and the middle.
quad("crate", 14, 0, 12)
quad("barrier", 14, 0, 20)
quad("half_wall", 15, 0, 23)
# Light pylons in the corners, for looks.
quad("light_pylon", 1, 0, 1)

m.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "map.json"))
print(m.ascii())
