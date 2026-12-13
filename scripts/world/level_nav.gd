class_name LevelNav
extends RefCounted
## Where a walker can go on a map built in the map editor, level by level: the floor, the tops of
## blocks and decks, and up and down ramps. The flat grid the canyon maps use sees only the floor,
## so on a map with raised decks computer pilots treated every ramp as a wall and got stuck.
##
## Each 8 m editor cell holds the heights a mech can stand at in it (its "spots"). Neighbouring
## spots are joined when the climb between them is small and nothing stands in the way.

## Headroom the shortest walkers need above a spot (the lion stands 4.8 m tall). A raptor needs
## more: `for_height` gives the plan for a taller mech.
const CLEAR := 5.3
## The most a walker climbs or drops between neighbouring spots (a ramp rises 2 m a cell).
const STEP := 2.2
## The share of a cell a box must cover to carry a walker or to fill the cell.
const COVER := 0.3

var cell: float = 8.0
## The headroom this plan was made for.
var clear: float = CLEAR
var _map: Dictionary = {}
var _taller: Dictionary = {}
var x0: float = 0.0
var z0: float = 0.0
var nx: int = 0
var nz: int = 0
## The spots: their heights and cells, the first spot of each cell (cell_first[c] to
## cell_first[c + 1]), the spots each one joins, and which connected patch each belongs to.
var spot_y := PackedFloat32Array()
var spot_at := PackedVector3Array()
## Which way a spot on a ramp slopes, as a cell step (x, z); zero for a flat spot. A climb or drop
## between neighbours has to run this way: a ramp's sides are walls a mech can't step up.
var spot_axis: Array[Vector2i] = []
## The most two flat neighbours may differ in height and still be walked between.
const FLAT_STEP := 0.4
var spot_cell := PackedInt32Array()
var cell_first := PackedInt32Array()
var links: Array[PackedInt32Array] = []
var patch := PackedInt32Array()
## The spots each spot drops to: down off an edge, one way only. They are used only to reach a patch
## that can't be walked to, so a mech up on a bush or a wall gets down but a deck is left by its ramp.
var drops: Array[PackedInt32Array] = []
## The patches each patch drops to.
var _patch_drops: Dictionary = {}
## How many metres of walking a metre of falling counts as: it goes a little further for a lower drop.
const DROP_COST := 3.0

## Per cell: the solid boxes reaching into it (for walls between neighbours), and the ramps over it.
var _boxes: Array = []
var _ramps: Array = []

const _NEIGHBOURS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]


static func build(map_def: Dictionary, headroom: float = CLEAR) -> LevelNav:
	var nav := LevelNav.new()
	nav.clear = headroom
	nav._map = map_def
	nav._build(map_def)
	return nav


## The plan for a mech `height` metres tall: this one, or one made (once) with more headroom.
func for_height(height: float) -> LevelNav:
	var needed := height + 0.3
	if needed <= clear:
		return self
	var key := snappedf(needed, 0.5)
	if not _taller.has(key):
		_taller[key] = LevelNav.build(_map, key)
	return _taller[key]


func _build(map_def: Dictionary) -> void:
	cell = BlockMap.cell()
	var n := BlockMap.grid_size(map_def)
	nx = n.x
	nz = n.y
	var h := BlockMap.half_extent(map_def)
	x0 = -h.x
	z0 = -h.y
	_boxes.resize(nx * nz)
	_ramps.resize(nx * nz)
	for c in nx * nz:
		_boxes[c] = []
		_ramps[c] = []
	for block: Array in map_def.get("blocks", []):
		var kind := BlockMap.block_def(str(block[0]))
		if kind.is_empty():
			continue
		var xf := BlockMap.block_transform(map_def, block)
		var boxes := BlockMap.part_boxes(map_def, block)
		var parts: Array = kind.get("parts", [])
		for p in mini(parts.size(), boxes.size()):
			var box: AABB = boxes[p]
			var part: Dictionary = parts[p]
			if not BlockMap.is_solid(part):
				continue
			var ramp := str(part.get("shape", "box")) == "wedge"
			for k in range(maxi(0, _cell_z(box.position.z + 0.05)), mini(nz - 1, _cell_z(box.end.z - 0.05)) + 1):
				for i in range(maxi(0, _cell_x(box.position.x + 0.05)), mini(nx - 1, _cell_x(box.end.x - 0.05)) + 1):
					if ramp:
						_ramps[k * nx + i].append([xf, part])
					else:
						_boxes[k * nx + i].append(box)
	# The spots, cell by cell.
	cell_first.resize(nx * nz + 1)
	for k in nz:
		for i in nx:
			var c := k * nx + i
			cell_first[c] = spot_y.size()
			if not BlockMap.cell_inside(map_def, i, k):
				continue
			for spot: Array in _spot_heights(i, k):
				spot_y.append(float(spot[0]))
				spot_axis.append(spot[1])
				spot_cell.append(c)
	cell_first[nx * nz] = spot_y.size()
	spot_at.resize(spot_y.size())
	for s in spot_y.size():
		spot_at[s] = centre(spot_cell[s], spot_y[s])
	# Join neighbouring spots.
	links.resize(spot_y.size())
	for s in spot_y.size():
		links[s] = PackedInt32Array()
	for s in spot_y.size():
		var c := spot_cell[s]
		var here := Vector2i(c % nx, c / nx)
		for d in _NEIGHBOURS:
			var there := here + d
			if there.x < 0 or there.y < 0 or there.x >= nx or there.y >= nz:
				continue
			var t := spot_near(there.y * nx + there.x, spot_y[s], STEP)
			if t < 0 or t < s and links[t].has(s):
				continue
			if d.x != 0 and d.y != 0:
				# No cutting corners: both cells beside the diagonal must be walkable too.
				var side_a := spot_near(here.y * nx + there.x, spot_y[s], STEP)
				var side_b := spot_near(there.y * nx + here.x, spot_y[s], STEP)
				if side_a < 0 or side_b < 0:
					continue
			if absf(spot_y[t] - spot_y[s]) > FLAT_STEP and not (_along(s, d) or _along(t, d)):
				continue  # up or down the side of a ramp, or a ledge
			if _wall_between(s, t):
				continue
			links[s].append(t)
			if not links[t].has(s):
				links[t].append(s)
	_build_patches()
	_build_drops()


func _cell_x(x: float) -> int:
	return int(floor((x - x0) / cell))


func _cell_z(z: float) -> int:
	return int(floor((z - z0) / cell))


## The middle of a cell, at height y.
func centre(c: int, y: float = 0.0) -> Vector3:
	return Vector3(x0 + (float(c % nx) + 0.5) * cell, y, z0 + (float(c / nx) + 0.5) * cell)


func spot_position(s: int) -> Vector3:
	return spot_at[s] if s < spot_at.size() else centre(spot_cell[s], spot_y[s])


## How much of a cell a box covers from above, 0 to 1.
func _cover(c: int, box: AABB) -> float:
	var mid := centre(c)
	var w := maxf(0.0, minf(box.end.x, mid.x + cell * 0.5) - maxf(box.position.x, mid.x - cell * 0.5))
	var d := maxf(0.0, minf(box.end.z, mid.z + cell * 0.5) - maxf(box.position.z, mid.z - cell * 0.5))
	return w * d / (cell * cell)


## The height of a ramp's slope over a point, or -1 if the point is not over it.
static func _ramp_height(ramp: Array, at: Vector3) -> float:
	var xf: Transform3D = ramp[0]
	var part: Dictionary = ramp[1]
	var lo := Vector3(part["min"][0], part["min"][1], part["min"][2])
	var hi := Vector3(part["max"][0], part["max"][1], part["max"][2])
	var local := xf.affine_inverse() * Vector3(at.x, xf.origin.y, at.z)
	if local.x < lo.x - 0.01 or local.x > hi.x + 0.01 or local.z < lo.z - 0.01 or local.z > hi.z + 0.01:
		return -1.0
	# High at its -z end, down to its base at +z.
	var rise := (hi.z - local.z) / maxf(hi.z - lo.z, 0.01)
	return xf.origin.y + lo.y + (hi.y - lo.y) * rise


## Whether a step `d` (in cells) runs along the slope of the ramp spot `s` is on.
func _along(s: int, d: Vector2i) -> bool:
	var axis := spot_axis[s]
	return axis != Vector2i.ZERO and d.x * d.y == 0 and (d == axis or d == -axis)


## The spots a mech can stand at in a cell, lowest first: each [height, slope axis].
func _spot_heights(i: int, k: int) -> Array:
	var c := k * nx + i
	var mid := centre(c)
	var candidates: Array = [[0.0, Vector2i.ZERO]]
	var solid: Array[Vector2] = []  # [bottom, top] of what fills the cell
	for box: AABB in _boxes[c]:
		if _cover(c, box) >= COVER:
			candidates.append([box.end.y, Vector2i.ZERO])
			solid.append(Vector2(box.position.y, box.end.y))
	for ramp: Array in _ramps[c]:
		var top := _ramp_height(ramp, mid)
		if top >= 0.0:
			var slope := (ramp[0] as Transform3D).basis * Vector3(0, 0, 1)
			candidates.append([top, Vector2i(roundi(slope.x), roundi(slope.z))])
			solid.append(Vector2((ramp[0] as Transform3D).origin.y, top))
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var spots: Array = []
	for candidate: Array in candidates:
		var y := float(candidate[0])
		if not spots.is_empty() and y - float(spots[-1][0]) < 0.5:
			continue
		var free := true
		for s in solid:
			if s.y > y + 0.3 and s.x < y + clear:
				free = false
				break
		if free:
			spots.append(candidate)
	return spots


## The spot in a cell nearest height y, no further than `reach` from it (-1 if none).
func spot_near(c: int, y: float, reach: float) -> int:
	var best := -1
	var best_gap := reach
	for s in range(cell_first[c], cell_first[c + 1]):
		var gap := absf(spot_y[s] - y)
		if gap <= best_gap:
			best_gap = gap
			best = s
	return best


## Whether a wall, railing or post stands between two neighbouring spots.
func _wall_between(a: int, b: int) -> bool:
	return not _clear_between(spot_position(a), spot_cell[a], spot_position(b), spot_cell[b])


## Whether nothing solid lies between two points on the ground, in the cells they stand in.
func _clear_between(from: Vector3, from_cell: int, to: Vector3, to_cell: int) -> bool:
	for lift: float in [1.2, 3.0, clear - 0.3]:
		var p := from + Vector3.UP * lift
		var q := to + Vector3.UP * lift
		for c: int in [from_cell, to_cell]:
			for box: AABB in _boxes[c]:
				if box.intersects_segment(p, q) != null:
					return false
	return true


func _build_patches() -> void:
	patch.resize(spot_y.size())
	patch.fill(-1)
	var next := 0
	for s in spot_y.size():
		if patch[s] != -1:
			continue
		patch[s] = next
		var stack := PackedInt32Array([s])
		while not stack.is_empty():
			var here := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			for t in links[here]:
				if patch[t] == -1:
					patch[t] = next
					stack.push_back(t)
		next += 1


func _build_drops() -> void:
	drops.resize(spot_y.size())
	for s in spot_y.size():
		drops[s] = PackedInt32Array()
		if spot_y[s] <= FLAT_STEP:
			continue
		var c := spot_cell[s]
		for d in _NEIGHBOURS:
			var i := c % nx + d.x
			var k := c / nx + d.y
			if d.x != 0 and d.y != 0 or i < 0 or k < 0 or i >= nx or k >= nz:
				continue  # straight off, not over a corner
			# It lands on the highest spot below.
			var t := -1
			for below in range(cell_first[k * nx + i], cell_first[k * nx + i + 1]):
				if spot_y[below] < spot_y[s] - FLAT_STEP:
					t = below
			if t < 0 or patch[t] == patch[s] or not _clear_drop(s, t):
				continue
			drops[s].append(t)
			if not _patch_drops.has(patch[s]):
				_patch_drops[patch[s]] = {}
			_patch_drops[patch[s]][patch[t]] = true


## Whether a mech can walk off spot `s` and fall to spot `t` beside it with nothing in the way.
func _clear_drop(s: int, t: int) -> bool:
	var from := spot_position(s)
	var over := Vector3(spot_at[t].x, from.y, spot_at[t].z)
	if not _clear_between(from, spot_cell[s], over, spot_cell[t]):
		return false
	for box: AABB in _boxes[spot_cell[t]]:
		# A low ledge it can't step over, or something sticking out over the landing.
		if box.intersects_segment(from + Vector3.UP * 0.5, over + Vector3.UP * 0.5) != null \
				or box.intersects_segment(spot_at[t] + Vector3.UP * 0.5, over + Vector3.UP * 0.5) != null:
			return false
	return true


## The patches that can be got to from `from` by dropping down, itself included.
func _patches_below(from: int) -> Dictionary:
	var found := {from: true}
	var queue: Array[int] = [from]
	while not queue.is_empty():
		for next: int in _patch_drops.get(queue.pop_back(), {}):
			if not found.has(next):
				found[next] = true
				queue.append(next)
	return found


## The spot a mech at `at` is standing on (or the nearest one), -1 off the map.
func locate(at: Vector3) -> int:
	var i := clampi(_cell_x(at.x), 0, nx - 1)
	var k := clampi(_cell_z(at.z), 0, nz - 1)
	# Under its feet in its own cell first: the highest spot not above it.
	var best := -1
	for s in range(cell_first[k * nx + i], cell_first[k * nx + i + 1]):
		if spot_y[s] <= at.y + 1.5 and (best < 0 or spot_y[s] > spot_y[best]):
			best = s
	if best >= 0:
		return best
	# Otherwise the nearest spot around it.
	var best_gap := INF
	for radius in range(1, 4):
		for dk in range(-radius, radius + 1):
			for di in range(-radius, radius + 1):
				if maxi(absi(di), absi(dk)) != radius:
					continue
				var ci := i + di
				var ck := k + dk
				if ci < 0 or ck < 0 or ci >= nx or ck >= nz:
					continue
				for s in range(cell_first[ck * nx + ci], cell_first[ck * nx + ci + 1]):
					var gap := spot_position(s).distance_squared_to(at)
					if gap < best_gap:
						best_gap = gap
						best = s
		if best >= 0:
			return best
	return -1


## A route from one place to another as points to walk through (the last nearest the goal), or
## empty if there is none. It drops down off edges only when the goal can't be walked to. A goal that
## can't be got to at all (on a block with no ramp up) is swapped for the nearest spot that can.
func plan(from: Vector3, to: Vector3) -> Array[Vector3]:
	var route: Array[Vector3] = []
	var start := locate(from)
	var goal := locate(to)
	if start < 0 or goal < 0:
		return route
	# Pushed up against a post: its cell joins none of those around it, so start from one that does.
	var way_out := _way_out(from, start, patch[goal]) if links[start].is_empty() else -1
	if way_out >= 0:
		start = way_out
	var dropping := false
	if patch[goal] != patch[start]:
		var reach := _patches_below(patch[start])
		dropping = reach.size() > 1
		if not reach.has(patch[goal]):
			goal = _nearest_in_patches(to, reach)
			if goal < 0:
				return route
	var count := spot_y.size()
	var cost := PackedFloat32Array()
	cost.resize(count)
	cost.fill(INF)
	var came := PackedInt32Array()
	came.resize(count)
	came.fill(-1)
	var goal_at := spot_at[goal]
	cost[start] = 0.0
	var heap_priority := PackedFloat32Array([0.0])
	var heap_spot := PackedInt32Array([start])
	while not heap_priority.is_empty():
		var here := heap_spot[0]
		_pop(heap_priority, heap_spot)
		if here == goal:
			break
		var at := spot_at[here]
		var so_far := cost[here]
		for t in links[here]:
			var t_at := spot_at[t]
			var step := so_far + at.distance_to(t_at)
			if step < cost[t]:
				cost[t] = step
				came[t] = here
				_push(heap_priority, heap_spot, step + t_at.distance_to(goal_at), t)
		if not dropping:
			continue
		for t in drops[here]:
			var t_at := spot_at[t]
			var step := so_far + at.distance_to(t_at) + (at.y - t_at.y) * DROP_COST
			if step < cost[t]:
				cost[t] = step
				came[t] = here
				_push(heap_priority, heap_spot, step + t_at.distance_to(goal_at), t)
	if came[goal] < 0 and goal != start:
		return route
	# The spot it stands on is left out: walking back to its middle first only turns it round.
	var s := goal
	while s != -1 and (s != start or route.is_empty()):
		route.push_front(spot_position(s))
		s = came[s]
	if way_out >= 0 and route[0] != spot_position(way_out):
		route.push_front(spot_position(way_out))
	return route


## The nearest spot beside a cut-off one that a mech at `from` can step to with nothing in between
## (-1 if there is none). Spots on the goal's patch are taken before any others.
func _way_out(from: Vector3, start: int, goal_patch: int) -> int:
	var c := spot_cell[start]
	var best := -1
	var best_gap := INF
	for d in _NEIGHBOURS:
		if d.x != 0 and d.y != 0:
			continue  # straight out, not across a corner
		var i := c % nx + d.x
		var k := c / nx + d.y
		if i < 0 or k < 0 or i >= nx or k >= nz:
			continue
		var s := spot_near(k * nx + i, spot_y[start], FLAT_STEP)
		if s < 0 or links[s].is_empty() or not _clear_between(Vector3(from.x, spot_y[start], from.z), c, spot_position(s), spot_cell[s]):
			continue
		var gap := from.distance_to(spot_position(s)) + (0.0 if patch[s] == goal_patch else 1000.0)
		if gap < best_gap:
			best_gap = gap
			best = s
	return best


func _nearest_in_patches(at: Vector3, which: Dictionary) -> int:
	var best := -1
	var best_gap := INF
	for s in spot_y.size():
		if not which.has(patch[s]):
			continue
		var p := spot_position(s)
		var gap := Vector2(p.x - at.x, p.z - at.z).length_squared() + (p.y - at.y) * (p.y - at.y) * 4.0
		if gap < best_gap:
			best_gap = gap
			best = s
	return best


## Whether a mech can walk straight from `a` to `b` along joined spots (no wall, drop or climb).
func straight(a: Vector3, b: Vector3) -> bool:
	var here := locate(a)
	var there := locate(b)
	if here < 0 or there < 0:
		return false
	if here == there:
		return true
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	var steps := maxi(1, int(ceil(length / (cell * 0.4))))
	var from_y := spot_y[here]
	var to_y := spot_y[there]
	for n in range(1, steps + 1):
		var f := float(n) / float(steps)
		var p := a.lerp(b, f)
		var c := clampi(_cell_z(p.z), 0, nz - 1) * nx + clampi(_cell_x(p.x), 0, nx - 1)
		if c == spot_cell[here]:
			continue
		var next := spot_near(c, lerpf(from_y, to_y, f), STEP)
		if next < 0 or not links[here].has(next):
			return false
		here = next
	return here == there or links[here].has(there)


static func _push(priority: PackedFloat32Array, spot: PackedInt32Array, p: float, s: int) -> void:
	priority.append(p)
	spot.append(s)
	var i := priority.size() - 1
	while i > 0:
		var parent := (i - 1) / 2
		if priority[parent] <= priority[i]:
			break
		var tp := priority[parent]
		priority[parent] = priority[i]
		priority[i] = tp
		var ts := spot[parent]
		spot[parent] = spot[i]
		spot[i] = ts
		i = parent


static func _pop(priority: PackedFloat32Array, spot: PackedInt32Array) -> void:
	var last := priority.size() - 1
	priority[0] = priority[last]
	spot[0] = spot[last]
	priority.resize(last)
	spot.resize(last)
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < last and priority[l] < priority[m]:
			m = l
		if r < last and priority[r] < priority[m]:
			m = r
		if m == i:
			break
		var tp := priority[m]
		priority[m] = priority[i]
		priority[i] = tp
		var ts := spot[m]
		spot[m] = spot[i]
		spot[i] = ts
		i = m
