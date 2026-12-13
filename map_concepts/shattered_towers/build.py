"""Concept shattered_towers: a dead city 500 years on, swallowed by the forest. Writes map.json
beside this file.

Towers are hollow, roofless shells: rows of empty windows, vines climbing the walls, broken
floors inside, trees growing out of the tops, and the tallest leaning over. Ground-floor breaches
(8 m tall, room for a raptor) let walkers through them; blast holes higher up let flyers through.
A toppled skyscraper lies across the middle in three broken pieces, grown over. Trees, ferns,
dead street lamps and rusted cranes fill the streets. Mirrored north to south.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tools"))
from mapkit import MapKit  # noqa: E402

N = 64
m = MapKit("shattered_towers", "Shattered Towers", size=N, shape="square", floor=["#7b8569", "#838d70"],
           notes="A dead city 500 years on, swallowed by the forest. Hollow tower shells with rows of empty windows, vines, broken floors and trees growing from their tops; the tallest lean over. Ground-floor breaches to walk through, blast holes up high to fly through. A toppled, grown-over skyscraper lies across the middle in three pieces, as a wall, a bridge and the high ground.")


def put(kind, i, y, k, turn=0):
    """Places a block and its mirror if both fit; skips it otherwise."""
    if not m.free(kind, i, y, k, turn):
        return False
    twin = m.mirror(kind, i, y, k, turn)
    if not m.free(*twin) and not m._same_cells(kind, i, y, k, turn, twin):
        return False
    m.place(kind, i, y, k, turn)
    return True


def noise(*v):
    h = 0
    for x in v:
        h = (h * 131 + x * 7919 + 17) % 100003
    return h


def tower(i, k, w, d, height, doors=(), blasts=(), lean=0, crown=True):
    """A hollow, roofless tower over a w x d footprint, `height` layers high, the top broken off
    unevenly. Corners are solid columns, the walls between them rows of window walls (some grown
    over with vines), the ground floor solid vine walls. doors: (side, offset, width) ground
    breaches two layers tall. blasts: (side, offset, width, from_layer, to_layer) holes higher up.
    lean: cells the tower shifts east (+) or west (-) every four layers, so it leans over."""
    def shift(y):
        return (y // 4) * lean

    def opened(side, along, y):
        for s, off, width in doors:
            if s == side and off <= along < off + width and y < 2:
                return True
        for s, off, width, y0, y1 in blasts:
            if s == side and off <= along < off + width and y0 <= y <= y1:
                return True
        return False

    tops = {}
    for a in range(w):
        for c in range(d):
            edge_x = a in (0, w - 1)
            edge_z = c in (0, d - 1)
            if not (edge_x or edge_z):
                continue
            top = height - noise(i, k, a, c) % 3
            tops[(a, c)] = top
            corner = edge_x and edge_z
            side = "n" if c == 0 else "s" if c == d - 1 else "w" if a == 0 else "e"
            along = a if side in ("n", "s") else c
            turn = 0 if side in ("n", "s") else 1
            y = 0
            while y < top:
                x = i + a + shift(y)
                if corner:
                    put("ruin_block", x, y, k + c)
                elif opened(side, along, y):
                    pass
                elif y == 0 and top >= 2 and not opened(side, along, 1) and shift(1) == shift(0):
                    put("ruin_wall", x, 0, k + c, turn)
                    y += 2
                    continue
                else:
                    vines = noise(i, a, c, y) % 100 < 40
                    put("window_wall_vines" if vines else "window_wall", x, y, k + c, turn)
                y += 1
    # Broken floors inside, every third layer, with holes where they fell through.
    for y in range(2, height - 1, 3):
        for a in range(1, w - 1):
            for c in range(1, d - 1):
                if noise(i, k, a, c, y) % 3:
                    put("mossy_floor", i + a + shift(y), y, k + c)
    if crown:
        # Bushes on the broken tops of the corner columns, and a tree growing on the highest floor.
        for (a, c), top in tops.items():
            if a in (0, w - 1) and c in (0, d - 1) and noise(a, c, i) % 2 == 0:
                put("bush", i + a + shift(top), top, k + c)
        floors = [y for y in range(2, height - 1, 3)]
        if floors:
            y = floors[-1] + 1
            put("tree", i + w // 2 + shift(y), y, k + d // 2)
    # Vines hanging down the outside of the corner columns.
    for a, c, di, dk, turn in ((0, 0, 0, -1, 2), (w - 1, 0, 0, -1, 2), (0, d - 1, -1, 0, 3), (w - 1, d - 1, 1, 0, 1)):
        top = tops[(a, c)]
        for y in range(max(1, top - 4), top):
            put("vines", i + a + shift(y) + di, y, k + c + dk, turn)


# Spawns, at the north end of the avenue, with rubble and bushes to hide behind.
m.spawn(30, 1)
for a, kind in ((29, "rubble"), (34, "rubble")):
    put(kind, a, 0, 6)
for a in (30, 31, 32, 33):
    put("half_wall", a, 0, 8)

# The toppled skyscraper, lying east to west across the middle, broken in three and grown over.
# Each piece is 8 m high: a wall between the teams, and high ground for whoever climbs it.
PIECES = ((12, 10), (25, 14), (42, 10))
for start, length in PIECES:
    for a in range(length):
        for c in range(4):
            put("ruin_block", start + a, 0, 30 + c)
            put("ruin_block", start + a, 1, 30 + c)
for i in (31, 32, 21, 42):
    m.stairs(i, 26, 2, rises="south")
for start, length in PIECES:
    for a in range(length):
        c = 30 + noise(start, a) % 2
        r = noise(a, start, 3) % 10
        put("bush" if r < 2 else "fern" if r < 5 else "grass", start + a, 2, c)
for a in (27, 36, 15, 48):
    put("half_wall", a, 2, 31)
put("tree", 13, 2, 32)
put("tree", 50, 2, 32)
put("rubble", 23, 0, 30)
put("rubble", 40, 0, 31)

# The city: a grid of blocks between narrow streets (3 cells, 24 m), the avenue down the middle
# (6 cells). Every block is built up with towers, most of them hollow and breached at street level
# so walkers can cut through; here and there a block has fallen in and become a little wood.
I_LOTS = ((0, 7), (11, 19), (23, 28), (35, 40), (44, 52), (56, 63))
K_LOTS = ((0, 7), (11, 18), (22, 27))
PARKS = {(1, 1), (4, 2)}  # (lot across, lot down): fallen-in blocks, now woods
LEAN = {(0, 2): 1, (5, 1): -1, (1, 0): 1}  # tall towers leaning out over the street


def building(i, k, w, d, height, lean=0):
    doors = []
    for side, length in (("n", w), ("s", w), ("w", d), ("e", d)):
        if length >= 4:
            doors.append((side, length // 2 - 1, 2))
    blasts = []
    if height >= 9:
        y = 4 + noise(i, k, 5) % (height - 7)
        side = "nswe"[noise(i, k) % 4]
        blasts.append((side, 1, 2, y, y + 1))
    tower(i, k, w, d, height, doors=doors, blasts=blasts, lean=lean)


for a, (i0, i1) in enumerate(I_LOTS):
    for c, (k0, k1) in enumerate(K_LOTS):
        if 23 <= i0 <= 35 and c == 0:
            continue  # the spawn end of the avenue stays open
        if (a, c) in PARKS:
            put("big_tree", i0 + 1, 0, k0 + 1)
            put("big_tree", i1 - 2, 0, k1 - 2)
            for n in range(10):
                put("fern" if n % 3 else "bush", i0 + noise(a, c, n) % (i1 - i0 + 1), 0, k0 + noise(c, a, n) % (k1 - k0 + 1))
            continue
        w = i1 - i0 + 1
        d = k1 - k0 + 1
        # Wide blocks hold two towers side by side.
        parts = [(i0, w)] if w < 8 else [(i0, w // 2), (i0 + w // 2, w - w // 2)]
        for n, (x, pw) in enumerate(parts):
            r = noise(a, c, n, 9) % 100
            height = 4 + noise(a, c, n) % 4 if r < 35 else 8 + noise(a, c, n) % 5 if r < 80 else 14 + noise(a, c, n) % 6
            lean = LEAN.get((a, c), 0) if n == 0 and height >= 12 else 0
            building(x, k0, pw, d, height, lean)

# Rusted cranes over the city.
put("crane", 44, 0, 20)
put("crane", 11, 0, 9)

# The streets: trees, dead lamps, ferns, rubble and grass breaking through.
# (kept clear of the towers' side doors, at k 14-15 and 24-25, so nobody gets wedged)
# Lamps stand down the middle of the avenue: against the tower walls, mechs got wedged behind them.
for i, k in ((31, 15), (32, 19), (31, 23)):
    put("dead_lamp", i, 0, k)
for k in (12, 19, 27):
    put("tree", 29, 0, k)
    put("tree", 34, 0, k)
STREETS = [(8, 0, 10, 29), (20, 0, 22, 29), (41, 0, 43, 29), (53, 0, 55, 29), (0, 8, 63, 10), (0, 19, 63, 21), (0, 28, 63, 29), (29, 4, 34, 29)]
for n, area in enumerate(STREETS):
    m.scatter(["grass"], 8, area, seed=20 + n)
    m.scatter(["fern", "fern", "bush"], 5, area, seed=40 + n)
    m.scatter(["tree"], 2, area, seed=60 + n)
    m.scatter(["rubble"], 3, area, seed=80 + n)

m.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "map.json"))
print(m.ascii())
print(len(m.blocks), "blocks")
