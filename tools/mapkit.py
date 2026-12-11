"""Builds block maps (the map editor's format) from Python, for the map-builder skill.

A map is a grid of 8 m cells (i across x, k along z) with 4 m layers stacked on it. North is -z
(low k, the top of sketches and of ascii()), south is +z (high k), as in the game, where facing
north means facing -z. East is +x (high i). Blocks come from data/blocks.json; each is placed by the corner of
its footprint: [kind, i, layer, k, turn], turn being quarter turns.

    from mapkit import MapKit
    m = MapKit("foundry", "Foundry", size=64, shape="square")
    m.spawn(30, 2)                      # north spawn pad (mirrored to a south pad)
    m.platform(26, 20, 4, 3, layers=2)  # a raised block 8 m high
    m.stairs(27, 16, 2, rises="south")  # ...with two ramps climbing south onto it
    m.save()                            # data/maps/foundry.json

Placing mirrors by default (north to south, like the editor's M key), so both teams get the same
map. Then run tools/map_check.sh foundry for the game's own checks and the computer pilots' routes.
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = json.load(open(os.path.join(ROOT, "data", "blocks.json")))
KINDS = {b["id"]: b for b in CATALOG["blocks"]}
CELL = float(CATALOG["cell"])     # metres across a cell
LAYER = float(CATALOG["layer"])   # metres up a layer
SIZES = (32, 48, 64, 80, 228)     # the editor's sizes; 16 to 228 are allowed
# The turn that makes a ramp climb each way (its high end is the block's local -z, north).
RISES = {"north": 0, "west": 1, "south": 2, "east": 3}
STEP = {"north": (0, -1), "south": (0, 1), "east": (1, 0), "west": (-1, 0)}


class MapError(ValueError):
    pass


class MapKit:
    def __init__(self, map_id, name, size=48, shape="square", notes="", floor=None):
        if not 16 <= size <= 228:
            raise MapError("size must be 16 to 228 cells")
        if shape not in ("square", "round"):
            raise MapError("shape must be square or round")
        self.id = map_id
        self.name = name
        self.notes = notes
        self.n = size
        self.shape = shape
        self.floor = floor  # optional two checker colours, e.g. ["#7d8a6a", "#84916f"]
        self.blocks = []
        self._taken = {}

    # ------------------------------------------------------------ the grid

    def footprint(self, kind, turn=0):
        """(cells across x, layers, cells along z) of a kind turned `turn` quarter turns."""
        if kind not in KINDS:
            raise MapError("unknown block kind '%s' (see data/blocks.json)" % kind)
        x, y, z = KINDS[kind]["size"]
        return (z, y, x) if turn % 2 == 1 else (x, y, z)

    def inside(self, i, k):
        """Whether cell (i, k) is on the floor (inside the circle on a round map)."""
        if i < 0 or k < 0 or i >= self.n or k >= self.n:
            return False
        if self.shape == "square":
            return True
        half = self.n * CELL * 0.5
        x = -half + (i + 0.5) * CELL
        z = -half + (k + 0.5) * CELL
        return (x * x + z * z) ** 0.5 <= half - CELL * 0.5

    def cells(self, kind, i, layer, k, turn=0):
        fx, fy, fz = self.footprint(kind, turn)
        return [(i + a, layer + b, k + c) for a in range(fx) for b in range(fy) for c in range(fz)]

    def free(self, kind, i, layer, k, turn=0):
        """Whether a block would fit there: on the map and not overlapping another."""
        if layer < 0 or (KINDS[kind].get("spawn") and layer != 0):
            return False
        for c in self.cells(kind, i, layer, k, turn):
            if not self.inside(c[0], c[2]) or c[1] > 40 or c in self._taken:
                return False
        return True

    def mirror(self, kind, i, layer, k, turn=0):
        """The block that mirrors this one north to south, across the middle (as the editor's
        mirror does): k flips, a ramp climbing north climbs south, a north pad becomes a south one."""
        spawn = KINDS[kind].get("spawn")
        if spawn == "north":
            kind = "spawn_south"
        elif spawn == "south":
            kind = "spawn_north"
        turn = (2 - turn) % 4
        fz = self.footprint(kind, turn)[2]
        return [kind, i, layer, self.n - k - fz, turn]

    # ------------------------------------------------------------ placing

    def place(self, kind, i, layer, k, turn=0, mirror=True):
        """Places a block, and its mirror unless mirror=False or it mirrors onto itself."""
        turn %= 4
        if self._already(kind, i, layer, k, turn):
            return self  # already there (the mirror of a block placed before it)
        self._put([kind, i, layer, k, turn])
        if mirror:
            twin = self.mirror(kind, i, layer, k, turn)
            # A block on the middle line mirrors onto itself, and a shape laid across the middle
            # mirrors onto its own blocks: one is enough.
            if not self._same_cells(kind, i, layer, k, turn, twin) and not self._already(*twin):
                self._put(twin)
        return self

    def _already(self, kind, i, layer, k, turn):
        """Whether a block of this kind already fills exactly these cells (turned either way)."""
        cells = self.cells(kind, i, layer, k, turn)
        there = self._taken.get(cells[0])
        return there is not None and there[0] == kind and set(self.cells(*there)) == set(cells)

    def _same_cells(self, kind, i, layer, k, turn, twin):
        """Whether a block and its mirror share any cell."""
        return bool(set(self.cells(kind, i, layer, k, turn)) & set(self.cells(*twin)))

    def _put(self, block):
        kind, i, layer, k, turn = block
        if not self.free(kind, i, layer, k, turn):
            raise MapError("%s does not fit (off the map, overlapping, or a spawn pad off the floor)" % block)
        for c in self.cells(kind, i, layer, k, turn):
            self._taken[c] = block
        self.blocks.append(block)

    def remove(self, i, layer, k):
        """Removes whatever block takes up a cell (not its mirror)."""
        block = self._taken.get((i, layer, k))
        if block is None:
            return False
        for c in self.cells(*block):
            self._taken.pop(c, None)
        self.blocks.remove(block)
        return True

    def at(self, i, layer, k):
        return self._taken.get((i, layer, k))

    # ------------------------------------------------------------ shapes

    def spawn(self, i, k, end="north", mirror=True):
        """A team's spawn pad (3 x 3 cells, on the floor). Mirrored, the other team gets one too."""
        self.place("spawn_" + end, i, 0, k, 0, mirror)
        return self

    def platform(self, i, k, w, d, layers=1, mirror=True):
        """A solid raised block w x d cells, `layers` high (4 m a layer), its top walkable."""
        for a in range(w):
            for c in range(d):
                y = 0
                while y < layers:
                    if layers - y >= 2:
                        self.place("tall_block", i + a, y, k + c, 0, mirror)
                        y += 2
                    else:
                        self.place("cube", i + a, y, k + c, 0, mirror)
                        y += 1
        return self

    def deck(self, i, k, w, d, layer=1, supports=True, mirror=True):
        """A walkable floor w x d cells whose top is `layer` x 4 m up, with open space under it
        (a mech fits under a deck at layer 2 or higher). Supports go under its corners."""
        top = layer - 1
        for a in range(w):
            for c in range(d):
                self.place("deck", i + a, top, k + c, 0, mirror)
        if supports:
            for a, c in {(0, 0), (w - 1, 0), (0, d - 1), (w - 1, d - 1)}:
                for y in range(top):
                    if self.free("support", i + a, y, k + c):
                        self.place("support", i + a, y, k + c, 0, mirror)
        return self

    def ramp(self, i, k, layer=0, rises="north", mirror=True):
        """A ramp (1 x 2 cells, climbing 4 m) from `layer` to the layer above, climbing toward
        `rises` (north, south, east or west). Its high end must meet a walkable top one layer
        up (a platform or deck) and its low end open floor, or walkers can't use it."""
        self.place("ramp", i, layer, k, RISES[rises], mirror)
        return self

    def stairs(self, i, k, layers, rises="north", mirror=True):
        """Ramps climbing `layers` layers in a straight line, each on a block under the next, so
        the top lands `layers` x 4 m up. Returns the cell just past the top (where the landing goes)."""
        step = STEP[rises]
        ci, ck = i, k
        for n in range(layers):
            # the ramp's footprint corner, whichever way it faces
            turn = RISES[rises]
            fx, _, fz = self.footprint("ramp", turn)
            corner_i = ci if step[0] >= 0 else ci - fx + 1
            corner_k = ck if step[1] >= 0 else ck - fz + 1
            for a in range(fx):
                for c in range(fz):
                    for y in range(n):
                        self.place("cube", corner_i + a, y, corner_k + c, 0, mirror)
            self.place("ramp", corner_i, n, corner_k, turn, mirror)
            ci += step[0] * 2
            ck += step[1] * 2
        return (ci, ck)

    def wall_line(self, i, k, length, along="x", kind="wall", layer=0, gap_every=0, mirror=True):
        """A row of wall-type blocks (wall, half_wall, barrier, railing) `length` cells long, with an
        open cell every `gap_every` cells if set."""
        for n in range(length):
            if gap_every and n % gap_every == gap_every - 1:
                continue
            a, c = (n, 0) if along == "x" else (0, n)
            turn = 0 if along == "x" else 1
            self.place(kind, i + a, layer, k + c, turn, mirror)
        return self

    def scatter(self, kinds, count, area, seed=1, layer=0, mirror=True):
        """`count` blocks of the given kinds at random free cells in area (i0, k0, i1, k1)."""
        import random
        rng = random.Random(seed)
        placed = tries = 0
        while placed < count and tries < count * 50:
            tries += 1
            kind = rng.choice(kinds)
            i = rng.randint(area[0], area[2])
            k = rng.randint(area[1], area[3])
            turn = rng.randint(0, 3)
            if not self.free(kind, i, layer, k, turn):
                continue
            twin = self.mirror(kind, i, layer, k, turn)
            if mirror and not self.free(*twin) and not self._same_cells(kind, i, layer, k, turn, twin):
                continue
            self.place(kind, i, layer, k, turn, mirror)
            placed += 1
        return placed

    # ------------------------------------------------------------ saving

    def to_dict(self):
        return {
            "id": self.id,
            "name": self.name,
            "notes": self.notes,
            "format": "blocks",
            "size": [self.n, self.n],
            "shape": self.shape,
            **({"floor": list(self.floor)} if self.floor else {}),
            "blocks": self.blocks,
        }

    def save(self, path=None):
        """Writes data/maps/<id>.json. Spawns and the flight ceiling are filled in by
        tools/map_check.sh <id> --write, which also runs the game's checks."""
        path = path or os.path.join(ROOT, "data", "maps", self.id + ".json")
        with open(path, "w") as f:
            f.write(json.dumps(self.to_dict(), indent="\t") + "\n")
        return path

    @classmethod
    def load(cls, map_id):
        """Opens an existing map (from data/maps) to change it."""
        data = json.load(open(os.path.join(ROOT, "data", "maps", map_id + ".json")))
        m = cls(data["id"], data["name"], int(data["size"][0]), data.get("shape", "square"), data.get("notes", ""), data.get("floor"))
        for block in data["blocks"]:
            m._put(list(block))
        return m

    def ascii(self, layer=None):
        """A text picture of the map from above (north, low k, at the top): the tallest block in
        each cell, or only those on one layer. '.' floor, ' ' off the map, S spawn, / ramp, digits =
        height in layers."""
        rows = []
        for k in range(self.n):
            row = ""
            for i in range(self.n):
                if not self.inside(i, k):
                    row += " "
                    continue
                top = None
                for y in range(41):
                    b = self._taken.get((i, y, k))
                    if b and (layer is None or y == layer):
                        top = (y, b)
                if top is None:
                    row += "."
                elif top[1][0].startswith("spawn"):
                    row += "S"
                elif top[1][0] == "ramp":
                    row += "/"
                else:
                    row += str(min(top[0] + 1, 9))
            rows.append(row)
        return "\n".join(rows)
