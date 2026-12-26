class_name Decor
extends RefCounted
## Scenery that is only drawn: grass, flowers, pebbles, stones and bushes on the ground, rubble at
## the foot of cliffs and round boulders, windows, ledges and rooftop kit on buildings, clutter in
## the streets, woods on the land beyond a map, and clouds in the sky. Mechs and shots pass
## straight through all of it, it never blocks a computer pilot's route, and it is never built on
## a dedicated server, so it cannot change how a map plays.
##
## Each kind of piece is one small low-poly mesh drawn many times (a MultiMesh), cut into square
## tiles so the renderer skips tiles out of view, and small pieces are only drawn near the camera.
## The pieces take the colour of the ground they stand on (or the map's rock), slightly varied.
## Everything comes from a fixed seed, so it looks the same every time.
##
## How much is drawn follows the graphics quality: Low draws only the larger pieces, nearer;
## High draws more, further out.

## Builds scenery even without a screen (tests set this).
static var force := false
## Colours that never change with the map.
const GLASS := Color("#2b3742")
const GLASS_LIT := Color("#c9b26a", 0.55)
const DOOR := Color("#3a332c")
const METAL := Color("#7c8186")
const VINE := Color("#3f6a2c")
const MOSS := Color("#5b7a35")
const CLOUD := Color("#f4f6f8")
const FLOWER_TONES: Array[Color] = [Color("#f2d24b"), Color("#f4f1e6"), Color("#d9534f"), Color("#b58ad6"), Color("#f39a3c")]
const CRATE_TONES: Array[Color] = [Color("#8f6c3f"), Color("#a8432f"), Color("#2d5e8c"), Color("#5c6b73"), Color("#c99a2e")]

## The kinds of piece: how far from the camera each is drawn (metres, at medium quality; 0 is
## always), whether both faces of its triangles are drawn (thin blades and twigs), and the side of
## its tiles (small, near pieces in small tiles, so little more than what is in reach is drawn).
const KINDS := {
	"grass": [90.0, true, 80.0], "dry_grass": [90.0, true, 80.0], "flowers": [80.0, true, 80.0], "pebbles": [70.0, false, 80.0],
	"stone": [240.0, false, 160.0], "shrub": [280.0, false, 160.0], "dry_bush": [220.0, true, 160.0], "rubble": [300.0, false, 160.0],
	"reeds": [160.0, true, 80.0], "outcrop": [700.0, false, 160.0], "box": [600.0, false, 160.0], "panel": [420.0, false, 160.0], "barrel": [200.0, false, 160.0], "pine": [1800.0, false, 400.0], "cloud": [0.0, false, 100000.0],
	"range": [0.0, false, 100000.0],
}

static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}


## Whether scenery is built at all here.
static func enabled() -> bool:
	return force or DisplayServer.get_name() != "headless"


## How much scenery the graphics quality asks for: [amount, how far it is drawn], both relative to
## medium.
static func quality_scale() -> Vector2:
	match str(Settings.get_value("quality")):
		"low":
			return Vector2(0.45, 0.7)
		"high":
			return Vector2(1.4, 1.5)
	return Vector2(1.0, 1.0)


## Gathers pieces by kind and tile, then draws them.
class Batch extends RefCounted:
	var groups: Dictionary = {}  # "kind|tx|tz" -> [kind, PackedFloat32Array transforms, colours]

	func add(kind: String, place: Transform3D, color: Color) -> void:
		var tile := float(KINDS[kind][2])
		var key := "%s|%d|%d" % [kind, floori(place.origin.x / tile), floori(place.origin.z / tile)]
		if not groups.has(key):
			groups[key] = [kind, [], []]
		groups[key][1].append(place)
		groups[key][2].append(color)

	func count(kind: String = "") -> int:
		var total := 0
		for key: String in groups:
			if kind == "" or groups[key][0] == kind:
				total += (groups[key][1] as Array).size()
		return total

	## Adds a MultiMeshInstance3D per kind and tile under a "Scenery" node of `parent`.
	func commit(parent: Node3D, reach: float) -> Node3D:
		var holder := Node3D.new()
		holder.name = "Scenery"
		for key: String in groups:
			var kind: String = groups[key][0]
			var places: Array = groups[key][1]
			var colours: Array = groups[key][2]
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.use_custom_data = true
			# The renderer multiplies a piece's vertex colours by its instance colour (black when unset).
			multi.use_colors = true
			multi.mesh = Decor.mesh_for(kind)
			multi.instance_count = places.size()
			for n in places.size():
				multi.set_instance_transform(n, places[n])
				multi.set_instance_custom_data(n, colours[n])
				multi.set_instance_color(n, Color.WHITE)
			var node := MultiMeshInstance3D.new()
			node.name = key.replace("|", "_")
			node.multimesh = multi
			node.material_override = Decor.material_for(kind)
			var far := float(KINDS[kind][0])
			if far > 0.0:
				node.visibility_range_end = far * reach
			# Only solid-looking boxes (ledges, rooftop kit, crates) cast shadows: flat facade
			# panels, kerbs and small or far pieces would cost a second drawing for little to see.
			if kind != "box":
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(node)
		# Tests read the pieces back from here (a MultiMesh without a screen keeps none).
		if Decor.force:
			holder.set_meta("batch", self)
		parent.add_child(holder)
		return holder


# ------------------------------------------------------------------------- terrain maps

## Scenery for a terrain map: called by Terrain.build once the ground is made. Returns the batch
## (for tests) or null when scenery is off here.
static func build_terrain(parent: Node3D, grid: Canyon.Grid, map_def: Dictionary, beyond: bool, cliff_line: Callable, clear: Callable) -> Batch:
	if not enabled():
		return null
	var scale := quality_scale()
	var batch := Batch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(map_def.get("id", "map"))) & 0x7fffffff
	var style: Dictionary = map_def.get("colors", {})
	var rock_tones: Array = style.get("rock", Canyon.ROCK_TANS)
	_ground_cover(batch, grid, rng, scale.x, clear)
	_cliff_rubble(batch, grid, rng, rock_tones, scale.x)
	_cliff_faces(batch, grid, rng, scale.x)
	_reeds(batch, grid, map_def, rng, scale.x)
	_boulder_rubble(batch, grid, rng)
	var building_tones: Array = style.get("buildings", ["#b9b6ae", "#c4c0b6", "#a9a69f"])
	var overgrown := str(map_def.get("id", "")).contains("overgrown")
	for k in grid.buildings.size():
		_building(batch, grid.buildings[k], Color(building_tones[(k * 7) % building_tones.size()]), rng, overgrown)
	_street_clutter(batch, grid, rng, scale.x)
	_road_dressing(batch, grid, rng, overgrown)
	if beyond:
		_woods_beyond(batch, grid, rng, scale.x, cliff_line)
	_clouds(batch, maxf(grid.half_x(), grid.half_z()), rng)
	_far_ranges(batch, grid, map_def, rng)
	batch.commit(parent, scale.y)
	return batch


## A cheap smooth noise in 0..1, for patches of grass and flowers.
static func _patch(x: float, z: float, size: float, salt: float) -> float:
	var v := sin(x / size + salt) * cos(z / (size * 1.3) - salt * 0.7) + 0.5 * sin((x - z) / (size * 0.61) + salt * 1.9)
	return clampf(v * 0.4 + 0.5, 0.0, 1.0)


## Whether a colour reads as green (grass grows) rather than sand, stone or tarmac.
static func _is_green(color: Color) -> bool:
	return color.g > color.r * 1.04 and color.g > color.b * 1.1


static func _is_sand(color: Color) -> bool:
	return color.r > color.b * 1.3 and color.r >= color.g * 0.95 and color.get_luminance() > 0.35


## Grass, flowers, pebbles, stones and bushes over the open ground, in patches.
static func _ground_cover(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator, amount: float, clear: Callable) -> void:
	var spacing := 5.0 / sqrt(amount)
	var hx := grid.half_x() - 2.0
	var hz := grid.half_z() - 2.0
	var z := -hz
	while z < hz:
		var x := -hx
		while x < hx:
			var px := x + rng.randf() * spacing
			var pz := z + rng.randf() * spacing
			x += spacing
			var roll := rng.randf()
			var lush := _patch(px, pz, 38.0, 1.7)
			if roll > 0.25 + lush * 0.75:
				continue
			# Clear of the clump's spread (2 m) too.
			if _blocked(grid, px, pz, 2.5) or (clear.is_valid() and clear.call(Vector2(px, pz))):
				continue
			var ground := Terrain.surface_at(grid, px, pz)
			if ground["rock"] or ground["town"]:
				# Odd pebbles on rock ledges and in the town; nothing else grows there.
				if rng.randf() < 0.12:
					batch.add("pebbles", _place_on(grid, px, pz, rng, rng.randf_range(0.8, 1.4), ground["normal"]), (ground["color"] as Color).darkened(0.15))
				continue
			var color: Color = ground["color"]
			var pick := rng.randf()
			if _is_green(color):
				if pick < 0.62:
					# A clump of a few tufts.
					for n in rng.randi_range(2, 4):
						var ox := px + rng.randf_range(-2.0, 2.0)
						var oz := pz + rng.randf_range(-2.0, 2.0)
						batch.add("grass", _place_on(grid, ox, oz, rng, rng.randf_range(1.1, 2.0), Vector3.UP), color.lightened(rng.randf_range(0.02, 0.16)))
				elif pick < 0.72 and _patch(px, pz, 22.0, 4.2) > 0.55:
					batch.add("flowers", _place_on(grid, px, pz, rng, rng.randf_range(1.2, 1.8), Vector3.UP), FLOWER_TONES[floori(_patch(px, pz, 60.0, 9.1) * 4.99)])
				elif pick < 0.84:
					batch.add("pebbles", _place_on(grid, px, pz, rng, rng.randf_range(0.7, 1.3), ground["normal"]), Color("#a8a296").lerp(color, 0.15))
				elif pick < 0.93:
					batch.add("shrub", _place_on(grid, px, pz, rng, rng.randf_range(0.8, 1.6), Vector3.UP), color.darkened(rng.randf_range(0.04, 0.16)))
				else:
					batch.add("stone", _place_on(grid, px, pz, rng, rng.randf_range(0.5, 1.3), ground["normal"]), Color("#a9a49a").darkened(rng.randf_range(0.0, 0.15)))
			elif _is_sand(color):
				if pick < 0.4:
					for n in rng.randi_range(1, 3):
						var ox := px + rng.randf_range(-1.4, 1.4)
						var oz := pz + rng.randf_range(-1.4, 1.4)
						batch.add("dry_grass", _place_on(grid, ox, oz, rng, rng.randf_range(1.0, 1.7), Vector3.UP), Color("#c9b071").lerp(color, 0.35).darkened(rng.randf_range(0.0, 0.12)))
				elif pick < 0.62:
					batch.add("pebbles", _place_on(grid, px, pz, rng, rng.randf_range(0.7, 1.4), ground["normal"]), color.darkened(rng.randf_range(0.2, 0.35)))
				elif pick < 0.8:
					batch.add("dry_bush", _place_on(grid, px, pz, rng, rng.randf_range(0.8, 1.5), Vector3.UP), Color("#7a5f3a").darkened(rng.randf_range(0.0, 0.2)))
				else:
					batch.add("stone", _place_on(grid, px, pz, rng, rng.randf_range(0.5, 1.4), ground["normal"]), color.darkened(rng.randf_range(0.25, 0.4)))
			elif pick < 0.5:
				# Bare, dark or grey ground: stones only.
				batch.add("pebbles", _place_on(grid, px, pz, rng, rng.randf_range(0.7, 1.3), ground["normal"]), color.darkened(0.2))
			elif pick < 0.62:
				batch.add("stone", _place_on(grid, px, pz, rng, rng.randf_range(0.5, 1.2), ground["normal"]), color.darkened(0.28))
		z += spacing


## Whether a spot is inside or right against a boulder or a building, or on a road.
static func _blocked(grid: Canyon.Grid, x: float, z: float, margin: float) -> bool:
	var p := Vector3(x, 0.0, z)
	for box: AABB in grid.buildings:
		if x > box.position.x - margin and x < box.end.x + margin and z > box.position.z - margin and z < box.end.z + margin:
			return true
	for box: AABB in grid.boulders:
		if x > box.position.x - margin and x < box.end.x + margin and z > box.position.z - margin and z < box.end.z + margin:
			return true
	for rd: Dictionary in grid.roads:
		var points: Array[Vector2] = rd["points"]
		for k in points.size() - 1:
			var near := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), points[k], points[k + 1])
			if near.distance_to(Vector2(p.x, p.z)) < float(rd["width"]) * 0.5 + margin:
				return true
	return false


## A piece standing on the ground at (x, z), turned at random about the vertical (and leant with
## the ground along `up`), `size` times its natural size.
static func _place_on(grid: Canyon.Grid, x: float, z: float, rng: RandomNumberGenerator, size: float, up: Vector3) -> Transform3D:
	var basis := Basis(Vector3.UP, rng.randf() * TAU)
	if up != Vector3.UP and up.y > 0.3:
		basis = Basis(Quaternion(Vector3.UP, up.normalized())) * basis
	basis = basis * Basis.from_scale(Vector3(size, size * rng.randf_range(0.85, 1.15), size))
	return Transform3D(basis, Vector3(x, grid.height_at(x, z) - 0.05, z))


## Fallen stones along the foot of each cliff: where a steep cell meets gentle, lower ground.
static func _cliff_rubble(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator, rock_tones: Array, amount: float) -> void:
	if grid.heights.is_empty():
		return
	for j in range(1, grid.nz - 1):
		for i in range(1, grid.nx - 1):
			if Terrain._cell_slope(grid, i, j) < Terrain.CLIFF_SLOPE:
				continue
			var here := (grid.corner(i, j) + grid.corner(i + 1, j + 1)) * 0.5
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var ni := i + d.x
				var nj := j + d.y
				if Terrain._cell_slope(grid, ni, nj) >= Terrain.CLIFF_SLOPE * 0.6:
					continue
				var there := (grid.corner(ni, nj) + grid.corner(ni + 1, nj + 1)) * 0.5
				if there > here + 1.0 and rng.randf() < 0.6 * amount:
					# Grass hanging on at the lip of the cliff above.
					var lip := Vector2(grid.x0 + (float(ni) + 0.5) * grid.cell - float(d.x) * grid.cell * 0.35, grid.z0 + (float(nj) + 0.5) * grid.cell - float(d.y) * grid.cell * 0.35)
					var top := Terrain.surface_at(grid, lip.x, lip.y)
					if not top["rock"] and _is_green(top["color"]) and not _blocked(grid, lip.x, lip.y, 0.5):
						for n in rng.randi_range(2, 4):
							var ox := lip.x + rng.randf_range(-grid.cell * 0.45, grid.cell * 0.45) * absf(float(d.y))
							var oz := lip.y + rng.randf_range(-grid.cell * 0.45, grid.cell * 0.45) * absf(float(d.x))
							batch.add("grass", _place_on(grid, ox, oz, rng, rng.randf_range(1.0, 1.7), Vector3.UP), (top["color"] as Color).lightened(rng.randf_range(0.0, 0.12)))
				if there > here - 1.0 or rng.randf() > 0.55 * amount:
					continue
				var cx := grid.x0 + (float(ni) + 0.5) * grid.cell - float(d.x) * grid.cell * 0.3
				var cz := grid.z0 + (float(nj) + 0.5) * grid.cell - float(d.y) * grid.cell * 0.3
				var tone := Color(rock_tones[rng.randi() % rock_tones.size()])
				for n in rng.randi_range(1, 3):
					var x := cx + rng.randf_range(-grid.cell * 0.45, grid.cell * 0.45)
					var z := cz + rng.randf_range(-grid.cell * 0.45, grid.cell * 0.45)
					if _blocked(grid, x, z, 0.5):
						continue
					var surface := Terrain.surface_at(grid, x, z)
					if surface["rock"]:
						continue
					batch.add("rubble", _place_on(grid, x, z, rng, rng.randf_range(0.6, 2.0), surface["normal"]), tone.darkened(rng.randf_range(0.0, 0.2)))


## Slabs of rock jutting out of the cliff faces, in the colour of the layer they stand in, so a
## face reads as broken rock rather than a smooth slope.
static func _cliff_faces(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator, amount: float) -> void:
	if grid.heights.is_empty():
		return
	for j in range(1, grid.nz - 1):
		for i in range(1, grid.nx - 1):
			if rng.randf() > 0.4 * amount or Terrain._cell_slope(grid, i, j) < Terrain.CLIFF_SLOPE * 1.1:
				continue
			var x := grid.x0 + (float(i) + rng.randf_range(0.2, 0.8)) * grid.cell
			var z := grid.z0 + (float(j) + rng.randf_range(0.2, 0.8)) * grid.cell
			if _blocked(grid, x, z, 1.0):
				continue
			var face := Terrain.surface_at(grid, x, z)
			if not face["rock"]:
				continue
			var normal: Vector3 = face["normal"]
			var out := Vector3(normal.x, 0.0, normal.z).normalized()
			if out.length() < 0.5:
				continue
			# The slab's long side runs along the face, its depth out of it.
			var along := Vector3.UP.cross(out).normalized()
			var size := Vector3(rng.randf_range(4.0, 9.0), rng.randf_range(1.2, 3.0), rng.randf_range(2.0, 3.5))
			var basis := Basis(along * size.x, Vector3.UP * size.y, out * size.z)
			var at := Vector3(x, grid.height_at(x, z), z) + out * size.z * 0.12
			batch.add("outcrop", Transform3D(basis, at), (face["color"] as Color).darkened(rng.randf_range(-0.06, 0.12)))


## Reeds along the banks of each river.
static func _reeds(batch: Batch, grid: Canyon.Grid, map_def: Dictionary, rng: RandomNumberGenerator, amount: float) -> void:
	for river: Dictionary in map_def.get("rivers", []):
		var points: Array = river["points"]
		var half := float(river["width"]) * 0.5
		for k in points.size() - 1:
			var a := Vector2(float(points[k][0]), float(points[k][1]))
			var b := Vector2(float(points[k + 1][0]), float(points[k + 1][1]))
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x)
			var s := 0.0
			while s < a.distance_to(b):
				s += rng.randf_range(1.5, 3.5) / amount
				if _patch(a.x + dir.x * s, a.y + dir.y * s, 30.0, 6.1) < 0.22:
					continue
				for bank in [-1.0, 1.0]:
					var p := a + dir * s + side * float(bank) * (half + rng.randf_range(0.4, 3.5))
					if absf(p.x) > grid.half_x() - 4.0 or absf(p.y) > grid.half_z() - 4.0 or _blocked(grid, p.x, p.y, 0.5) or _in_river(map_def, p, 0.3):
						continue
					var ground := Terrain.surface_at(grid, p.x, p.y)
					if ground["rock"]:
						continue
					batch.add("reeds", _place_on(grid, p.x, p.y, rng, rng.randf_range(0.8, 1.3), Vector3.UP), Color("#6f8f4a").darkened(rng.randf_range(0.0, 0.2)))


## Whether a point is in a river's water (or within `margin` of it), on any stretch of any river.
static func _in_river(map_def: Dictionary, p: Vector2, margin: float) -> bool:
	for river: Dictionary in map_def.get("rivers", []):
		var line: Array = river["points"]
		var reach := float(river["width"]) * 0.5 + margin
		for k in line.size() - 1:
			var a := Vector2(float(line[k][0]), float(line[k][1]))
			var b := Vector2(float(line[k + 1][0]), float(line[k + 1][1]))
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < reach:
				return true
	return false


## A few smaller stones broken off round the foot of each boulder.
static func _boulder_rubble(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator) -> void:
	for k in grid.boulders.size():
		var box: AABB = grid.boulders[k]
		var tone := Color(Terrain.BOULDER_TANS[k % Terrain.BOULDER_TANS.size()])
		for n in rng.randi_range(2, 5):
			var side := rng.randi() % 4
			var t := rng.randf()
			var out := rng.randf_range(0.3, 1.4)
			var x: float
			var z: float
			match side:
				0:
					x = lerpf(box.position.x, box.end.x, t)
					z = box.position.z - out
				1:
					x = lerpf(box.position.x, box.end.x, t)
					z = box.end.z + out
				2:
					x = box.position.x - out
					z = lerpf(box.position.z, box.end.z, t)
				_:
					x = box.end.x + out
					z = lerpf(box.position.z, box.end.z, t)
			batch.add("rubble", _place_on(grid, x, z, rng, rng.randf_range(0.4, 1.1), Vector3.UP), tone.darkened(rng.randf_range(0.0, 0.18)))


## A box piece (a window, a ledge, a rooftop unit) from its lowest corner and size.
static func _box_piece(batch: Batch, lo: Vector3, size: Vector3, color: Color) -> void:
	batch.add("box", Transform3D(Basis.from_scale(size), lo + size * 0.5), color)


## Dresses one building: rows of windows on each face (punched windows on low buildings, glass
## bands between pillars on taller ones), a ledge at each floor, a door, a parapet round the roof
## and machinery on it. On an overgrown map, vines climb the walls and moss covers the roofs.
static func _building(batch: Batch, box: AABB, wall: Color, rng: RandomNumberGenerator, overgrown: bool) -> void:
	var base := box.position.y + 1.0
	var top := box.end.y
	var tall := top - base
	if tall < 3.0:
		return
	var floor_h := 4.0
	var floors := maxi(1, floori(tall / floor_h))
	var style := rng.randi() % 3 if floors > 3 else 0
	var trim := wall.darkened(0.22)
	var proud := 0.12
	# Each face: its corner at the left as seen from outside, the direction along it, its outward normal and width.
	var faces := [
		[Vector3(box.position.x, 0, box.position.z), Vector3.RIGHT, Vector3.FORWARD, box.size.x],
		[Vector3(box.end.x, 0, box.end.z), Vector3.LEFT, Vector3.BACK, box.size.x],
		[Vector3(box.position.x, 0, box.end.z), Vector3.FORWARD, Vector3.LEFT, box.size.z],
		[Vector3(box.end.x, 0, box.position.z), Vector3.BACK, Vector3.RIGHT, box.size.z],
	]
	var door_face := rng.randi() % 4
	for f in faces.size():
		var face: Array = faces[f]
		var corner: Vector3 = face[0]
		var along: Vector3 = face[1]
		var out: Vector3 = face[2]
		var width: float = face[3]
		if width < 4.0:
			continue
		var columns := maxi(1, floori((width - 1.0) / 3.4))
		var pitch := (width - 1.0) / float(columns)
		for fl in floors:
			var y := base + float(fl) * floor_h
			if fl > 0:
				# A ledge along the face at each floor.
				_face_box(batch, corner, along, out, 0.0, width, y - 0.15, 0.3, 0.28, trim)
			if style == 0 or fl == 0:
				for c in columns:
					var at := 0.5 + pitch * (float(c) + 0.5)
					if fl == 0 and f == door_face and c == columns / 2:
						_face_box(batch, corner, along, out, at - 1.1, 2.2, y, 3.0, proud, DOOR)
						_face_box(batch, corner, along, out, at - 1.5, 3.0, y + 3.0, 0.3, 0.5, trim)
						continue
					var lit := ((c * 7 + fl * 13 + f * 5) % 9) == 0
					_face_box(batch, corner, along, out, at - pitch * 0.28, pitch * 0.56, y + 1.2, 1.9, proud, GLASS_LIT if lit else GLASS)
					_face_box(batch, corner, along, out, at - pitch * 0.32, pitch * 0.64, y + 1.05, 0.15, proud + 0.12, trim)
			else:
				# A band of glass the length of the face.
				_face_box(batch, corner, along, out, 0.4, width - 0.8, y + 1.0, 2.3 if style == 1 else 3.2, proud * 0.5, GLASS if (fl + f) % 4 else GLASS_LIT)
		if style != 0 and floors > 1:
			# Pillars up the face between the glass, standing proud of it.
			for c in columns + 1:
				var at := 0.5 + pitch * float(c)
				_face_box(batch, corner, along, out, at - 0.3, 0.6, base + floor_h, tall - floor_h, proud + 0.18, wall.lightened(0.06))
		if overgrown and rng.randf() < 0.7:
			for v in rng.randi_range(1, 3):
				var at := rng.randf_range(0.5, width - 1.5)
				var reach := tall * rng.randf_range(0.3, 0.95)
				_face_box(batch, corner, along, out, at, rng.randf_range(0.8, 2.2), base, reach, proud + 0.25, VINE.darkened(rng.randf_range(0.0, 0.25)))
	# A parapet round the roof.
	var lo := box.position
	var hi := box.end
	_box_piece(batch, Vector3(lo.x, top, lo.z), Vector3(box.size.x, 0.9, 0.4), trim)
	_box_piece(batch, Vector3(lo.x, top, hi.z - 0.4), Vector3(box.size.x, 0.9, 0.4), trim)
	_box_piece(batch, Vector3(lo.x, top, lo.z), Vector3(0.4, 0.9, box.size.z), trim)
	_box_piece(batch, Vector3(hi.x - 0.4, top, lo.z), Vector3(0.4, 0.9, box.size.z), trim)
	if overgrown:
		_box_piece(batch, Vector3(lo.x + 0.4, top, lo.z + 0.4), Vector3(box.size.x - 0.8, 0.12, box.size.z - 0.8), MOSS.darkened(rng.randf_range(0.0, 0.2)))
		# Fallen masonry heaped against the walls.
		if base < box.position.y + 1.5:
			for n in rng.randi_range(1, 3):
				var t := rng.randf()
				var face := rng.randi() % 4
				var x := lerpf(lo.x, hi.x, t) if face < 2 else (lo.x - 0.8 if face == 2 else hi.x + 0.8)
				var z := lerpf(lo.z, hi.z, t) if face >= 2 else (lo.z - 0.8 if face == 0 else hi.z + 0.8)
				batch.add("rubble", Transform3D(_turned(rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.8, 1.8)), Vector3(x, base - 0.1, z)), wall.darkened(rng.randf_range(0.05, 0.25)))
	# Machinery on the roof: boxes, a tank, an aerial.
	var room := Vector2(box.size.x - 3.0, box.size.z - 3.0)
	if room.x > 3.0 and room.y > 3.0:
		for n in rng.randi_range(1, 3):
			var size := Vector3(rng.randf_range(1.5, minf(4.0, room.x * 0.5)), rng.randf_range(1.0, 2.2), rng.randf_range(1.5, minf(4.0, room.y * 0.5)))
			var at := Vector3(rng.randf_range(lo.x + 1.5, hi.x - 1.5 - size.x), top, rng.randf_range(lo.z + 1.5, hi.z - 1.5 - size.z))
			_box_piece(batch, at, size, METAL.darkened(rng.randf_range(0.0, 0.25)))
			_box_piece(batch, at + Vector3(size.x * 0.2, size.y, size.z * 0.2), Vector3(size.x * 0.6, 0.15, size.z * 0.6), METAL.darkened(0.4))
		if rng.randf() < 0.4:
			var at := Vector3(rng.randf_range(lo.x + 2.0, hi.x - 2.0), top, rng.randf_range(lo.z + 2.0, hi.z - 2.0))
			batch.add("barrel", Transform3D(Basis.from_scale(Vector3(2.2, 2.6, 2.2)), at + Vector3(0, 1.4, 0)), METAL.lightened(0.1))
			_box_piece(batch, at + Vector3(-0.9, 0, -0.9), Vector3(0.2, 1.4, 0.2), METAL.darkened(0.3))
			_box_piece(batch, at + Vector3(0.7, 0, 0.7), Vector3(0.2, 1.4, 0.2), METAL.darkened(0.3))
		if tall > 20.0 and rng.randf() < 0.5:
			var at := Vector3(rng.randf_range(lo.x + 1.0, hi.x - 1.0), top, rng.randf_range(lo.z + 1.0, hi.z - 1.0))
			_box_piece(batch, at, Vector3(0.15, rng.randf_range(4.0, 8.0), 0.15), METAL.darkened(0.35))


## A box laid on a building's face: `from` metres along it, `span` wide, from height `y` up `height`,
## standing `depth` out from the wall.
static func _face_box(batch: Batch, corner: Vector3, along: Vector3, out: Vector3, from: float, span: float, y: float, height: float, depth: float, color: Color) -> void:
	var start := corner + along * from
	var end := corner + along * (from + span) + out * depth
	var lo := Vector3(minf(start.x, end.x), y, minf(start.z, end.z))
	var size := Vector3(maxf(absf(end.x - start.x), 0.05), height, maxf(absf(end.z - start.z), 0.05))
	batch.add("panel", Transform3D(Basis.from_scale(size), lo + size * 0.5), color)


## Crates, barrels and bins along the foot of the town's buildings, out of the way of the streets.
static func _street_clutter(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator, amount: float) -> void:
	for box: AABB in grid.buildings:
		if box.position.y + 1.0 > grid.height_at(box.get_center().x, box.get_center().z) + 2.0:
			continue  # a block on a roof
		for n in floori(rng.randf_range(0.0, 3.0) * amount + 0.5):
			var side := rng.randi() % 4
			var t := rng.randf_range(0.1, 0.9)
			var x := lerpf(box.position.x, box.end.x, t) if side < 2 else (box.position.x - 1.2 if side == 2 else box.end.x + 1.2)
			var z := lerpf(box.position.z, box.end.z, t) if side >= 2 else (box.position.z - 1.2 if side == 0 else box.end.z + 1.2)
			var ground := grid.height_at(x, z)
			if rng.randf() < 0.55:
				var size := rng.randf_range(1.0, 1.6)
				batch.add("box", Transform3D(_turned(rng.randf() * 0.5, Vector3.ONE * size), Vector3(x, ground + size * 0.5, z)), CRATE_TONES[rng.randi() % CRATE_TONES.size()])
				if rng.randf() < 0.3:
					var small := size * 0.7
					batch.add("box", Transform3D(_turned(rng.randf(), Vector3.ONE * small), Vector3(x, ground + size + small * 0.5, z)), CRATE_TONES[rng.randi() % CRATE_TONES.size()])
			else:
				batch.add("barrel", Transform3D(Basis.from_scale(Vector3(0.9, 1.2, 0.9)), Vector3(x, ground + 0.6, z)), CRATE_TONES[rng.randi() % CRATE_TONES.size()].darkened(0.1))


## Kerbs along both edges of each road and street lamps beside it; on an overgrown map, weeds in
## the cracks along the edges and dark cracks across the tarmac.
static func _road_dressing(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator, overgrown: bool) -> void:
	var kerb := Color("#a7a49c")
	var pole := Color("#4c5156")
	var lamp := Color("#fff3d0", 0.0)
	for rd: Dictionary in grid.roads:
		var points: Array[Vector2] = rd["points"]
		var half := float(rd["width"]) * 0.5
		var walked := 0.0
		for k in points.size() - 1:
			var a := points[k]
			var b := points[k + 1]
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x)
			var yaw := atan2(dir.x, dir.y)
			var length := a.distance_to(b)
			var s := 0.0
			while s < length:
				var step := minf(4.0, length - s)
				var mid := a + dir * (s + step * 0.5)
				for edge in [-1.0, 1.0]:
					var at := mid + side * float(edge) * (half + 0.2)
					if absf(at.x) > grid.half_x() - 2.0 or absf(at.y) > grid.half_z() - 2.0:
						continue
					var y := grid.height_at(at.x, at.y)
					batch.add("panel", Transform3D(_turned(yaw, Vector3(0.45, 0.4, step + 0.05)), Vector3(at.x, y + 0.12, at.y)), kerb.darkened(rng.randf_range(0.0, 0.08)))
					if overgrown and rng.randf() < 0.35:
						var weed := mid + side * float(edge) * (half - rng.randf_range(0.2, 1.2)) + dir * rng.randf_range(-1.5, 1.5)
						batch.add("grass", Transform3D(_turned(rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.7, 1.3)), Vector3(weed.x, grid.height_at(weed.x, weed.y) + 0.15, weed.y)), Color("#5f8a3c").darkened(rng.randf_range(0.0, 0.2)))
				# A street lamp every 36 m, sides taking turns.
				var here := walked + s
				if fmod(here, 36.0) < 4.0 and here > 6.0:
					var edge := 1.0 if fmod(here, 72.0) < 36.0 else -1.0
					var foot := mid + side * edge * (half + 1.6)
					if absf(foot.x) < grid.half_x() - 4.0 and absf(foot.y) < grid.half_z() - 4.0 and not _blocked_buildings(grid, foot.x, foot.y, 1.0):
						var y := grid.height_at(foot.x, foot.y)
						var tall := 8.0
						var inward := Vector3(-side.x * edge, 0.0, -side.y * edge)
						_box_piece(batch, Vector3(foot.x - 0.15, y, foot.y - 0.15), Vector3(0.3, tall, 0.3), pole)
						var arm_mid := Vector3(foot.x, y + tall - 0.1, foot.y) + inward * 1.1
						batch.add("panel", Transform3D(_turned(yaw, Vector3(2.4, 0.2, 0.2)), arm_mid), pole)
						batch.add("panel", Transform3D(_turned(yaw, Vector3(0.8, 0.25, 0.5)), Vector3(foot.x, y + tall - 0.35, foot.y) + inward * 2.1), lamp)
				# Cracks across an old road.
				if overgrown and rng.randf() < 0.3:
					var crack := mid + side * rng.randf_range(-half * 0.6, half * 0.6)
					var turn := yaw + rng.randf_range(-0.8, 0.8) + PI * 0.5
					batch.add("panel", Transform3D(_turned(turn, Vector3(0.18, 0.04, rng.randf_range(2.0, 6.0))), Vector3(crack.x, grid.height_at(crack.x, crack.y) + 0.17, crack.y)), Color("#2f312d"))
				s += step
			walked += length


## A basis turned `yaw` about the vertical, then stretched by `scale` along its own axes.
static func _turned(yaw: float, scale: Vector3) -> Basis:
	return Basis(Vector3.UP, yaw) * Basis.from_scale(scale)


static func _blocked_buildings(grid: Canyon.Grid, x: float, z: float, margin: float) -> bool:
	for box: AABB in grid.buildings:
		if x > box.position.x - margin and x < box.end.x + margin and z > box.position.z - margin and z < box.end.z + margin:
			return true
	return false


## Stands of pines and scattered stones on the flat land beyond a map's sides, thinning out with
## distance, so the horizon is not bare.
static func _woods_beyond(batch: Batch, grid: Canyon.Grid, rng: RandomNumberGenerator, amount: float, cliff_line: Callable) -> void:
	var hx := grid.half_x()
	var hz := grid.half_z()
	var reach := 1200.0
	var spacing := 40.0 / sqrt(amount)
	var greens := [Color("#2f6b34"), Color("#3a7d3c"), Color("#28592c"), Color("#35703a")]
	var z := -hz - reach
	while z < hz + reach:
		var x := -hx - reach
		while x < hx + reach:
			var px := x + rng.randf() * spacing
			var pz := z + rng.randf() * spacing
			x += spacing
			var outside := maxf(absf(px) - hx, absf(pz) - hz)
			if outside < 30.0:
				continue
			# Woods in patches, thinning with distance.
			if _patch(px, pz, 140.0, 3.3) < 0.45 + outside / reach * 0.35 or rng.randf() < 0.25:
				continue
			var y: float = cliff_line.call(Vector2(px, pz)) if cliff_line.is_valid() else 0.0
			if y < -0.5:
				continue  # on the cliff's face
			var tall := rng.randf_range(14.0, 26.0)
			batch.add("pine", Transform3D(_turned(rng.randf() * TAU, Vector3.ONE * tall), Vector3(px, y - 0.4, pz)), greens[rng.randi() % greens.size()])
		z += spacing


## Clouds drifting high over the map and out to the horizon.
static func _clouds(batch: Batch, half: float, rng: RandomNumberGenerator) -> void:
	var reach := half + 2200.0
	for n in 70:
		var at := Vector3(rng.randf_range(-reach, reach), rng.randf_range(420.0, 700.0), rng.randf_range(-reach, reach))
		var size := rng.randf_range(40.0, 110.0)
		batch.add("cloud", Transform3D(_turned(rng.randf() * TAU, Vector3(size * rng.randf_range(1.2, 2.0), size * 0.45, size)), at), CLOUD.darkened(rng.randf_range(0.0, 0.06)))


## Hazy mountain ranges far out on the horizon, all the way round, so the land does not simply
## stop at a flat edge. Tinted from the map's ground towards the sky's pale horizon blue.
static func _far_ranges(batch: Batch, grid: Canyon.Grid, map_def: Dictionary, rng: RandomNumberGenerator) -> void:
	var rock: Array = Terrain._style.get("rock", Canyon.ROCK_TANS)
	var haze := Color("#a9c6d8")
	var half := maxf(grid.half_x(), grid.half_z())
	var n := 46
	for k in n:
		var angle := TAU * (float(k) + rng.randf_range(-0.3, 0.3)) / float(n)
		var far := half + rng.randf_range(1900.0, 2600.0)
		var at := Vector3(sin(angle) * far, -20.0, cos(angle) * far)
		var wide := rng.randf_range(380.0, 720.0)
		var tall := rng.randf_range(140.0, 360.0)
		var tone := Color(rock[rng.randi() % rock.size()]).lerp(haze, rng.randf_range(0.55, 0.72))
		# Face the long side towards the middle.
		batch.add("range", Transform3D(_turned(angle + PI * 0.5, Vector3(wide, tall, wide * 0.5)), at), tone)


# ------------------------------------------------------------------------- block maps

## Scenery for a map built from blocks: weeds and flowers pushing up along the foot of walls on a
## green floor, grit on a grey one, and clouds overhead (none under a dome). No crates: the editor
## has solid crate blocks, and a crate you can walk through would mislead.
static func build_blocks(parent: Node3D, map_def: Dictionary) -> Batch:
	if not enabled():
		return null
	var scale := quality_scale()
	var batch := Batch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(map_def.get("id", "blocks"))) & 0x7fffffff
	var taken := {}
	for block: Array in map_def.get("blocks", []):
		if BlockMap.block_def(str(block[0])).is_empty():
			continue
		for c: Vector3i in BlockMap.cells_of(block):
			if c.y == 0:
				taken[Vector2i(c.x, c.z)] = true
	var floor_tone: Color = BlockMap.floor_tones(map_def)[0]
	var green := _is_green(floor_tone)
	var size := BlockMap.grid_size(map_def)
	var c := BlockMap.cell()
	for k in size.y:
		for i in size.x:
			if taken.has(Vector2i(i, k)) or not BlockMap.cell_inside(map_def, i, k):
				continue
			# More along the foot of blocks, where weeds would take hold.
			var edges := 0
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if taken.has(Vector2i(i, k) + d):
					edges += 1
			var count := floori((0.6 + 1.6 * float(edges)) * scale.x + rng.randf())
			var centre := BlockMap.cell_centre(map_def, i, k)
			for n in count:
				var at := centre + Vector3(rng.randf_range(-c * 0.48, c * 0.48), 0.0, rng.randf_range(-c * 0.48, c * 0.48))
				var turn := Basis(Vector3.UP, rng.randf() * TAU)
				var pick := rng.randf()
				if green:
					if pick < 0.6:
						batch.add("grass", Transform3D(turn.scaled(Vector3.ONE * rng.randf_range(1.0, 1.8)), at), floor_tone.lightened(rng.randf_range(0.0, 0.12)))
					elif pick < 0.75:
						batch.add("flowers", Transform3D(turn.scaled(Vector3.ONE * rng.randf_range(1.1, 1.6)), at), FLOWER_TONES[rng.randi() % FLOWER_TONES.size()])
					elif pick < 0.9:
						batch.add("shrub", Transform3D(turn.scaled(Vector3.ONE * rng.randf_range(0.8, 1.4)), at), floor_tone.darkened(rng.randf_range(0.05, 0.2)))
					else:
						batch.add("pebbles", Transform3D(turn.scaled(Vector3.ONE * rng.randf_range(0.8, 1.3)), at), Color("#a39e94"))
				else:
					if pick < 0.55:
						batch.add("pebbles", Transform3D(turn.scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)), at), floor_tone.darkened(rng.randf_range(0.15, 0.3)))
					elif pick < 0.75 and edges > 0:
						batch.add("grass", Transform3D(turn.scaled(Vector3.ONE * rng.randf_range(0.7, 1.2)), at), Color("#6f8a4a").darkened(rng.randf_range(0.0, 0.15)))
	if not BlockMap.is_round(map_def):
		var h := BlockMap.half_extent(map_def)
		_clouds(batch, maxf(h.x, h.y), rng)
	batch.commit(parent, scale.y)
	return batch


# ------------------------------------------------------------------------- the pieces

## The material for a kind: the piece's own vertex colours, tinted by each copy's colour where the
## vertex's alpha is 1 (stems keep their green under a flower's colour).
static func material_for(kind: String) -> ShaderMaterial:
	var two_sided: bool = KINDS[kind][1]
	var sway := kind in ["grass", "dry_grass", "flowers", "dry_bush", "reeds", "shrub"]
	var key := ("two" if two_sided else "one") + ("_sway" if sway else "")
	if kind == "cloud":
		key = "cloud"
	if not _materials.has(key):
		var mode := "cull_disabled" if two_sided else "cull_back"
		var move := ""
		if sway:
			# Wind: the higher up a piece a point is, the further it leans, in slow gusts that roll
			# across the map (each piece's phase comes from where it stands).
			move = """
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float gust = sin(TIME * 1.3 + at.x * 0.05 + at.z * 0.03) * 0.6 + sin(TIME * 2.9 + at.x * 0.11) * 0.25;
	float lean = max(VERTEX.y, 0.0) * max(VERTEX.y, 0.0) * 0.12 * gust;
	VERTEX.x += lean;
	VERTEX.z += lean * 0.5;"""
		elif key == "cloud":
			# Clouds drift slowly to and fro, so the sky is never quite still.
			move = """
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 drift = vec3(sin(TIME * 0.006 + at.z * 0.002) * 160.0, 0.0, cos(TIME * 0.004 + at.x * 0.002) * 60.0);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * drift;
	// Lit evenly from above, so a cloud is bright by day and dim at night, never dark underneath.
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * vec3(0.0, 1.0, 0.0));"""
		var shader := Shader.new()
		shader.code = """shader_type spatial;
render_mode %s;
varying vec3 tint;
varying float glow;
void vertex() {
	tint = mix(COLOR.rgb, COLOR.rgb * INSTANCE_CUSTOM.rgb, COLOR.a);
	// The colours are sRGB: turn them linear where the renderer works in linear light.
	if (!OUTPUT_IS_SRGB) {
		tint = mix(pow((tint + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), tint * (1.0 / 12.92), lessThan(tint, vec3(0.04045)));
	}
	// A copy whose colour has alpha below 1 glows (lamps, lit windows).
	glow = 1.0 - INSTANCE_CUSTOM.a;%s
}
void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	// A little deeper than the flat colours were, to sit in the textured ground's tones.
	ALBEDO = tint * 0.78;
	ROUGHNESS = 1.0;
	// Leaves and blades: little shine, so the sky does not wash them out.
	SPECULAR = 0.1;
	EMISSION = tint * glow * 1.5;
}
""" % [mode, move]
		var material := ShaderMaterial.new()
		material.shader = shader
		_materials[key] = material
	return _materials[key]


## The mesh for a kind, built once.
static func mesh_for(kind: String) -> ArrayMesh:
	if not _meshes.has(kind):
		var b := _Builder.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(kind)
		match kind:
			"grass":
				_blades(b, rng, 5, 0.9, 0.11, 0.55)
			"dry_grass":
				_blades(b, rng, 6, 0.7, 0.08, 0.85)
			"flowers":
				_blades(b, rng, 5, 0.6, 0.06, 0.4, Color(0.32, 0.5, 0.22, 0.0))
				for n in 4:
					var a := TAU * float(n) / 4.0 + rng.randf() * 0.6
					var at := Vector3(cos(a) * 0.22, 0.0, sin(a) * 0.22)
					var top := at + Vector3(0, rng.randf_range(0.55, 0.8), 0)
					b.blade(at, top, 0.025, Color(0.28, 0.45, 0.2, 0.0), Color(0.34, 0.55, 0.25, 0.0))
					b.lump(top, Vector3(0.14, 0.09, 0.14), rng, Color(1, 1, 1, 1), 0.0, true)
			"pebbles":
				for n in 4:
					var a := rng.randf() * TAU
					var r := rng.randf_range(0.05, 0.5)
					var s := rng.randf_range(0.14, 0.32)
					b.lump(Vector3(cos(a) * r, s * 0.25, sin(a) * r), Vector3(s, s * 0.6, s * rng.randf_range(0.8, 1.2)), rng, Color(1, 1, 1, 1), 0.25, true)
			"stone":
				b.lump(Vector3(0, 0.25, 0), Vector3(0.9, 0.6, 0.75), rng, Color(1, 1, 1, 1), 0.3)
				b.lump(Vector3(0.45, 0.1, 0.2), Vector3(0.35, 0.25, 0.3), rng, Color(0.9, 0.9, 0.9, 1), 0.3, true)
			"rubble":
				b.lump(Vector3(0, 0.3, 0), Vector3(1.0, 0.75, 0.85), rng, Color(1, 1, 1, 1), 0.35)
				b.lump(Vector3(-0.55, 0.12, 0.3), Vector3(0.45, 0.3, 0.4), rng, Color(0.92, 0.92, 0.92, 1), 0.35)
				b.lump(Vector3(0.4, 0.1, -0.45), Vector3(0.35, 0.25, 0.3), rng, Color(0.85, 0.85, 0.85, 1), 0.35, true)
			"shrub":
				for n in 4:
					var a := TAU * float(n) / 4.0 + rng.randf()
					var r := 0.0 if n == 0 else 0.45
					var s := rng.randf_range(0.7, 1.0) if n == 0 else rng.randf_range(0.5, 0.75)
					b.lump(Vector3(cos(a) * r, s * 0.45, sin(a) * r), Vector3(s, s * 0.8, s), rng, Color(1, 1, 1, 1).darkened(0.08 * n), 0.22, n > 0)
			"dry_bush":
				for n in 9:
					var a := TAU * float(n) / 9.0 + rng.randf() * 0.5
					var top := Vector3(cos(a) * rng.randf_range(0.35, 0.7), rng.randf_range(0.45, 0.9), sin(a) * rng.randf_range(0.35, 0.7))
					b.blade(Vector3.ZERO, top, 0.05, Color(0.8, 0.8, 0.8, 1), Color(1, 1, 1, 1))
					b.blade(top * 0.6, top * 0.6 + Vector3(rng.randf_range(-0.25, 0.25), 0.25, rng.randf_range(-0.25, 0.25)), 0.03, Color(0.9, 0.9, 0.9, 1), Color(1, 1, 1, 1))
			"reeds":
				_blades(b, rng, 9, 2.4, 0.08, 0.18)
				for n in 3:
					var a := rng.randf() * TAU
					var foot := Vector3(cos(a), 0, sin(a)) * 0.15
					var top := foot + Vector3(0, rng.randf_range(2.0, 2.6), 0)
					b.blade(foot, top, 0.04, Color(0.7, 0.7, 0.7, 1), Color(0.8, 0.8, 0.8, 1))
					b.lump(top + Vector3(0, -0.2, 0), Vector3(0.09, 0.4, 0.09), rng, Color(0.36, 0.25, 0.15, 0.0), 0.05, true)
			"outcrop":
				# A slab of rock jutting from a cliff: wide, flat-topped and jagged.
				b.lump(Vector3(0, 0, 0), Vector3(1.0, 0.45, 0.7), rng, Color(1, 1, 1, 1), 0.3)
				b.lump(Vector3(0.3, -0.18, 0.1), Vector3(0.55, 0.35, 0.5), rng, Color(0.88, 0.88, 0.88, 1), 0.3)
			"box", "panel":
				b.cuboid(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.5), Color(1, 1, 1, 1))
			"barrel":
				b.prism(Vector3(0, -0.5, 0), 0.5, 1.0, 8, Color(1, 1, 1, 1))
				b.prism(Vector3(0, -0.18, 0), 0.52, 0.06, 8, Color(0.75, 0.75, 0.75, 1))
				b.prism(Vector3(0, 0.18, 0), 0.52, 0.06, 8, Color(0.75, 0.75, 0.75, 1))
			"pine":
				var positions := PackedVector3Array()
				var normals := PackedVector3Array()
				var colors := PackedColorArray()
				Terrain._pine(positions, normals, colors, Vector3.ZERO, 1.0, 0.0, Color(1, 1, 1))
				for n in colors.size():
					# The trunk keeps its bark brown; the needles take each tree's green.
					var c := colors[n]
					colors[n] = Color(c.r, c.g, c.b, 0.0) if c.r < 0.5 and c.r > c.g else Color(c.r, c.g, c.b, 1.0)
				b.positions.append_array(positions)
				b.normals.append_array(normals)
				b.colors.append_array(colors)
			"range":
				# A ridge of three or four peaks, long along x.
				var peaks := 4
				var base := []
				for p in peaks:
					var x := -1.0 + 2.0 * (float(p) + 0.5) / float(peaks)
					var top := Vector3(x + rng.randf_range(-0.12, 0.12), rng.randf_range(0.55, 1.0), rng.randf_range(-0.15, 0.15))
					var w := 0.55
					var c := [Vector3(top.x - w, 0, -1), Vector3(top.x + w, 0, -1), Vector3(top.x + w, 0, 1), Vector3(top.x - w, 0, 1)]
					var shade := rng.randf_range(0.92, 1.0)
					for q in 4:
						var face := Color(shade, shade, shade, 1).darkened(0.08 * float(q % 2))
						b.tri(c[q], c[(q + 1) % 4], top, face, Vector3(top.x, 0.2, 0))
			"cloud":
				for n in 6:
					var at := Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.1, 0.3), rng.randf_range(-0.35, 0.35))
					var s := rng.randf_range(0.45, 0.8)
					b.lump(at, Vector3(s, s * 0.8, s), rng, Color(1, 1, 1, 1), 0.15)
				b.lump(Vector3(0, -0.25, 0), Vector3(1.7, 0.25, 0.9), rng, Color(0.9, 0.92, 0.95, 1), 0.05)
		_meshes[kind] = b.commit()
	return _meshes[kind]


## A tuft of `count` thin leaning blades about `tall` high.
static func _blades(b: _Builder, rng: RandomNumberGenerator, count: int, tall: float, width: float, lean: float, base_color := Color(0.72, 0.72, 0.72, 1.0)) -> void:
	for n in count:
		var a := TAU * float(n) / float(count) + rng.randf() * 0.7
		var at := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.0, 0.18)
		var h := tall * rng.randf_range(0.6, 1.2)
		var top := at + Vector3(cos(a) * lean * h * rng.randf_range(0.2, 0.6), h, sin(a) * lean * h * rng.randf_range(0.2, 0.6))
		var tip := Color(1, 1, 1, base_color.a) if base_color.a > 0.5 else Color(0.36, 0.56, 0.26, 0.0)
		b.blade(at, top, width, base_color, tip)


## Builds a small flat-shaded mesh triangle by triangle.
class _Builder extends RefCounted:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()

	## A triangle facing away from `inside` (or up, for one level with it).
	func tri(a: Vector3, b: Vector3, c: Vector3, color: Color, inside: Vector3) -> void:
		var normal := (b - a).cross(c - a).normalized()
		var middle := (a + b + c) / 3.0
		if normal.dot(middle - inside) < 0.0:
			normal = -normal
		# Godot's front faces wind clockwise as seen from outside.
		if (b - a).cross(c - a).dot(normal) > 0.0:
			positions.append_array([a, c, b])
		else:
			positions.append_array([a, b, c])
		normals.append_array([normal, normal, normal])
		colors.append_array([color, color, color])

	## A thin tapering blade from `base` to `top`, `width` wide at the foot.
	func blade(base: Vector3, top: Vector3, width: float, foot: Color, tip: Color) -> void:
		var up := (top - base).normalized()
		var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized() * width * 0.5
		var a := base - side
		var c := base + side
		# Lit as if facing up, like the ground it grows from: thin blades lit by their own facing
		# flicker between bright and black as they turn.
		var normal := Vector3.UP
		positions.append_array([a, top, c])
		normals.append_array([normal, normal, normal])
		colors.append_array([foot, tip, foot])

	## A lumpy low-poly blob (an octahedron with its corners pushed about, split once), `size`
	## across, centred on `at`. `rough` is how far the corners move, as a share of the size.
	## A rough blob. A coarse one (for small pieces) skips the split, at 8 faces instead of 32.
	func lump(at: Vector3, size: Vector3, rng: RandomNumberGenerator, color: Color, rough: float, coarse := false) -> void:
		var corners := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
		var faces := [[0, 2, 4], [4, 2, 1], [1, 2, 5], [5, 2, 0], [0, 4, 3], [4, 1, 3], [1, 5, 3], [5, 0, 3]]
		# Split each face in four, so the blob is rounder.
		var points: Array[Vector3] = []
		for corner: Vector3 in corners:
			points.append(corner)
		var mids := {}
		var split: Array = [] if not coarse else faces
		for face: Array in ([] if coarse else faces):
			var m: Array[int] = []
			for e in 3:
				var p: int = face[e]
				var q: int = face[(e + 1) % 3]
				var key := "%d_%d" % [mini(p, q), maxi(p, q)]
				if not mids.has(key):
					points.append(((points[p] + points[q]) * 0.5).normalized())
					mids[key] = points.size() - 1
				m.append(mids[key])
			split.append([face[0], m[0], m[2]])
			split.append([m[0], face[1], m[1]])
			split.append([m[2], m[1], face[2]])
			split.append([m[0], m[1], m[2]])
		var moved: Array[Vector3] = []
		for p: Vector3 in points:
			var r := 1.0 + rng.randf_range(-rough, rough)
			moved.append(at + Vector3(p.x * size.x, p.y * size.y, p.z * size.z) * 0.5 * r)
		for face: Array in split:
			var shade := color.darkened(rng.randf_range(0.0, 0.08))
			shade.a = color.a
			tri(moved[face[0]], moved[face[1]], moved[face[2]], shade, at)

	func cuboid(lo: Vector3, hi: Vector3, color: Color) -> void:
		var middle := (lo + hi) * 0.5
		var c := [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
			Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]
		for side: Array in [[4, 5, 6, 7], [0, 1, 2, 3], [0, 4, 7, 3], [1, 2, 6, 5], [0, 1, 5, 4], [3, 7, 6, 2]]:
			tri(c[side[0]], c[side[1]], c[side[2]], color, middle)
			tri(c[side[0]], c[side[2]], c[side[3]], color, middle)

	## An upright prism with `sides` sides, `radius` round and `height` tall, its foot at `base`.
	func prism(base: Vector3, radius: float, height: float, sides: int, color: Color) -> void:
		var middle := base + Vector3(0, height * 0.5, 0)
		for s in sides:
			var a0 := TAU * float(s) / float(sides)
			var a1 := TAU * float(s + 1) / float(sides)
			var b0 := base + Vector3(cos(a0), 0, sin(a0)) * radius
			var b1 := base + Vector3(cos(a1), 0, sin(a1)) * radius
			var t0 := b0 + Vector3(0, height, 0)
			var t1 := b1 + Vector3(0, height, 0)
			tri(b0, t0, b1, color, middle)
			tri(b1, t0, t1, color, middle)
			tri(t0, t1, base + Vector3(0, height, 0), color.lightened(0.05), middle)
			tri(b0, b1, base, color.darkened(0.2), middle)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh
