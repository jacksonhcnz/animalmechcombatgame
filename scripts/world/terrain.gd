class_name Terrain
extends RefCounted
## Builds a terrain map from its data file (a map with "terrain": true): rolling ground with
## mesas of different heights, each with steep cliffs and one or more ramps up, dry washes cut
## into the ground, a wall rising round the edge and fields of blocky boulders for cover. A map
## can also have a crater (a raised ring of rock with cliff faces), a ring of sand dunes, a town
## of buildings on a grid of streets, tunnels cut through high ground (with a rock roof over
## them) and straight ramps ("slopes"), and its own ground colours. A map can also have a long
## cliff right across it ("cliff"), with switchback ramps zig-zagging up its face ("switchbacks"),
## rivers cut into the ground ("rivers", drawn with water by Water), a round edge and a round
## battle area ("boundary") that is marked off for computer pilots.
##
## Everything comes from the numbers in the data file, so the server and every client build
## the same ground. Heights are worked out at the corners of a grid of square cells (`cell`
## metres) and drawn as flat-coloured triangles: green where the ground is gentle, tan rock in
## layers where it is steep. A cell too steep to walk up, or holding a boulder, is marked as
## raised in the grid so computer pilots plan routes round it.

## Ground steeper than this (rise over run) is a cliff: drawn as rock and blocked for routes.
const CLIFF_SLOPE := 0.8
## Ground above this height counts as high ground and gets the lighter top greens.
const HIGH_GROUND := 14.0
const BOULDER_TANS: Array[String] = ["#9c7a4a", "#8b6c40", "#a8865a"]

## The map's own ground colours ("colors" in its data), while it is being drawn.
static var _style: Dictionary = {}
static var _town_radius := -1.0


## Works out the heights and the blocked cells.
static func rasterize(map_def: Dictionary) -> Canyon.Grid:
	var grid := Canyon.Grid.new()
	grid.cell = float(map_def.get("cell", 8.0))
	var size: Array = map_def["size"]
	var half_x := ceilf(float(size[0]) * 0.5 / grid.cell) * grid.cell
	var half_z := ceilf(float(size[1]) * 0.5 / grid.cell) * grid.cell
	grid.x0 = -half_x
	grid.z0 = -half_z
	grid.nx = int(half_x * 2.0 / grid.cell)
	grid.nz = int(half_z * 2.0 / grid.cell)
	var shape := _Shape.new(map_def, half_x, half_z)
	grid.heights.resize((grid.nx + 1) * (grid.nz + 1))
	for j in grid.nz + 1:
		for i in grid.nx + 1:
			grid.heights[j * (grid.nx + 1) + i] = shape.height(grid.x0 + float(i) * grid.cell, grid.z0 + float(j) * grid.cell)
	# The flyers' floor: clear of the tallest mesa.
	grid.depth = shape.tallest
	grid.raised.resize(grid.nx * grid.nz)
	grid.raised.fill(0)
	for j in grid.nz:
		for i in grid.nx:
			if _cell_slope(grid, i, j) > CLIFF_SLOPE:
				grid.raised[j * grid.nx + i] = 1
	grid.roads = shape.roads
	# A map with narrow ways (switchbacks) can have its pilots look at it in finer blocks.
	var nav: Dictionary = map_def.get("nav", {})
	grid.nav_block = float(nav.get("block", 16.0))
	grid.nav_open_share = float(nav.get("open_share", 1.0))
	for chain: Array in shape.switchback_chains:
		grid.links.append({"points": chain})
	# Outside the battle area is out of bounds: computer pilots plan their routes inside it.
	var boundary := float(map_def.get("boundary", {}).get("radius", 0.0))
	if boundary > 0.0:
		for j in grid.nz:
			for i in grid.nx:
				var centre := Vector2(grid.x0 + (float(i) + 0.5) * grid.cell, grid.z0 + (float(j) + 0.5) * grid.cell)
				if centre.length() > boundary - 10.0:
					grid.raised[j * grid.nx + i] = 1
	_place_boulders(grid, map_def, shape)
	_place_buildings(grid, map_def)
	_roof_tunnels(grid, map_def, shape)
	return grid


## Lays out the town: buildings on lots between a grid of streets (a wide avenue through the
## middle each way, and a street either side), inside the town's circle. The streets are wide
## enough for computer pilots to route along. Each building blocks the cells under it.
static func _place_buildings(grid: Canyon.Grid, map_def: Dictionary) -> void:
	var town: Dictionary = map_def.get("town", {})
	if town.is_empty():
		return
	var radius := float(town["radius"])
	var avenue := float(town.get("avenue", 32.0))
	var street := float(town.get("street", 24.0))
	var at := float(town.get("streets_at", radius * 0.5))
	var heights: Array = town.get("height", [10, 30])
	var fill := float(town.get("fill", 0.88))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(town.get("seed", 1))
	if str(town.get("layout", "grid")) == "scatter":
		_scatter_buildings(grid, town, rng)
		for box in grid.buildings:
			_block_cells(grid, box)
		return
	# The stretches between streets, along each axis.
	var spans: Array[Vector2] = [
		Vector2(-radius, -at - street * 0.5), Vector2(-at + street * 0.5, -avenue * 0.5),
		Vector2(avenue * 0.5, at - street * 0.5), Vector2(at + street * 0.5, radius),
	]
	var alley := float(town.get("alley", 8.0))
	var lots := int(town.get("lots", 2))
	var foot_range: Array = town.get("foot", [0.4, 0.85])
	for sx in spans:
		for sz in spans:
			# Each block is split into lots (lots by lots) with alleys between, split unevenly.
			for lot_x in _uneven_split(sx, lots, alley, rng):
				for lot_z in _uneven_split(sz, lots, alley, rng):
					var lo := Vector2(lot_x.x + 2.0, lot_z.x + 2.0)
					var hi := Vector2(lot_x.y - 2.0, lot_z.y - 2.0)
					if hi.x - lo.x < 6.0 or hi.y - lo.y < 6.0:
						continue
					var inside := true
					for corner in [lo, hi, Vector2(lo.x, hi.y), Vector2(hi.x, lo.y)]:
						if corner.length() > radius - 10.0:
							inside = false
					if not inside or rng.randf() > fill or _on_road(grid, lo, hi):
						continue  # outside the town, an empty lot, or a road runs through
					# A building of its own size somewhere on its lot, so the town is ragged and
					# there are gaps to see (and shoot) through.
					var size := Vector2(hi.x - lo.x, hi.y - lo.y)
					var foot := Vector2(maxf(6.0, size.x * rng.randf_range(foot_range[0], foot_range[1])), maxf(6.0, size.y * rng.randf_range(foot_range[0], foot_range[1])))
					foot = foot.min(size)
					lo += Vector2(rng.randf_range(0.0, size.x - foot.x), rng.randf_range(0.0, size.y - foot.y))
					hi = lo + foot
					# Mostly low buildings with the odd tall tower.
					var tall := lerpf(float(heights[0]), float(heights[1]), pow(rng.randf(), 1.7))
					var ground := grid.height_at((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5)
					grid.buildings.append(AABB(Vector3(lo.x, ground - 1.0, lo.y), Vector3(hi.x - lo.x, tall + 1.0, hi.y - lo.y)))
					# Now and then a smaller block on top, so the skyline is not all flat roofs.
					if rng.randf() < 0.35:
						var inset := Vector2(hi.x - lo.x, hi.y - lo.y) * 0.25
						grid.buildings.append(AABB(Vector3(lo.x + inset.x, ground + tall - 0.5, lo.y + inset.y), Vector3(hi.x - lo.x - inset.x * 2.0, rng.randf_range(4.0, 10.0), hi.y - lo.y - inset.y * 2.0)))
	for box in grid.buildings:
		_block_cells(grid, box)


## A town with no street grid: buildings of random sizes dropped at random spots in the circle,
## each at least `gap` metres from the next (wide enough for any mech and for computer pilots'
## route planning), so the ways through wind between them and none runs straight across. The
## middle (`square` metres across) and the roads are kept clear.
static func _scatter_buildings(grid: Canyon.Grid, town: Dictionary, rng: RandomNumberGenerator) -> void:
	var radius := float(town["radius"])
	var gap := float(town.get("gap", 24.0))
	var square := float(town.get("square", 50.0)) * 0.5
	var sizes: Array = town.get("size", [10, 36])
	var heights: Array = town.get("height", [10, 30])
	var placed: Array[Rect2] = []
	for attempt in int(town.get("tries", 8000)):
		var foot := Vector2(rng.randf_range(float(sizes[0]), float(sizes[1])), rng.randf_range(float(sizes[0]), float(sizes[1])))
		var centre := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * radius
		# Packed towns mostly try spots right next to a building already placed, a street's
		# width away on a random side, which fills the gaps random spots would leave.
		if not placed.is_empty() and rng.randf() < float(town.get("pack", 0.0)):
			var near: Rect2 = placed[rng.randi() % placed.size()]
			var side := rng.randi() % 4
			var street := gap * rng.randf_range(1.0, 1.15)
			if side < 2:
				var x := near.end.x + street + foot.x * 0.5 if side == 0 else near.position.x - street - foot.x * 0.5
				centre = Vector2(x, rng.randf_range(near.position.y - foot.y * 0.5, near.end.y + foot.y * 0.5))
			else:
				var y := near.end.y + street + foot.y * 0.5 if side == 2 else near.position.y - street - foot.y * 0.5
				centre = Vector2(rng.randf_range(near.position.x - foot.x * 0.5, near.end.x + foot.x * 0.5), y)
		var rect := Rect2(centre - foot * 0.5, foot)
		var corners := [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]
		var fits := true
		for corner: Vector2 in corners:
			if corner.length() > radius - 10.0:
				fits = false
		if not fits or rect.grow(4.0).intersects(Rect2(-square, -square, square * 2.0, square * 2.0)):
			continue
		if _on_road(grid, rect.grow(gap * 0.5).position, rect.grow(gap * 0.5).end):
			continue
		var on_lane := false
		for lane: Array in town.get("lanes", []):
			var line: Array[Vector2] = []
			for point: Array in lane:
				line.append(Vector2(float(point[0]), float(point[1])))
			# Kept clear a lane's width, plus a map cell either side (buildings block whole cells).
			if _rect_to_line(rect, line) < float(town.get("lane_width", 24.0)) * 0.5 + 8.0:
				on_lane = true
				break
		if on_lane:
			continue
		for other in placed:
			if rect.grow(gap * 0.5 - 0.01).intersects(other.grow(gap * 0.5 - 0.01)):
				fits = false
				break
		if not fits:
			continue
		placed.append(rect)
		var ground := grid.height_at(centre.x, centre.y)
		# Each spot holds a terrace of `split` buildings joined wall to wall along its long side,
		# each with its own height, so the town is packed without closing the streets.
		var split: Array = town.get("split", [1, 1])
		var along_x := foot.x >= foot.y
		var length := foot.x if along_x else foot.y
		var count := clampi(rng.randi_range(int(split[0]), int(split[1])), 1, maxi(1, floori(length / 4.0)))
		var cuts := _terrace_cuts(length, count, rng)
		# And `rows` deep: terraces built back to back across the short side.
		var rows_range: Array = town.get("rows", [1, 1])
		var depth := foot.y if along_x else foot.x
		var rows := clampi(rng.randi_range(int(rows_range[0]), int(rows_range[1])), 1, maxi(1, floori(depth / 4.0)))
		var row_cuts := _terrace_cuts(depth, rows, rng)
		for r in rows:
			for k in count:
				var a := Vector2(cuts[k], row_cuts[r]) if along_x else Vector2(row_cuts[r], cuts[k])
				var b := Vector2(cuts[k + 1], row_cuts[r + 1]) if along_x else Vector2(row_cuts[r + 1], cuts[k + 1])
				var part := Rect2(rect.position + a, b - a)
				# Mostly low buildings with the odd tall tower.
				var tall := lerpf(float(heights[0]), float(heights[1]), pow(rng.randf(), 1.7))
				grid.buildings.append(AABB(Vector3(part.position.x, ground - 1.0, part.position.y), Vector3(part.size.x, tall + 1.0, part.size.y)))
				if rng.randf() < 0.35:
					var inset := part.size * 0.25
					grid.buildings.append(AABB(Vector3(part.position.x + inset.x, ground + tall - 0.5, part.position.y + inset.y), Vector3(part.size.x - inset.x * 2.0, rng.randf_range(4.0, 10.0), part.size.y - inset.y * 2.0)))


## Where to cut a stretch `length` long into `count` slightly uneven pieces (0 and length included).
static func _terrace_cuts(length: float, count: int, rng: RandomNumberGenerator) -> Array[float]:
	var cuts: Array[float] = [0.0]
	for k in range(1, count):
		cuts.append(length * (float(k) + rng.randf_range(-0.25, 0.25)) / count)
	cuts.append(length)
	return cuts


## How far a rectangle is from a line through `points` (0 if the line crosses it).
static func _rect_to_line(rect: Rect2, points: Array[Vector2]) -> float:
	var corners: Array[Vector2] = [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var best := INF
	for k in points.size() - 1:
		var a := points[k]
		var b := points[k + 1]
		if rect.has_point(a) or rect.has_point(b):
			return 0.0
		for c in 4:
			var e0 := corners[c]
			var e1 := corners[(c + 1) % 4]
			if Geometry2D.segment_intersects_segment(a, b, e0, e1) != null:
				return 0.0
			best = minf(best, e0.distance_to(Geometry2D.get_closest_point_to_segment(e0, a, b)))
		for end in [a, b]:
			for c in 4:
				best = minf(best, end.distance_to(Geometry2D.get_closest_point_to_segment(end, corners[c], corners[(c + 1) % 4])))
	return best


## Splits the stretch from span.x to span.y into `count` uneven pieces with `gap` between them.
static func _uneven_split(span: Vector2, count: int, gap: float, rng: RandomNumberGenerator) -> Array[Vector2]:
	var cuts: Array[float] = [span.x]
	for k in range(1, count):
		cuts.append(lerpf(span.x, span.y, (float(k) + rng.randf_range(-0.3, 0.3)) / count))
	cuts.append(span.y)
	var pieces: Array[Vector2] = []
	for k in count:
		pieces.append(Vector2(cuts[k] + (gap * 0.5 if k > 0 else 0.0), cuts[k + 1] - (gap * 0.5 if k < count - 1 else 0.0)))
	return pieces


## Whether a road (with a little room either side) crosses the rectangle from `lo` to `hi`.
static func _on_road(grid: Canyon.Grid, lo: Vector2, hi: Vector2) -> bool:
	var centre := (lo + hi) * 0.5
	var half := (hi - lo).length() * 0.5
	for rd: Dictionary in grid.roads:
		if _Shape._distance_to_line(centre, rd["points"]) < half + float(rd["width"]) * 0.5 + 4.0:
			return true
	return false


static func _block_cells(grid: Canyon.Grid, box: AABB) -> void:
	var i0 := int(floor((box.position.x - grid.x0) / grid.cell))
	var i1 := int(floor((box.end.x - grid.x0) / grid.cell))
	var j0 := int(floor((box.position.z - grid.z0) / grid.cell))
	var j1 := int(floor((box.end.z - grid.z0) / grid.cell))
	for j in range(maxi(0, j0), mini(grid.nz - 1, j1) + 1):
		for i in range(maxi(0, i0), mini(grid.nx - 1, i1) + 1):
			grid.raised[j * grid.nx + i] = 1


## Roofs each tunnel with slices of rock from its headroom up to where the ground would be
## without the tunnel, so the high ground above stays whole and can be walked over.
static func _roof_tunnels(grid: Canyon.Grid, map_def: Dictionary, shape: _Shape) -> void:
	for tunnel: Dictionary in shape.tunnels:
		var from: Vector2 = tunnel["from"]
		var to: Vector2 = tunnel["to"]
		var along := to - from
		var dir := along.normalized()
		var side := Vector2(-dir.y, dir.x)
		var floor_y: float = tunnel["floor"]
		var underside := floor_y + float(tunnel["clearance"])
		# Wide enough to cover the cut's steep walls as well, out to a cell beyond.
		var span := float(tunnel["width"]) + grid.cell * 2.5
		var step := 4.0
		var yaw := atan2(dir.x, dir.y)
		var s := 0.0
		while s <= along.length():
			var p := from + dir * s
			var top := shape.natural(p.x, p.y)
			for k in [-0.5, 0.5]:
				var q: Vector2 = p + side * span * k
				top = maxf(top, shape.natural(q.x, q.y))
			if top > underside + 1.0:
				var size := Vector3(span, top - underside, step + 0.3)
				var centre := Vector3(p.x, underside + size.y * 0.5, p.y)
				grid.roofs.append([Transform3D(Basis(Vector3.UP, yaw), centre), size])
			s += step


## The steepest rise over run across one cell.
static func _cell_slope(grid: Canyon.Grid, i: int, j: int) -> float:
	var a := grid.corner(i, j)
	var b := grid.corner(i + 1, j)
	var c := grid.corner(i, j + 1)
	var d := grid.corner(i + 1, j + 1)
	var rise := maxf(maxf(absf(a - b), absf(c - d)), maxf(maxf(absf(a - c), absf(b - d)), maxf(absf(a - d), absf(b - c)) / sqrt(2.0)))
	return rise / grid.cell


## Picks boulder spots: a fixed scatter (the same every time for the same seed) on low, gentle
## ground, gathered into fields. Each boulder blocks the cells under it.
static func _place_boulders(grid: Canyon.Grid, map_def: Dictionary, shape: _Shape = null) -> void:
	var spec: Dictionary = map_def.get("boulders", {})
	var count := int(spec.get("count", 0))
	if count <= 0:
		return
	var sizes: Array = spec.get("size", [4, 10])
	var max_height := float(spec.get("max_height", 12.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec.get("seed", 1))
	var keep_clear: Array[Vector2] = []
	for zone: Dictionary in map_def.get("spawns", {}).values():
		for point: Array in zone.get("points", []):
			keep_clear.append(Vector2(float(point[0]), float(point[1])))
	var field_seed := float(int(spec.get("seed", 1)) % 1000)
	var tries := 0
	while grid.boulders.size() < count and tries < count * 200:
		tries += 1
		var x := rng.randf_range(grid.x0 + 60.0, -grid.x0 - 60.0)
		var z := rng.randf_range(grid.z0 + 60.0, -grid.z0 - 60.0)
		var size := rng.randf_range(float(sizes[0]), float(sizes[1]))
		var tall := size * rng.randf_range(0.6, 1.2)
		var turn := rng.randi() % 4
		# Boulders gather in fields rather than spreading evenly.
		if _Shape.value_noise(x / 110.0 + field_seed, z / 110.0) < 0.5:
			continue
		var ground := grid.height_at(x, z)
		if ground > max_height or grid.blocked_at(x, z):
			continue
		var near_spawn := false
		for spot in keep_clear:
			if spot.distance_to(Vector2(x, z)) < 40.0:
				near_spawn = true
		if near_spawn:
			continue
		# Never on a ramp or in a river, where a boulder would block the way.
		if shape != null and shape.keeps_clear(Vector2(x, z), size + 8.0):
			continue
		var footprint := Vector2(size, size * (0.7 if turn % 2 == 0 else 1.3))
		# Sit the boulder on the lowest corner of its footprint, so no edge floats.
		var low := ground
		for dx in [-0.5, 0.5]:
			for dz in [-0.5, 0.5]:
				low = minf(low, grid.height_at(x + dx * footprint.x, z + dz * footprint.y))
		grid.boulders.append(AABB(Vector3(x - footprint.x * 0.5, low - 1.0, z - footprint.y * 0.5), Vector3(footprint.x, tall + (ground - low) + 1.0, footprint.y)))
		# A smaller block leaning on some boulders, so a field reads as rubble, not a grid of crates.
		if rng.randf() < 0.45:
			var small := size * 0.5
			var side := Vector3(footprint.x * 0.5, 0.0, 0.0) if rng.randf() < 0.5 else Vector3(0.0, 0.0, footprint.y * 0.5)
			var at := Vector3(x, low - 1.0, z) + side
			grid.boulders.append(AABB(at - Vector3(small * 0.5, 0.0, small * 0.5), Vector3(small, small * 0.8 + (ground - low) + 1.0, small)))
	for box in grid.boulders:
		_block_cells(grid, box)


## Builds the drawn ground, the boulders and a static body to stand on.
static func build(parent: Node3D, map_def: Dictionary) -> Canyon.Grid:
	var grid := Canyon.grid_for(map_def)
	_style = map_def.get("colors", {})
	_town_radius = float(map_def.get("town", {}).get("radius", -1.0))
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var faces := PackedVector3Array()
	for j in grid.nz:
		for i in grid.nx:
			var p00 := _point(grid, i, j)
			var p10 := _point(grid, i + 1, j)
			var p01 := _point(grid, i, j + 1)
			var p11 := _point(grid, i + 1, j + 1)
			# Alternate the diagonal so long slopes do not show stripes.
			if (i + j) % 2 == 0:
				_triangle(positions, normals, colors, faces, p00, p11, p10, i, j)
				_triangle(positions, normals, colors, faces, p00, p01, p11, i, j)
			else:
				_triangle(positions, normals, colors, faces, p00, p01, p10, i, j)
				_triangle(positions, normals, colors, faces, p10, p01, p11, i, j)
	if Surface.enabled():
		_smooth_ground(positions, normals, colors)
	for k in grid.boulders.size():
		_boulder(positions, normals, colors, faces, grid.boulders[k], Color(BOULDER_TANS[k % BOULDER_TANS.size()]), k)
	var building_tones: Array = _style.get("buildings", ["#b9b6ae", "#c4c0b6", "#a9a69f"])
	for k in grid.buildings.size():
		_box(positions, normals, colors, faces, grid.buildings[k], Color(building_tones[(k * 7) % building_tones.size()]))
	_draw_roads(grid, positions, normals, colors)
	var map_shape := _Shape.new(map_def, grid.half_x(), grid.half_z())
	if map_shape.flat_beyond:
		_draw_beyond(grid, map_shape, positions, normals, colors)
	var rock_tones: Array = _style.get("rock", Canyon.ROCK_TANS)
	for k in grid.roofs.size():
		var roof: Array = grid.roofs[k]
		_turned_box(positions, normals, colors, faces, roof[0], roof[1], Color(rock_tones[k % rock_tones.size()]))

	var body := StaticBody3D.new()
	body.name = "Canyon"
	body.collision_layer = Mech.LAYER_WORLD
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(faces)
	shape.shape = concave
	body.add_child(shape)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh_data := ArrayMesh.new()
	mesh_data.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mesh := MeshInstance3D.new()
	mesh.mesh = mesh_data
	mesh.material_override = Surface.material(Surface.GROUND)
	body.add_child(mesh)
	parent.add_child(body)
	# Rivers, a waterfall and its pool, if the map has them.
	if map_def.has("rivers") or map_def.has("waterfall"):
		Water.build(parent, grid, map_def, func(x: float) -> float: return map_shape.cliff_lip_z(x) if not map_shape.cliff.is_empty() else 0.0,
			func(p: Vector2) -> float: return map_shape.edge_fade(p) if absf(p.x) < grid.half_x() and absf(p.y) < grid.half_z() else 0.0,
			func(p: Vector2) -> float: return map_shape.cliff_height(p))
	var boundary: Dictionary = map_def.get("boundary", {})
	if boundary.has("trees"):
		_build_tree_ring(parent, grid, map_shape, float(boundary["radius"]), boundary["trees"])
	# Grass, stones, rubble, building detail, woods beyond and clouds: drawn only.
	var beyond_height := func(p: Vector2) -> float:
		if map_shape.cliff.is_empty():
			return 0.0
		var line_z := float(map_shape.cliff["z"])
		var run := float(map_shape.cliff["run"])
		if absf(p.y - line_z) < run * 0.5 + 6.0:
			return -1.0
		return float(map_shape.cliff["height"]) if (p.y < line_z) == bool(map_shape.cliff["north"]) else 0.0
	Decor.build_terrain(parent, grid, map_def, map_shape.flat_beyond, beyond_height, func(p: Vector2) -> bool: return map_shape.keeps_clear(p, 2.0))
	return grid


## A ring of pine trees along the battle area's boundary, to show where it is. Drawn only: mechs
## and shots pass straight through them. None on the cliff face, a ramp or a river.
static func _build_tree_ring(parent: Node3D, grid: Canyon.Grid, shape: _Shape, radius: float, trees: Dictionary) -> void:
	var spacing := float(trees.get("spacing", 16.0))
	var low := float(trees.get("min_height", 12.0))
	var high := float(trees.get("max_height", 20.0))
	var greens: Array = trees.get("colors", ["#2f6b34", "#3a7d3c", "#28592c"])
	var rng := RandomNumberGenerator.new()
	rng.seed = int(trees.get("seed", 17))
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var count := int(TAU * radius / spacing)
	for k in count:
		var angle := TAU * (float(k) + rng.randf_range(-0.3, 0.3)) / float(count)
		var r := radius + rng.randf_range(-3.0, 3.0)
		var p := Vector2(cos(angle), sin(angle)) * r
		if absf(p.x) > grid.half_x() - 4.0 or absf(p.y) > grid.half_z() - 4.0:
			continue
		if shape.keeps_clear(p, 6.0):
			continue
		# Not on the cliff face: the ground must be fairly level under the tree.
		var ground := grid.height_at(p.x, p.y)
		var steep := 0.0
		for d: Vector2 in [Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
			steep = maxf(steep, absf(grid.height_at(p.x + d.x, p.y + d.y) - ground))
		if steep > 3.0:
			continue
		var tall := rng.randf_range(low, high)
		var green := Color(greens[rng.randi() % greens.size()])
		_pine(positions, normals, colors, Vector3(p.x, ground - 0.5, p.y), tall, rng.randf() * TAU, green)
	if positions.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh_data := ArrayMesh.new()
	mesh_data.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mesh := MeshInstance3D.new()
	mesh.name = "BoundaryTrees"
	mesh.mesh = mesh_data
	mesh.material_override = Surface.material(Surface.PLANT, true)
	parent.add_child(mesh)


## One low-poly pine: a six-sided trunk and three stacked cones of needles, `tall` metres high.
static func _pine(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, base: Vector3, tall: float, turn: float, green: Color) -> void:
	var sides := 6
	var trunk_r := tall * 0.045
	var trunk_top := tall * 0.3
	var bark := Color("#5b3f26")
	for s in sides:
		var a0 := turn + TAU * s / sides
		var a1 := turn + TAU * (s + 1) / sides
		var b0 := base + Vector3(cos(a0), 0.0, sin(a0)) * trunk_r
		var b1 := base + Vector3(cos(a1), 0.0, sin(a1)) * trunk_r
		var t0 := b0 + Vector3(0.0, trunk_top, 0.0)
		var t1 := b1 + Vector3(0.0, trunk_top, 0.0)
		_tree_triangle(positions, normals, colors, b0, t0, b1, bark, (b0 + b1) * 0.5 - base)
		_tree_triangle(positions, normals, colors, b1, t0, t1, bark, (b0 + b1) * 0.5 - base)
	# Three tiers, each narrower and higher, overlapping like a fir.
	var tiers := [[0.22, 0.62, 0.30], [0.45, 0.85, 0.23], [0.66, 1.0, 0.15]]
	for t in tiers.size():
		var tier: Array = tiers[t]
		var y0 := base.y + tall * float(tier[0])
		var apex := Vector3(base.x, base.y + tall * float(tier[1]), base.z)
		var r := tall * float(tier[2])
		var tone := green.lightened(0.06 * t)
		for s in sides:
			var a0 := turn + 0.5 * t + TAU * s / sides
			var a1 := turn + 0.5 * t + TAU * (s + 1) / sides
			var e0 := Vector3(base.x + cos(a0) * r, y0, base.z + sin(a0) * r)
			var e1 := Vector3(base.x + cos(a1) * r, y0, base.z + sin(a1) * r)
			_tree_triangle(positions, normals, colors, e0, apex, e1, tone, Vector3((e0 + e1).x * 0.5 - base.x, r * 0.3, (e0 + e1).z * 0.5 - base.z))
			# The underside, so the tier does not look hollow from below.
			_tree_triangle(positions, normals, colors, e0, e1, Vector3(base.x, y0, base.z), tone.darkened(0.35), Vector3.DOWN)


## A flat-shaded triangle, its normal turned to face `out` (away from the tree's middle, or down).
static func _tree_triangle(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, a: Vector3, b: Vector3, c: Vector3, color: Color, out := Vector3.ZERO) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(out) < 0.0:
		normal = -normal
	positions.append_array([a, b, c])
	normals.append_array([normal, normal, normal])
	colors.append_array([color, color, color])


## How far the land beyond a "flat" map's sides is drawn.
const BEYOND := 2900.0
const BEYOND_TILE := 100.0


## The land beyond the map's sides, carrying on flat to the horizon in big patchwork squares (drawn
## only: the map's invisible walls keep everything in). A cliff across the map runs on out to the
## horizon at the same height.
static func _draw_beyond(grid: Canyon.Grid, shape: _Shape, positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray) -> void:
	var hx := grid.half_x()
	var hz := grid.half_z()
	var low_tones: Array = _style.get("floor", Canyon.FLOOR_GREENS)
	var high_tones: Array = _style.get("high", Canyon.TOP_GREENS)
	var rock: Array = _style.get("rock", Canyon.ROCK_TANS)
	var cliff := not shape.cliff.is_empty()
	var tall: float = float(shape.cliff["height"]) if cliff else 0.0
	var line_z: float = float(shape.cliff["z"]) if cliff else 0.0
	var run: float = float(shape.cliff["run"]) if cliff else 0.0
	var north_high: bool = bool(shape.cliff["north"]) if cliff else true
	var count := int(ceil(BEYOND / BEYOND_TILE))
	for j in range(-count, count):
		for i in range(-count, count):
			var x0 := float(i) * BEYOND_TILE
			var z0 := float(j) * BEYOND_TILE
			var x1 := x0 + BEYOND_TILE
			var z1 := z0 + BEYOND_TILE
			# Skip what the map itself covers; trim squares that straddle its sides.
			if x0 >= -hx and x1 <= hx and z0 >= -hz and z1 <= hz:
				continue
			var pieces: Array = [[x0, z0, x1, z1]]
			if x1 > -hx and x0 < hx and z1 > -hz and z0 < hz:
				pieces = _outside_pieces(x0, z0, x1, z1, hx, hz)
			for piece: Array in pieces:
				# Split by the cliff into high and low parts, with its face between.
				var a: float = piece[1]
				var b: float = piece[3]
				var cuts: Array = [[a, b]]
				if cliff and a < line_z + run * 0.5 and b > line_z - run * 0.5:
					cuts = [[a, line_z - run * 0.5], [line_z + run * 0.5, b]]
					_beyond_face(positions, normals, colors, piece[0], piece[2], line_z, run, tall, north_high, Color(rock[posmod(i + j, rock.size())]))
				for cut: Array in cuts:
					if cut[1] <= cut[0]:
						continue
					var mid := (float(cut[0]) + float(cut[1])) * 0.5
					var high := cliff and ((mid < line_z) == north_high)
					var y := tall if high else 0.0
					var tones: Array = high_tones if high else low_tones
					var colour := Color(tones[posmod(i * 3 + j * 5, tones.size())] if tones.size() > 0 else "#7aa35a")
					var p00 := Vector3(piece[0], y, cut[0])
					var p10 := Vector3(piece[2], y, cut[0])
					var p01 := Vector3(piece[0], y, cut[1])
					var p11 := Vector3(piece[2], y, cut[1])
					_emit(positions, normals, colors, p00, p01, p11, Vector3.UP, colour)
					_emit(positions, normals, colors, p00, p11, p10, Vector3.UP, colour)


## The parts of a square that lie outside the map's rectangle.
static func _outside_pieces(x0: float, z0: float, x1: float, z1: float, hx: float, hz: float) -> Array:
	var out: Array = []
	if z0 < -hz:
		out.append([x0, z0, x1, -hz])
	if z1 > hz:
		out.append([x0, hz, x1, z1])
	var top := maxf(z0, -hz)
	var bottom := minf(z1, hz)
	if x0 < -hx:
		out.append([x0, top, -hx, bottom])
	if x1 > hx:
		out.append([hx, top, x1, bottom])
	return out


## The cliff's face carried on beyond the map: a slope `run` metres across from the high ground
## down to the low.
static func _beyond_face(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, x0: float, x1: float, line_z: float, run: float, tall: float, north_high: bool, colour: Color) -> void:
	var top_z := line_z - run * 0.5 if north_high else line_z + run * 0.5
	var foot_z := line_z + run * 0.5 if north_high else line_z - run * 0.5
	var a := Vector3(x0, tall, top_z)
	var b := Vector3(x1, tall, top_z)
	var c := Vector3(x0, 0.0, foot_z)
	var d := Vector3(x1, 0.0, foot_z)
	var normal := (b - a).cross(c - a).normalized()
	if normal.y < 0.0:
		normal = -normal
	_emit(positions, normals, colors, a, c, d, normal, colour)
	_emit(positions, normals, colors, a, d, b, normal, colour)


## Draws each road as a strip of tarmac laid just above the ground, following it up and down,
## with a dashed line down the middle. It is only drawn: the ground underneath is what is walked on.
static func _draw_roads(grid: Canyon.Grid, positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray) -> void:
	var tarmac := Color(_style.get("road", "#45433f"))
	var paint := Color(_style.get("road_line", "#e8dcb0"))
	for rd: Dictionary in grid.roads:
		var points: Array[Vector2] = rd["points"]
		var half := float(rd["width"]) * 0.5
		var walked := 0.0
		for k in points.size() - 1:
			var a := points[k]
			var b := points[k + 1]
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x)
			var length := a.distance_to(b)
			var step := 4.0
			var s := 0.0
			while s < length:
				var s2 := minf(s + step, length)
				var p0 := a + dir * s
				var p1 := a + dir * s2
				_road_quad(grid, positions, normals, colors, p0 - side * half, p0 + side * half, p1 + side * half, p1 - side * half, 0.15, tarmac)
				# The centre line: 5 m dashes with 5 m gaps.
				if fmod(walked + s, 10.0) < 5.0:
					_road_quad(grid, positions, normals, colors, p0 - side * 0.35, p0 + side * 0.35, p1 + side * 0.35, p1 - side * 0.35, 0.2, paint)
				s = s2
			walked += length


static func _road_quad(grid: Canyon.Grid, positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, a: Vector2, b: Vector2, c: Vector2, d: Vector2, lift: float, color: Color) -> void:
	var corners: Array[Vector3] = []
	for q in [a, b, c, d]:
		corners.append(Vector3(q.x, grid.height_at(q.x, q.y) + lift, q.y))
	var normal := (corners[1] - corners[0]).cross(corners[3] - corners[0]).normalized()
	if normal.y < 0.0:
		normal = -normal
	_emit(positions, normals, colors, corners[0], corners[1], corners[2], normal, color)
	_emit(positions, normals, colors, corners[0], corners[2], corners[3], normal, color)


## A flat-coloured box turned about the vertical (a slice of tunnel roof), with its underside too.
static func _turned_box(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, faces: PackedVector3Array, place: Transform3D, size: Vector3, color: Color) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for corner in [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
			Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]:
		c.append(place * corner)
	var b := place.basis
	var sides := [
		[[4, 5, 6, 7], b.y, 0.0], [[0, 3, 2, 1], -b.y, 0.45],
		[[0, 4, 7, 3], -b.x, 0.12], [[1, 2, 6, 5], b.x, 0.12],
		[[0, 1, 5, 4], -b.z, 0.2], [[3, 7, 6, 2], b.z, 0.06],
	]
	for side: Array in sides:
		var k: Array = side[0]
		var normal: Vector3 = side[1]
		var shade := color.darkened(float(side[2]))
		_emit(positions, normals, colors, c[k[0]], c[k[1]], c[k[2]], normal, shade)
		_emit(positions, normals, colors, c[k[0]], c[k[2]], c[k[3]], normal, shade)
		faces.append_array(PackedVector3Array([c[k[0]], c[k[1]], c[k[2]], c[k[0]], c[k[2]], c[k[3]]]))


static func _point(grid: Canyon.Grid, i: int, j: int) -> Vector3:
	return Vector3(grid.x0 + float(i) * grid.cell, grid.corner(i, j), grid.z0 + float(j) * grid.cell)


## One flat-coloured ground triangle.
static func _triangle(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, i: int, j: int) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.y < 0.0:
		normal = -normal
	var color := _ground_color((a + b + c) / 3.0, normal, i, j)
	_emit(positions, normals, colors, a, b, c, normal, color)
	faces.append_array(PackedVector3Array([a, b, c]))


## Rolls the open ground smoothly instead of in facets: each corner shared by gentle (not rock)
## triangles takes the average of their normals and colours, so light and colour flow across the
## ground. Rock faces keep their facets, and where gentle ground meets rock the rock's edge stays sharp.
static func _smooth_ground(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray) -> void:
	var normal_sum := {}
	var color_sum := {}
	var count := {}
	for v in positions.size():
		if is_rock_face(normals[v]):
			continue
		var key := Vector3i(roundi(positions[v].x * 10.0), roundi(positions[v].y * 10.0), roundi(positions[v].z * 10.0))
		normal_sum[key] = normal_sum.get(key, Vector3.ZERO) + normals[v]
		var c: Color = color_sum.get(key, Color(0, 0, 0, 0))
		color_sum[key] = Color(c.r + colors[v].r, c.g + colors[v].g, c.b + colors[v].b, c.a + colors[v].a)
		count[key] = int(count.get(key, 0)) + 1
	for v in positions.size():
		if is_rock_face(normals[v]):
			continue
		var key := Vector3i(roundi(positions[v].x * 10.0), roundi(positions[v].y * 10.0), roundi(positions[v].z * 10.0))
		var n := float(count[key])
		normals[v] = (normal_sum[key] as Vector3).normalized()
		var c: Color = color_sum[key]
		colors[v] = Color(c.r / n, c.g / n, c.b / n, c.a / n)


## Whether ground facing along `normal` is drawn as a rock face.
static func is_rock_face(normal: Vector3) -> bool:
	return normal.y < 1.0 / sqrt(1.0 + CLIFF_SLOPE * CLIFF_SLOPE) + 0.08


## Whether a point lies in the town (drawn in the town's ground tones).
static func in_town(p: Vector2) -> bool:
	return _town_radius > 0.0 and p.length() < _town_radius + 6.0 and _style.has("town")


## The colour of the ground at `middle` (in cell i, j) facing along `normal`: rock in layers on a
## steep face, otherwise the floor, high-ground or town tones in patches, shaded on slopes.
## Only valid while a map is being built (it reads the map's own colours).
static func _ground_color(middle: Vector3, normal: Vector3, i: int, j: int) -> Color:
	var height := middle.y
	if is_rock_face(normal):
		# Rock face, in layers.
		var rock: Array = _style.get("rock", Canyon.ROCK_TANS)
		return Color(rock[(int(floor(height / Canyon.LAYER_HEIGHT)) + floori(Canyon._hash(floori(i / 6.0), floori(j / 6.0)) / 300.0)) % rock.size()])
	var tones: Array = _style.get("high", Canyon.TOP_GREENS) if height > float(_style.get("high_from", HIGH_GROUND)) else _style.get("floor", Canyon.FLOOR_GREENS)
	if in_town(Vector2(middle.x, middle.z)):
		tones = _style["town"]
	var color := Color(tones[Canyon._hash(floori(i / float(Canyon.PATCH)), floori(j / float(Canyon.PATCH))) % tones.size()])
	# A little shading on slopes so the roll of the ground reads.
	return color.darkened((1.0 - normal.y) * 0.9)


## The ground's colour and slope at a world position on the map being built: {color, normal, rock,
## town}. Scenery (Decor) uses it to match what grows there to the ground.
static func surface_at(grid: Canyon.Grid, x: float, z: float) -> Dictionary:
	var step := grid.cell * 0.5
	var hx0 := grid.height_at(x - step, z)
	var hx1 := grid.height_at(x + step, z)
	var hz0 := grid.height_at(x, z - step)
	var hz1 := grid.height_at(x, z + step)
	var normal := Vector3(hx0 - hx1, 2.0 * step, hz0 - hz1).normalized()
	var middle := Vector3(x, grid.height_at(x, z), z)
	var i := int(floor((x - grid.x0) / grid.cell))
	var j := int(floor((z - grid.z0) / grid.cell))
	return {"color": _ground_color(middle, normal, i, j), "normal": normal, "rock": is_rock_face(normal),
		"town": in_town(Vector2(x, z)), "height": middle.y}


## A triangle drawn facing along `normal` (Godot draws triangles that go clockwise as seen from the front).
static func _emit(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
	var corners := [a, b, c] if (b - a).cross(c - a).dot(normal) < 0.0 else [a, c, b]
	for corner: Vector3 in corners:
		positions.append(corner)
		normals.append(normal)
		colors.append(color)


## A boulder: solid as its box, but drawn as a chunky faceted rock that fills the box, its upright
## edges cut back a little and its top broken into uneven facets (never above the box, and the
## cut-back corners stay small, so what you see is what you bump into).
static func _boulder(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, faces: PackedVector3Array, box: AABB, color: Color, index: int) -> void:
	var lo := box.position
	var hi := box.end
	var size := box.size
	var rng := RandomNumberGenerator.new()
	rng.seed = index * 7919 + 13
	var bevel := minf(size.x, size.z) * 0.14
	# An octagon round the box at a height, pulled in by `inset` (a share of the size).
	var ring := func(y: float, inset: float, wobble: float) -> Array[Vector3]:
		var points: Array[Vector3] = []
		var ix := size.x * inset
		var iz := size.z * inset
		var corners := [
			Vector2(lo.x + ix + bevel, lo.z + iz), Vector2(hi.x - ix - bevel, lo.z + iz), Vector2(hi.x - ix, lo.z + iz + bevel), Vector2(hi.x - ix, hi.z - iz - bevel),
			Vector2(hi.x - ix - bevel, hi.z - iz), Vector2(lo.x + ix + bevel, hi.z - iz), Vector2(lo.x + ix, hi.z - iz - bevel), Vector2(lo.x + ix, lo.z + iz + bevel),
		]
		for c: Vector2 in corners:
			var dy := rng.randf_range(-wobble, 0.0) * size.y
			points.append(Vector3(c.x, minf(y + dy, hi.y), c.y))
		return points
	var foot: Array[Vector3] = ring.call(lo.y, 0.0, 0.0)
	var waist: Array[Vector3] = ring.call(lo.y + size.y * 0.62, 0.0, 0.08)
	var shoulder: Array[Vector3] = ring.call(hi.y - size.y * 0.08, 0.12, 0.08)
	var peak := Vector3(lerpf(lo.x, hi.x, rng.randf_range(0.4, 0.6)), hi.y, lerpf(lo.z, hi.z, rng.randf_range(0.4, 0.6)))
	var middle := box.get_center()
	var shade := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		var normal := (b - a).cross(c - a).normalized()
		if normal.dot((a + b + c) / 3.0 - middle) < 0.0:
			normal = -normal
		var tone := color.darkened(clampf(0.22 - normal.y * 0.22 + (0.08 if normal.z < -0.3 else 0.0), 0.0, 0.35))
		_emit(positions, normals, colors, a, b, c, normal, tone)
	for k in 8:
		var n := (k + 1) % 8
		for band: Array in [[foot, waist], [waist, shoulder]]:
			var low: Array[Vector3] = band[0]
			var high: Array[Vector3] = band[1]
			shade.call(low[k], low[n], high[n])
			shade.call(low[k], high[n], high[k])
		shade.call(shoulder[k], shoulder[n], peak)
	# What is solid is still the box.
	var c := [
		Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
		Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z),
	]
	for side: Array in [[4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [0, 1, 5, 4], [3, 7, 6, 2]]:
		faces.append_array(PackedVector3Array([c[side[0]], c[side[1]], c[side[2]], c[side[0]], c[side[2]], c[side[3]]]))


## A flat-coloured box (a boulder).
static func _box(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, faces: PackedVector3Array, box: AABB, color: Color) -> void:
	var lo := box.position
	var hi := box.end
	var c := [
		Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
		Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z),
	]
	# Each side as corner indices going clockwise from outside, with its normal and a shade.
	var sides := [
		[[4, 5, 6, 7], Vector3.UP, 0.0],
		[[0, 4, 7, 3], Vector3.LEFT, 0.12],
		[[1, 2, 6, 5], Vector3.RIGHT, 0.12],
		[[0, 1, 5, 4], Vector3.FORWARD, 0.2],
		[[3, 7, 6, 2], Vector3.BACK, 0.06],
	]
	for side: Array in sides:
		var k: Array = side[0]
		var normal: Vector3 = side[1]
		var shade := color.darkened(float(side[2]))
		_emit(positions, normals, colors, c[k[0]], c[k[1]], c[k[2]], normal, shade)
		_emit(positions, normals, colors, c[k[0]], c[k[2]], c[k[3]], normal, shade)
		faces.append_array(PackedVector3Array([c[k[0]], c[k[1]], c[k[2]], c[k[0]], c[k[2]], c[k[3]]]))


## Problems in a terrain map's data, empty if it is fine (spawns are checked by Canyon.validate).
static func validate(def: Dictionary, tag: String) -> Array[String]:
	var p: Array[String] = []
	var size: Variant = def.get("size")
	if not (size is Array and size.size() == 2 and float(size[0]) > 0.0 and float(size[1]) > 0.0):
		p.append("%s: size needs [width, length] in metres" % tag)
	if float(def.get("cell", 0.0)) <= 0.0:
		p.append("%s: cell must be above 0" % tag)
	for mesa: Variant in def.get("mesas", []):
		if not (mesa is Dictionary and mesa.has_all(["x", "z", "rx", "rz", "height", "cliff"])):
			p.append("%s: every mesa needs x, z, rx, rz, height and cliff" % tag)
			return p
		if float(mesa["rx"]) <= 0.0 or float(mesa["rz"]) <= 0.0 or float(mesa["cliff"]) <= 0.0:
			p.append("%s: mesa sizes and cliff must be above 0" % tag)
		for ramp: Variant in mesa.get("ramps", []):
			if not (ramp is Dictionary and ramp.has_all(["dir", "length", "width"])):
				p.append("%s: every ramp needs dir, length and width" % tag)
			elif float(ramp["length"]) * 0.7 < float(mesa["height"]):
				p.append("%s: a ramp up a %s m mesa is too short to walk up" % [tag, mesa["height"]])
	for wash: Variant in def.get("washes", []):
		if not (wash is Dictionary and wash.get("points") is Array and wash["points"].size() >= 2):
			p.append("%s: every wash needs at least 2 points" % tag)
	var crater: Variant = def.get("crater", {})
	if crater is Dictionary and not crater.is_empty():
		if not (crater.has_all(["x", "z", "inner", "top", "outer", "height"]) and crater["top"] is Array and crater["top"].size() == 2):
			p.append("%s: a crater needs x, z, inner, top [from, to], outer and height" % tag)
		elif not (float(crater["inner"]) < float(crater["top"][0]) and float(crater["top"][0]) <= float(crater["top"][1]) and float(crater["top"][1]) < float(crater["outer"])):
			p.append("%s: a crater's radii must go inner < top < outer" % tag)
	var town: Variant = def.get("town", {})
	if town is Dictionary and not town.is_empty() and float(town.get("radius", 0.0)) <= 0.0:
		p.append("%s: a town needs a radius" % tag)
	for tunnel: Variant in def.get("tunnels", []):
		if not (tunnel is Dictionary and tunnel.has_all(["from", "to", "width", "clearance"])):
			p.append("%s: every tunnel needs from, to, width and clearance" % tag)
	for trench: Variant in def.get("trenches", []):
		if not (trench is Dictionary and trench.get("points") is Array and trench["points"].size() >= 2 and float(trench.get("width", 0.0)) > 0.0 and float(trench.get("depth", -1.0)) >= 0.0):
			p.append("%s: every trench needs at least 2 points, a width and a depth" % tag)
	for hollow: Variant in def.get("hollows", []):
		if not (hollow is Dictionary and hollow.get("at") is Array and float(hollow.get("radius", 0.0)) > float(hollow.get("floor_radius", 0.0)) and float(hollow.get("depth", 0.0)) > 0.0):
			p.append("%s: every hollow needs at [x, z], a radius bigger than its floor_radius, and a depth above 0" % tag)
	for road: Variant in def.get("roads", []):
		if not (road is Dictionary and road.get("points") is Array and road["points"].size() >= 2):
			p.append("%s: every road needs at least 2 points" % tag)
	var cliff: Variant = def.get("cliff", {})
	if cliff is Dictionary and not cliff.is_empty():
		if float(cliff.get("height", 0.0)) <= 0.0 or float(cliff.get("run", 12.0)) <= 0.0:
			p.append("%s: a cliff needs a height and a run above 0" % tag)
		for sb: Variant in def.get("switchbacks", []):
			if not (sb is Dictionary and sb.has_all(["x", "length"]) and int(sb.get("legs", 4)) >= 1):
				p.append("%s: every switchback needs x, length and at least 1 leg" % tag)
			elif float(sb["length"]) * 0.7 < float(cliff["height"]) / float(int(sb.get("legs", 4))):
				p.append("%s: switchback legs %s m long are too steep to walk up" % [tag, sb["length"]])
			elif float(sb.get("spacing", 26.0)) <= float(sb.get("width", 16.0)):
				p.append("%s: switchback spacing must be wider than the ramps" % tag)
	elif def.has("switchbacks"):
		p.append("%s: switchbacks climb a cliff, so the map needs one" % tag)
	for river: Variant in def.get("rivers", []):
		if not (river is Dictionary and river.get("points") is Array and river["points"].size() >= 2 and float(river.get("width", 0.0)) > 0.0 and float(river.get("depth", 0.0)) > 0.0):
			p.append("%s: every river needs at least 2 points, a width and a depth" % tag)
	var boundary: Variant = def.get("boundary", {})
	if boundary is Dictionary and not boundary.is_empty() and float(boundary.get("radius", 0.0)) <= 0.0:
		p.append("%s: a boundary needs a radius above 0" % tag)
	for slope: Variant in def.get("slopes", []):
		if not (slope is Dictionary and slope.has_all(["from", "to", "width", "to_height"])):
			p.append("%s: every slope needs from, to, width and to_height" % tag)
		else:
			var run := Vector2(float(slope["from"][0]), float(slope["from"][1])).distance_to(Vector2(float(slope["to"][0]), float(slope["to"][1])))
			if run * 0.7 < absf(float(slope["to_height"]) - float(slope.get("from_height", 0.0))):
				p.append("%s: a slope %.0f m long is too steep to walk up" % [tag, run])
	return p


## The ground's shape as a height at any point.
class _Shape extends RefCounted:
	var mesas: Array = []
	var washes: Array = []
	var roll := 0.0
	var wave := 75.0
	var ground_seed := 0.0
	var edge_width := 80.0
	var edge_height := 70.0
	var half_x := 0.0
	var half_z := 0.0
	var tallest := 0.0
	var crater: Dictionary = {}
	var dunes: Dictionary = {}
	var town_radius := -1.0
	## Each tunnel: {from, to (Vector2), width, clearance, floor}.
	var tunnels: Array = []
	## Each slope (a straight ramp): {from, to (Vector2), width, from_height, to_height}.
	var slopes: Array = []
	## Each road: {points (Array[Vector2]), width}.
	var roads: Array = []
	## Each hollow (a dip with a flat floor): {at (Vector2), radius, floor_radius, depth}.
	var hollows: Array = []
	## Each trench (a sunken gully): {points (Array[Vector2]), width, shoulder, depth, end_depth}.
	var trenches: Array = []
	## A cliff across the map: {z, height, run, wiggle, wavelength, seed, north (high side is north)}.
	var cliff: Dictionary = {}
	## Where switchbacks climb the cliff its face is laid back to make room: {x, reach, run}.
	var cliff_zones: Array = []
	## The way up each switchback, foot to top, as points with their heights (for computer pilots).
	var switchback_chains: Array = []
	## Each river: {points (Array[Vector2]), width, depth}.
	var rivers: Array = []
	## True for an edge that rises in a ring round the middle rather than along the map's sides.
	var edge_round := false
	## True when the land carries on flat beyond the map ("beyond": "flat"): the ground levels out
	## toward the map's sides and the cliff runs straight out to them.
	var flat_beyond := false

	func _init(def: Dictionary, hx: float, hz: float) -> void:
		half_x = hx
		half_z = hz
		var ground: Dictionary = def.get("ground", {})
		roll = float(ground.get("roll", 0.0))
		wave = float(ground.get("wavelength", 75.0))
		ground_seed = float(int(ground.get("seed", 0)) % 1000) * 7.31
		var edge: Dictionary = def.get("edge", {})
		edge_width = float(edge.get("width", 80.0))
		edge_height = float(edge.get("height", 70.0))
		edge_round = bool(edge.get("round", false))
		flat_beyond = str(def.get("beyond", "")) == "flat"
		for m: Dictionary in def.get("mesas", []):
			var ramps: Array = []
			for r: Dictionary in m.get("ramps", []):
				var bearing := deg_to_rad(float(r["dir"]))
				# Compass bearing: 0 is north (-z), 90 is east (+x).
				ramps.append([Vector2(sin(bearing), -cos(bearing)), float(r["length"]), cos(deg_to_rad(float(r["width"])))])
			mesas.append({
				"c": Vector2(float(m["x"]), float(m["z"])), "rx": float(m["rx"]), "rz": float(m["rz"]),
				"h": float(m["height"]), "cliff": float(m["cliff"]), "ledge": bool(m.get("ledge", false)), "ramps": ramps,
			})
			tallest = maxf(tallest, float(m["height"]))
		for w: Dictionary in def.get("washes", []):
			var points: Array[Vector2] = []
			for point: Array in w["points"]:
				points.append(Vector2(float(point[0]), float(point[1])))
			washes.append({"points": points, "width": float(w.get("width", 16.0)), "depth": float(w.get("depth", 4.0))})
		crater = def.get("crater", {})
		if not crater.is_empty():
			tallest = maxf(tallest, float(crater["height"]))
		dunes = def.get("dunes", {})
		for tr: Dictionary in def.get("trenches", []):
			var line: Array[Vector2] = []
			for point: Array in tr["points"]:
				line.append(Vector2(float(point[0]), float(point[1])))
			trenches.append({"points": line, "width": float(tr["width"]), "shoulder": float(tr.get("shoulder", 16.0)),
				"depth": float(tr["depth"]), "end_depth": float(tr.get("end_depth", tr["depth"]))})
		for hl: Dictionary in def.get("hollows", []):
			var radius := float(hl["radius"])
			hollows.append({"at": Vector2(float(hl["at"][0]), float(hl["at"][1])), "radius": radius,
				"floor_radius": float(hl.get("floor_radius", radius * 0.55)), "depth": float(hl["depth"])})
		for rd: Dictionary in def.get("roads", []):
			var points: Array[Vector2] = []
			for point: Array in rd["points"]:
				points.append(Vector2(float(point[0]), float(point[1])))
			roads.append({"points": points, "width": float(rd.get("width", 14.0))})
		town_radius = float(def.get("town", {}).get("radius", -1.0))
		var cl: Dictionary = def.get("cliff", {})
		if not cl.is_empty():
			cliff = {"z": float(cl.get("z", 0.0)), "height": float(cl["height"]), "run": float(cl.get("run", 12.0)),
				"wiggle": float(cl.get("wiggle", 0.0)), "wavelength": float(cl.get("wavelength", 160.0)),
				"seed": float(int(cl.get("seed", 0)) % 1000) * 3.3, "north": str(cl.get("high", "north")) == "north"}
			tallest = maxf(tallest, float(cl["height"]))
			# The cliff runs straight where the waterfall pours over it.
			if def.has("waterfall"):
				cliff["fall_x"] = float(def["waterfall"].get("x", 0.0))
			for sb: Dictionary in def.get("switchbacks", []):
				_add_switchbacks(sb)
		for rv: Dictionary in def.get("rivers", []):
			var line: Array[Vector2] = []
			for point: Array in rv["points"]:
				line.append(Vector2(float(point[0]), float(point[1])))
			rivers.append({"points": line, "width": float(rv["width"]), "depth": float(rv["depth"])})
		for s: Dictionary in def.get("slopes", []):
			slopes.append({
				"from": Vector2(float(s["from"][0]), float(s["from"][1])), "to": Vector2(float(s["to"][0]), float(s["to"][1])),
				"width": float(s["width"]), "from_height": float(s.get("from_height", 0.0)), "to_height": float(s["to_height"]),
			})
		for tn: Dictionary in def.get("tunnels", []):
			var a := Vector2(float(tn["from"][0]), float(tn["from"][1]))
			var b := Vector2(float(tn["to"][0]), float(tn["to"][1]))
			# The floor runs level at the lower of the two ends.
			tunnels.append({"from": a, "to": b, "width": float(tn["width"]), "clearance": float(tn["clearance"]), "floor": minf(natural(a.x, a.y), natural(b.x, b.y))})

	## Switchbacks up the cliff: `legs` straight ramps, each running `length` metres across the face
	## and climbing an equal share of the cliff, turning back on itself on a flat landing at each
	## end, with a level way in at the foot and out at the top. Around them the face is laid back
	## (still too steep to climb) so the legs sit one above another, `spacing` metres apart.
	func _add_switchbacks(sb: Dictionary) -> void:
		var x0 := float(sb["x"])
		var legs := maxi(1, int(sb.get("legs", 4)))
		var length := float(sb["length"])
		var width := float(sb.get("width", 16.0))
		var spacing := float(sb.get("spacing", 26.0))
		var run := spacing * float(legs)
		var total := float(cliff["height"])
		var reach := length * 0.5 + width
		cliff_zones.append({"x": x0, "reach": reach, "run": run})
		# Toward the high side.
		var up := -1.0 if cliff["north"] else 1.0
		var line_z := float(cliff["z"])
		var z_of := func(k: float) -> float: return line_z + up * (k / float(legs) - 0.5) * run
		var start_side := -1.0 if int(sb.get("start", -1)) < 0 else 1.0
		var chain: Array = []
		for i in legs:
			var side := start_side if i % 2 == 0 else -start_side
			var z: float = z_of.call(float(i) + 0.5)
			var a := Vector2(x0 + side * length * 0.5, z)
			var b := Vector2(x0 - side * length * 0.5, z)
			var low := total * float(i) / float(legs)
			var high := total * float(i + 1) / float(legs)
			slopes.append({"from": a, "to": b, "width": width, "from_height": low, "to_height": high})
			if i == 0:
				# The way in at the foot: a level cut into the face from the ground below.
				var foot := Vector2(a.x, line_z - up * (run * 0.5 + 24.0))
				slopes.append({"from": foot, "to": a, "width": width, "from_height": 0.0, "to_height": 0.0})
				chain.append(Vector3(foot.x, 0.0, foot.y))
				chain.append(Vector3(a.x, 0.0, a.y))
			chain.append(Vector3(b.x, high, b.y))
			if i < legs - 1:
				# The landing where the leg turns back on itself.
				slopes.append({"from": b, "to": Vector2(b.x, z_of.call(float(i) + 1.5)), "width": width, "from_height": high, "to_height": high})
				chain.append(Vector3(b.x, high, z_of.call(float(i) + 1.5)))
			else:
				# The way out at the top, onto the high ground.
				var top := Vector2(b.x, line_z + up * (run * 0.5 + 24.0))
				slopes.append({"from": b, "to": top, "width": width, "from_height": total, "to_height": total})
				chain.append(Vector3(top.x, total, top.y))
		switchback_chains.append(chain)

	## How far the cliff has risen at `p`: 0 on the low side, its full height on the high side,
	## climbing across its face (laid back where switchbacks run up it).
	func cliff_height(p: Vector2) -> float:
		if cliff.is_empty():
			return 0.0
		var zone := 0.0
		var run: float = cliff["run"]
		for z: Dictionary in cliff_zones:
			var k := 1.0 - smoothstep(float(z["reach"]), float(z["reach"]) + 40.0, absf(p.x - float(z["x"])))
			if k > zone:
				zone = k
				run = lerpf(float(cliff["run"]), float(z["run"]), k)
		var line := _cliff_line(p.x, zone)
		var s := (line - p.y) if cliff["north"] else (p.y - line)
		return float(cliff["height"]) * clampf(s / run + 0.5, 0.0, 1.0)

	## The z of the top edge of the cliff (its lip) at `x`, where the high ground begins.
	func cliff_lip_z(x: float) -> float:
		var zone := 0.0
		var run: float = cliff["run"]
		for z: Dictionary in cliff_zones:
			var k := 1.0 - smoothstep(float(z["reach"]), float(z["reach"]) + 40.0, absf(x - float(z["x"])))
			if k > zone:
				zone = k
				run = lerpf(float(cliff["run"]), float(z["run"]), k)
		var line := _cliff_line(x, zone)
		return line - run * 0.5 if cliff["north"] else line + run * 0.5

	## 1 inside the map, falling to 0 over its last 140 m on a map whose land carries on flat beyond
	## its sides, so the ground there is level (1 everywhere on other maps).
	func edge_fade(p: Vector2) -> float:
		if not flat_beyond:
			return 1.0
		return smoothstep(0.0, 140.0, minf(half_x - absf(p.x), half_z - absf(p.y)))

	## Where the middle of the cliff's face is at `x`: wandering a little, but straight across the
	## switchbacks (`zone` is how far into their stretch), the waterfall, and out at the map's sides
	## where the land beyond carries it on.
	func _cliff_line(x: float, zone: float) -> float:
		var calm := zone
		if flat_beyond:
			calm = maxf(calm, 1.0 - smoothstep(0.0, 160.0, half_x - absf(x)))
		if cliff.has("fall_x"):
			calm = maxf(calm, 1.0 - smoothstep(40.0, 110.0, absf(x - float(cliff["fall_x"]))))
		return float(cliff["z"]) + float(cliff["wiggle"]) * (value_noise(x / float(cliff["wavelength"]) + float(cliff["seed"]), 0.37) - 0.5) * 2.0 * (1.0 - calm)

	## True if `p` is within `margin` of a ramp or a river (kept clear of boulders).
	func keeps_clear(p: Vector2, margin: float) -> bool:
		for sl: Dictionary in slopes:
			var near := Geometry2D.get_closest_point_to_segment(p, sl["from"], sl["to"])
			if p.distance_to(near) < float(sl["width"]) * 0.5 + margin:
				return true
		for rv: Dictionary in rivers:
			if _distance_to_line(p, rv["points"]) < float(rv["width"]) * 0.5 + margin:
				return true
		return false

	## The ground's height, with tunnels cut through it: a level floor `width` wide along each
	## tunnel, with steep walls up to the ground either side.
	func height(x: float, z: float) -> float:
		var h := natural(x, z)
		var p := Vector2(x, z)
		for tn: Dictionary in tunnels:
			var a: Vector2 = tn["from"]
			var b: Vector2 = tn["to"]
			var t := (p - a).dot(b - a) / (b - a).length_squared()
			if t < 0.0 or t > 1.0:
				continue
			var off := p.distance_to(a.lerp(b, t)) - float(tn["width"]) * 0.5
			h = minf(h, float(tn["floor"]) + maxf(off, 0.0) * 8.0)
		return h

	## The ground's height without any tunnels.
	func natural(x: float, z: float) -> float:
		var p := Vector2(x, z)
		var s := ground_seed
		var base := roll * (0.36 * sin(x / (wave * 0.98) + s) * cos(z / (wave * 1.32)) \
			+ 0.25 * sin((x + z) / (wave * 0.72) + s * 0.5) \
			+ 0.42 * (value_noise(x / (wave * 0.6) + s, z / (wave * 0.6)) - 0.5) * 2.0 \
			+ 0.15 * (value_noise(x / (wave * 0.22), z / (wave * 0.22) + s) - 0.5) * 2.0)
		var r := p.length()
		if town_radius > 0.0:
			# The town stands on level ground.
			base *= smoothstep(town_radius, town_radius + 30.0, r)
		# Roads run level: the dunes and the roll of the ground die away under them.
		var level := _road_level(p)
		base = base * (1.0 - level) + _dune_height(p) * (1.0 - level)
		var flat := edge_fade(p)
		base *= flat
		var mesa := 0.0
		for m: Dictionary in mesas:
			mesa = maxf(mesa, _mesa_height(m, p))
		var wash := 0.0
		for w: Dictionary in washes:
			var d := _distance_to_line(p, w["points"])
			wash = maxf(wash, float(w["depth"]) * exp(-pow(d / (float(w["width"]) * 0.5), 2.0)))
		var h := base + mesa - wash * (1.0 - smoothstep(2.0, 10.0, mesa))
		if not crater.is_empty():
			h = maxf(h, _crater_height(p))
		h += cliff_height(p)
		# Rivers: a channel `depth` deep down the middle, easing out to the banks.
		for rv: Dictionary in rivers:
			var d := _distance_to_line(p, rv["points"])
			h -= float(rv["depth"]) * exp(-pow(d / (float(rv["width"]) * 0.5), 4.0)) * flat
		for sl: Dictionary in slopes:
			h = maxf(h, _slope_height(sl, p))
		# A ramp's own surface wins along its width: where it climbs a steeper face (the outside of
		# a crater rim, say), it cuts its way in like a road, so it is always as steep as the ramp.
		for sl: Dictionary in slopes:
			var on := _slope_surface(sl, p)
			if not is_nan(on):
				h = on
		# Hollows: the ground dies away into a flat floor sunk `depth` below the crater floor.
		for hl: Dictionary in hollows:
			var into := 1.0 - smoothstep(float(hl["floor_radius"]), float(hl["radius"]), p.distance_to(hl["at"]))
			h = h * (1.0 - into) - float(hl["depth"]) * into
		# Trenches: a sunken gully with a flat floor (from `depth` at its start to `end_depth` at its
		# end, below the crater floor). They only ever dig down.
		for tr: Dictionary in trenches:
			var along := _line_position(p, tr["points"])
			var half := float(tr["width"]) * 0.5
			var into := 1.0 - smoothstep(half, half + float(tr["shoulder"]), along.x)
			if into > 0.0:
				var floor_y := -lerpf(float(tr["depth"]), float(tr["end_depth"]), along.y)
				h = minf(h, h * (1.0 - into) + floor_y * into)
		# The wall round the edge rises over `edge_width` metres (in a ring, on a round map).
		var inside := minf(half_x, half_z) - p.length() if edge_round else minf(half_x - absf(x), half_z - absf(z))
		if flat_beyond or inside >= edge_width:
			return h
		var wall := edge_height * smoothstep(edge_width, 0.0, inside) + 5.0 * value_noise(x / 18.0, z / 18.0) * smoothstep(edge_width * 0.5, 0.0, inside)
		return maxf(h, wall)

	## 1 on a road, falling to 0 over a shoulder either side, 0 away from roads.
	func _road_level(p: Vector2) -> float:
		var level := 0.0
		for rd: Dictionary in roads:
			var off := _distance_to_line(p, rd["points"]) - float(rd["width"]) * 0.5
			level = maxf(level, 1.0 - smoothstep(0.0, 32.0, off))
		return level

	## A crater's rim: a ring of rock rising in a cliff from `inner` to the flat top (between the
	## two `top` radii), falling in another cliff to `outer`.
	func _crater_height(p: Vector2) -> float:
		if crater.is_empty():
			return 0.0
		var r := p.distance_to(Vector2(float(crater["x"]), float(crater["z"])))
		var top: Array = crater["top"]
		var rise := smoothstep(float(crater["inner"]), float(top[0]), r)
		var fall := 1.0 - smoothstep(float(top[1]), float(crater["outer"]), r)
		var rim := minf(rise, fall)
		if rim <= 0.0:
			return 0.0
		var angle := atan2(p.y, p.x)
		# A little roughness along the top, so it does not look turned on a lathe.
		return float(crater["height"]) * rim + 2.5 * rim * value_noise(angle * 9.0, r / 14.0)

	## Sand dunes in a ring: ridges across the wind, bent by noise, fading out at both edges.
	func _dune_height(p: Vector2) -> float:
		if dunes.is_empty():
			return 0.0
		var r := p.length()
		var inner := float(dunes["inner"])
		var outer := float(dunes["outer"])
		var fade := smoothstep(inner, inner + 30.0, r) * (1.0 - smoothstep(outer - 30.0, outer, r))
		if fade <= 0.0:
			return 0.0
		var length := float(dunes.get("wavelength", 60.0))
		var s := float(int(dunes.get("seed", 1)) % 1000) * 3.7
		var bend := 2.2 * value_noise(p.x / 140.0 + s, p.y / 140.0)
		var wave_at := sin((p.x * 0.8 + p.y * 0.6) / length * TAU + bend * TAU)
		var lumps := 0.35 * value_noise(p.x / (length * 0.55), p.y / (length * 0.55) + s)
		return float(dunes["height"]) * fade * (0.5 + 0.5 * wave_at) * (0.75 + lumps)

	## A straight ramp from one height to another, with steep sides; it carries on level a
	## little past its top so it meets the ground it climbs onto.
	func _slope_height(sl: Dictionary, p: Vector2) -> float:
		var a: Vector2 = sl["from"]
		var b: Vector2 = sl["to"]
		var t := (p - a).dot(b - a) / (b - a).length_squared()
		if t < 0.0 or t > 1.15:
			return -INF
		var off := p.distance_to(a.lerp(b, clampf(t, 0.0, 1.0))) - float(sl["width"]) * 0.5
		var h := lerpf(float(sl["from_height"]), float(sl["to_height"]), minf(t, 1.0))
		return h - maxf(off, 0.0) * 3.0

	## A ramp's height where `p` is on its running surface (between its ends, within its width),
	## or NAN off it.
	func _slope_surface(sl: Dictionary, p: Vector2) -> float:
		var a: Vector2 = sl["from"]
		var b: Vector2 = sl["to"]
		var t := (p - a).dot(b - a) / (b - a).length_squared()
		if t < 0.0 or t > 1.0 or p.distance_to(a.lerp(b, t)) > float(sl["width"]) * 0.5:
			return NAN
		return lerpf(float(sl["from_height"]), float(sl["to_height"]), t)

	func _mesa_height(m: Dictionary, p: Vector2) -> float:
		var d: Vector2 = p - m["c"]
		var rx: float = m["rx"]
		var rz: float = m["rz"]
		var angle := atan2(d.y, d.x)
		var c: Vector2 = m["c"]
		# A rough edge rather than a perfect ellipse.
		var n := sqrt(pow(d.x / rx, 2.0) + pow(d.y / rz, 2.0)) + 0.05 * sin(5.0 * angle + c.x) + 0.035 * sin(9.0 * angle + c.y)
		# How far outside the edge, in metres: scaled by the mesa's radius in this direction.
		var radius := 1.0 / sqrt(pow(cos(angle) / rx, 2.0) + pow(sin(angle) / rz, 2.0))
		var out := (n - 1.0) * radius
		var h: float = m["h"]
		if out <= 0.0:
			return h
		# Steep cliffs all round, except where a ramp runs out.
		var reach: float = m["cliff"]
		var dir := d.normalized() if d.length() > 0.001 else Vector2.ZERO
		for ramp: Array in m["ramps"]:
			var k := smoothstep(float(ramp[2]), 1.0, dir.dot(ramp[0]))
			reach = maxf(reach, lerpf(float(m["cliff"]), float(ramp[1]), k))
		if out >= reach:
			return 0.0
		var t := 1.0 - out / reach
		if m["ledge"]:
			# Two climbs with a flat ledge halfway up.
			return h * (0.48 * smoothstep(0.0, 0.42, t) + 0.52 * smoothstep(0.56, 0.96, t))
		return h * smoothstep(0.0, 1.0, t)

	## How far `p` is from a line through `points` (x), and how far along the line its nearest
	## point is, from 0 at the first point to 1 at the last (y).
	static func _line_position(p: Vector2, points: Array[Vector2]) -> Vector2:
		var total := 0.0
		for k in points.size() - 1:
			total += points[k].distance_to(points[k + 1])
		var best := INF
		var best_at := 0.0
		var walked := 0.0
		for k in points.size() - 1:
			var a := points[k]
			var b := points[k + 1]
			var near := Geometry2D.get_closest_point_to_segment(p, a, b)
			var d := p.distance_to(near)
			if d < best:
				best = d
				best_at = walked + a.distance_to(near)
			walked += a.distance_to(b)
		return Vector2(best, best_at / maxf(total, 0.001))

	static func _distance_to_line(p: Vector2, points: Array[Vector2]) -> float:
		var best := 1.0e9
		for k in points.size() - 1:
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, points[k], points[k + 1])))
		return best

	## Smooth noise between 0 and 1, the same everywhere for the same point.
	static func value_noise(x: float, z: float) -> float:
		var xi := floorf(x)
		var zi := floorf(z)
		var xf := x - xi
		var zf := z - zi
		var u := xf * xf * (3.0 - 2.0 * xf)
		var v := zf * zf * (3.0 - 2.0 * zf)
		var a := _hash01(xi, zi)
		var b := _hash01(xi + 1.0, zi)
		var c := _hash01(xi, zi + 1.0)
		var d := _hash01(xi + 1.0, zi + 1.0)
		return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v

	static func _hash01(x: float, z: float) -> float:
		var s := sin(x * 127.1 + z * 311.7) * 43758.5453
		return s - floorf(s)
