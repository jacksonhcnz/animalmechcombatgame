"""Concept shattered_towers: a dead city, 500 years on. Writes map.json beside this file.

Towers are hollow, roofless shells with jagged tops. Ground-floor breaches (8 m tall, room for a
raptor) let walkers through them; blast holes higher up let flyers through. A toppled skyscraper
lies across the middle in three broken pieces. Mirrored north to south.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tools"))
from mapkit import MapKit  # noqa: E402

N = 64
m = MapKit("shattered_towers", "Shattered Towers", size=N, shape="square",
           notes="A dead city 500 years on. Hollow tower shells with ground-floor breaches to walk through and blast holes up high to fly through. A toppled skyscraper lies across the middle in three broken pieces, as a wall, a bridge and the high ground.")


def shell(i, k, w, d, height, doors=(), blasts=()):
    """A hollow, roofless tower: walls round a w x d footprint, `height` layers high, the top
    broken off unevenly. doors: (side, offset, width) ground breaches two layers tall. blasts:
    (side, offset, width, from_layer, to_layer) holes higher up. Sides are n, s, w and e."""
    def side_of(a, c):
        return {"n": c == 0, "s": c == d - 1, "w": a == 0, "e": a == w - 1}

    def along(side, a, c):
        return a if side in ("n", "s") else c

    for a in range(w):
        for c in range(d):
            if a not in (0, w - 1) and c not in (0, d - 1):
                continue
            # Jagged top: up to two layers lower, varying round the walls.
            top = height - ((a * 7 + c * 13 + i) % 3)
            open_layers = set()
            on = side_of(a, c)
            for side, off, width in doors:
                if on[side] and off <= along(side, a, c) < off + width:
                    open_layers |= {0, 1}
            for side, off, width, y0, y1 in blasts:
                if on[side] and off <= along(side, a, c) < off + width:
                    open_layers |= set(range(y0, y1 + 1))
            y = 0
            while y < top:
                if y in open_layers:
                    y += 1
                elif y + 1 < top and y + 1 not in open_layers:
                    m.place("tall_block", i + a, y, k + c)
                    y += 2
                else:
                    m.place("cube", i + a, y, k + c)
                    y += 1


# Spawns, with wreckage to hide behind.
m.spawn(30, 1)
m.place("container", 25, 0, 7)
m.place("container", 36, 0, 7)
m.place("half_wall", 30, 0, 8)
m.place("half_wall", 31, 0, 8)
m.place("half_wall", 32, 0, 8)

# The towers (north half; each is mirrored to the south).
shell(4, 6, 9, 7, 7, doors=[("e", 2, 3), ("s", 3, 3)], blasts=[("w", 2, 2, 4, 5), ("e", 2, 2, 4, 5)])
shell(42, 4, 11, 8, 9, doors=[("s", 4, 3), ("w", 3, 3)], blasts=[("n", 6, 3, 5, 7), ("s", 6, 3, 5, 7)])
shell(18, 11, 7, 6, 5, doors=[("e", 2, 2), ("w", 2, 2)])
shell(52, 17, 8, 9, 10, doors=[("w", 3, 3), ("s", 2, 3)], blasts=[("n", 3, 2, 6, 8), ("s", 5, 2, 6, 8)])
shell(2, 18, 7, 8, 6, doors=[("e", 3, 3), ("s", 2, 3)], blasts=[("n", 2, 3, 3, 4)])

# The toppled skyscraper, lying east to west across the middle, broken in three. Each piece is
# 8 m high: a wall between the teams, and high ground for whoever climbs it.
for start, length in ((12, 10), (25, 14), (42, 10)):
    m.platform(start, 30, length, 4, layers=2)
m.stairs(31, 26, 2, rises="south")
m.stairs(32, 26, 2, rises="south")
m.stairs(16, 26, 2, rises="south")
m.stairs(47, 26, 2, rises="south")
# Broken floors along its back: low cover up top.
for a in (27, 36, 19, 44):
    m.place("half_wall", a, 2, 31)
# Rubble in the gaps between the pieces.
m.place("crate", 23, 0, 30)
m.place("barrier", 40, 0, 31)

# Dead lamp posts along the old avenue, and rubble in the streets.
for k in (12, 21):
    m.place("light_pylon", 27, 0, k)
    m.place("light_pylon", 36, 0, k)
m.scatter(["crate", "barrier", "half_wall", "cube"], 34, (2, 4, 61, 27), seed=500)

m.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "map.json"))
print(m.ascii())
print(len(m.blocks), "blocks")
