"""Concept ring_arena: a round tournament arena with a raised ring walkway. Writes map.json beside this file."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tools"))
from mapkit import MapKit  # noqa: E402

N = 48
m = MapKit("ring_arena", "Ring Arena", size=N, shape="round",
           notes="A round tournament arena under the dome. A raised square ring walkway, 12 m up, circles a pillbox in the middle, with long stairs up from all four sides and watchtowers east and west for flyers.")


def quad(kind, i, layer, k, turn=0):
    """Places a block, its east-west mirror, and (through mapkit) both their north-south mirrors."""
    m.place(kind, i, layer, k, turn)
    fx = m.footprint(kind, turn)[0]
    twin_i, twin_turn = N - i - fx, (4 - turn) % 4
    if twin_i != i or twin_turn != turn:
        if not set(m.cells(kind, i, layer, k, turn)) & set(m.cells(kind, twin_i, layer, k, twin_turn)):
            m.place(kind, twin_i, layer, k, twin_turn)


TOP = 3  # the ring's floor is 12 m up: room under it for a raptor
# The ring: four bars of deck two cells wide round an 18 x 18 square.
m.deck(15, 15, 18, 2, layer=TOP)            # north bar (mirrored to the south)
m.deck(15, 17, 2, 14, layer=TOP)            # west bar
m.deck(31, 17, 2, 14, layer=TOP)            # east bar
# More supports along the bars.
for a in (19, 23):
    for y in range(TOP - 1):
        quad("support", a, y, 15)
        quad("support", 15, y, a)

# Stairs up to the ring from all four sides, two ramps wide.
m.stairs(23, 9, TOP, rises="south")
m.stairs(24, 9, TOP, rises="south")
m.stairs(38, 23, TOP, rises="west")
m.stairs(9, 23, TOP, rises="east")

# The middle: a pillbox under the ring's guns, with low walls round it.
m.place("pillbox", 23, 0, 23)
quad("half_wall", 20, 0, 20)
quad("half_wall", 21, 0, 20)

# Spawns behind a wall screen.
m.spawn(22, 2)
quad("wall", 20, 0, 7)
quad("wall", 21, 0, 7)
quad("wall", 22, 0, 7)
quad("pillbox", 16, 0, 5)

# Watchtowers east and west: perches for flyers, cover for walkers.
quad("tower", 3, 0, 22)
# Outer cover round the ring.
quad("pillar", 10, 0, 14)
quad("crate", 13, 0, 11)
quad("barrier", 6, 0, 17)
quad("container", 9, 0, 30)
quad("crate", 17, 0, 39)
quad("half_wall", 11, 0, 20)

# Railings along the ring's outer edge (every other cell, clear of the stair landings): low
# cover up on the ring, with gaps to shoot and drop through.
for a in range(15, 23, 2):
    quad("railing", a, TOP, 15)
for c in range(17, 23, 2):
    quad("railing", 15, TOP, c, 1)
# Light pylons by the towers, for looks.
quad("light_pylon", 6, 0, 26)

m.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "map.json"))
print(m.ascii())
