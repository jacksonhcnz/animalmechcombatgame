class_name BlockMap
extends RefCounted
## Maps built from blocks on a grid, as made in the map editor ("format": "blocks"). The block
## kinds are in data/blocks.json: each has a footprint in grid cells (`size`: cells across x, layers
## up, cells along z) and is drawn from boxes and wedges in metres about the middle of its footprint.
##
## A map lists its blocks as [kind, i, layer, k, turn]: (i, k) is the footprint's corner cell
## nearest -x/-z, `layer` how many layers up it stands and `turn` how many quarter turns it is
## rotated (anticlockwise seen from above). The grid is centred on the middle of the map; -z is north.
##
## The server and every client build the same world from the same list. Computer pilots walk the
## floor: anything standing in the way at ground level is blocked to them, decks high enough to
## walk under are not.

const CATALOG_PATH := "res://data/blocks.json"
const SHAPES: Array[String] = ["square", "round"]
const MIN_SIZE := 16
const MAX_SIZE := 228  # 1824 m across: the size of Crater Town
## A part standing at least this high off the floor, and starting below a mech's height, blocks
## computer pilots walking the floor.
const NAV_STEP := 1.2
const NAV_CLEAR := 7.0
const FLOOR_TONES: Array[String] = ["#9a9ea3", "#a3a7ac"]
const SEAM := Color("#868a8f")
const EDGE_WALL := 14.0

static var _catalog: Dictionary = {}
static var _by_id: Dictionary = {}


static func catalog() -> Dictionary:
	if _catalog.is_empty():
		_catalog = GameData.read_json(CATALOG_PATH)
		_by_id.clear()
		for block: Dictionary in _catalog.get("blocks", []):
			_by_id[str(block["id"])] = block
	return _catalog


static func block_def(kind: String) -> Dictionary:
	catalog()
	return _by_id.get(kind, {})


static func kinds() -> Array[String]:
	catalog()
	var result: Array[String] = []
	for block: Dictionary in _catalog.get("blocks", []):
		result.append(str(block["id"]))
	return result


## The floor's two checker tones: the map's own "floor" if it gives one (two colours, such as an
## overgrown green), otherwise grey.
static func floor_tones(map_def: Dictionary) -> Array[Color]:
	var tones: Variant = map_def.get("floor", FLOOR_TONES)
	if not (tones is Array and tones.size() == 2 and str(tones[0]).is_valid_html_color() and str(tones[1]).is_valid_html_color()):
		tones = FLOOR_TONES
	return [Color(str(tones[0])), Color(str(tones[1]))]


static func cell() -> float:
	return float(catalog().get("cell", 8.0))


static func layer() -> float:
	return float(catalog().get("layer", 4.0))


static func is_block_map(map_def: Dictionary) -> bool:
	return str(map_def.get("format", "")) == "blocks"


## A new empty map.
static func new_map(id: String, name: String, size: int = 48, shape: String = "square") -> Dictionary:
	var def := {"id": id, "name": name, "format": "blocks", "size": [size, size], "shape": shape, "blocks": []}
	return finish(def)


static func grid_size(map_def: Dictionary) -> Vector2i:
	var size: Array = map_def.get("size", [48, 48])
	return Vector2i(int(size[0]), int(size[1]))


## Half the map's width (x) and depth (z) in metres.
static func half_extent(map_def: Dictionary) -> Vector2:
	return Vector2(grid_size(map_def)) * cell() * 0.5


## The radius of a round map's floor (the smaller half extent).
static func radius(map_def: Dictionary) -> float:
	var h := half_extent(map_def)
	return minf(h.x, h.y)


static func is_round(map_def: Dictionary) -> bool:
	return str(map_def.get("shape", "square")) == "round"


## How high a round map's dome is.
static func dome_height(map_def: Dictionary) -> float:
	return clampf(radius(map_def) * 0.55, 60.0, 160.0)


## The footprint of a block kind turned `turn` quarter turns: cells across x, layers, cells along z.
static func footprint(kind: String, turn: int) -> Vector3i:
	var size: Array = block_def(kind).get("size", [1, 1, 1])
	var f := Vector3i(int(size[0]), int(size[1]), int(size[2]))
	if posmod(turn, 2) == 1:
		return Vector3i(f.z, f.y, f.x)
	return f


## Every grid cell (i, layer, k) a block takes up.
static func cells_of(block: Array) -> Array[Vector3i]:
	var f := footprint(str(block[0]), int(block[4]))
	var result: Array[Vector3i] = []
	for di in f.x:
		for dy in f.y:
			for dk in f.z:
				result.append(Vector3i(int(block[1]) + di, int(block[2]) + dy, int(block[3]) + dk))
	return result


## Whether a cell's middle is on the map's floor (inside the circle on a round map).
static func cell_inside(map_def: Dictionary, i: int, k: int) -> bool:
	var n := grid_size(map_def)
	if i < 0 or k < 0 or i >= n.x or k >= n.y:
		return false
	if not is_round(map_def):
		return true
	var c := cell_centre(map_def, i, k)
	return Vector2(c.x, c.z).length() <= radius(map_def) - cell() * 0.5


## The middle of cell (i, k) on the floor.
static func cell_centre(map_def: Dictionary, i: int, k: int) -> Vector3:
	var h := half_extent(map_def)
	return Vector3(-h.x + (float(i) + 0.5) * cell(), 0.0, -h.y + (float(k) + 0.5) * cell())


## The cell under a world position.
static func cell_at(map_def: Dictionary, p: Vector3) -> Vector2i:
	var h := half_extent(map_def)
	return Vector2i(int(floor((p.x + h.x) / cell())), int(floor((p.z + h.y) / cell())))


## Whether a block lies wholly on the map (and a spawn pad on the floor, not up on other blocks).
static func fits(map_def: Dictionary, block: Array) -> bool:
	var def := block_def(str(block[0]))
	if def.is_empty() or int(block[2]) < 0:
		return false
	if def.has("spawn") and int(block[2]) != 0:
		return false
	for c in cells_of(block):
		if not cell_inside(map_def, c.x, c.z) or c.y > 40:
			return false
	return true


## The block that mirrors this one end to end (north to south): the same kind (a spawn pad swaps
## ends), reflected in the line across the middle of the map.
static func mirror_of(map_def: Dictionary, block: Array) -> Array:
	var kind := str(block[0])
	var def := block_def(kind)
	if def.get("spawn", "") == "north":
		kind = "spawn_south"
	elif def.get("spawn", "") == "south":
		kind = "spawn_north"
	var turn := posmod(2 - int(block[4]), 4)
	var f := footprint(kind, turn)
	var k := grid_size(map_def).y - int(block[3]) - f.z
	return [kind, int(block[1]), int(block[2]), k, turn]


## Where a block stands: its footprint's middle at its base, turned.
static func block_transform(map_def: Dictionary, block: Array) -> Transform3D:
	var f := footprint(str(block[0]), int(block[4]))
	var h := half_extent(map_def)
	var origin := Vector3(-h.x + (float(block[1]) + f.x * 0.5) * cell(), float(block[2]) * layer(), -h.y + (float(block[3]) + f.z * 0.5) * cell())
	return Transform3D(Basis(Vector3.UP, float(block[4]) * PI * 0.5), origin)


static func tone_color(tone: String, at: Vector3, block: Array) -> Color:
	var tones: Dictionary = catalog().get("tones", {})
	if tone == "team":
		return Color(tones.get("north" if at.z < 0.0 else "south", "#888888"))
	if tone == "container":
		var list: Array = catalog().get("container_tones", ["#a8432f"])
		return Color(list[absi(int(block[1]) * 73 + int(block[3]) * 31 + int(block[2]) * 17) % list.size()])
	return Color(tones.get(tone, "#888888"))


## Whether a part is solid: mechs and shots hit it and computer pilots walk round it. A part with
## "solid": false (ferns, grass, hanging vines) is only drawn, and mechs walk through it.
static func is_solid(part: Dictionary) -> bool:
	return bool(part.get("solid", true))


## The world-space box round each part of a block (solid or not, in the order of its parts), for the
## computer pilots' map.
static func part_boxes(map_def: Dictionary, block: Array) -> Array[AABB]:
	var xf := block_transform(map_def, block)
	var result: Array[AABB] = []
	for part: Dictionary in block_def(str(block[0])).get("parts", []):
		var lo := _vec(part["min"])
		var hi := _vec(part["max"])
		var box := AABB(xf * lo, Vector3.ZERO)
		for x in [lo.x, hi.x]:
			for y in [lo.y, hi.y]:
				for z in [lo.z, hi.z]:
					box = box.expand(xf * Vector3(x, y, z))
		result.append(box)
	return result


## Draws one block into `into`, in world space (or about its own middle with `local`).
static func add_block(into: Geometry, map_def: Dictionary, block: Array, local: bool = false) -> void:
	var xf := Transform3D.IDENTITY if local else block_transform(map_def, block)
	var world_xf := block_transform(map_def, block)
	for part: Dictionary in block_def(str(block[0])).get("parts", []):
		var lo := _vec(part["min"])
		var hi := _vec(part["max"])
		var color := tone_color(str(part.get("tone", "concrete")), world_xf * ((lo + hi) * 0.5), block)
		if str(part.get("shape", "box")) == "wedge":
			into.wedge(xf, lo, hi, color, part.get("glow", false))
		else:
			into.box(xf, lo, hi, color, part.get("glow", false), is_solid(part))


static func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


# ---------------------------------------------------------------- the computer pilots' grid

## The grid the rest of the game asks about: flat floor, open where nothing stands in a walker's
## way, in cells half a block across.
static func rasterize(map_def: Dictionary) -> Canyon.Grid:
	var grid := Canyon.Grid.new()
	grid.cell = cell() * 0.5
	grid.depth = 0.0
	var h := half_extent(map_def)
	grid.x0 = -h.x
	grid.z0 = -h.y
	grid.nx = grid_size(map_def).x * 2
	grid.nz = grid_size(map_def).y * 2
	grid.raised.resize(grid.nx * grid.nz)
	grid.raised.fill(0)
	grid.nav_block = cell()
	grid.nav_open_share = 0.75
	if is_round(map_def):
		var r := radius(map_def) - 2.0
		for j in grid.nz:
			for i in grid.nx:
				var c := Vector2(grid.x0 + (i + 0.5) * grid.cell, grid.z0 + (j + 0.5) * grid.cell)
				if c.length() > r:
					grid.raised[j * grid.nx + i] = 1
	for block: Array in map_def.get("blocks", []):
		var parts: Array = block_def(str(block[0])).get("parts", [])
		if parts.is_empty():
			continue
		var boxes := part_boxes(map_def, block)
		for n in boxes.size():
			var box := boxes[n]
			if not is_solid(parts[n]) or box.end.y < NAV_STEP or box.position.y > NAV_CLEAR:
				continue
			var i0 := maxi(0, int(floor((box.position.x - grid.x0) / grid.cell + 0.15)))
			var i1 := mini(grid.nx - 1, int(ceil((box.end.x - grid.x0) / grid.cell - 0.15)) - 1)
			var j0 := maxi(0, int(floor((box.position.z - grid.z0) / grid.cell + 0.15)))
			var j1 := mini(grid.nz - 1, int(ceil((box.end.z - grid.z0) / grid.cell - 0.15)) - 1)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					grid.raised[j * grid.nx + i] = 1
	grid.levels = LevelNav.build(map_def)
	return grid


# ---------------------------------------------------------------- spawns and checks

## Fills in what the game reads from a map file but the editor does not set by hand: the spawn
## points (from the spawn pads) and how high flyers may go. Returns the map.
static func finish(map_def: Dictionary) -> Dictionary:
	var spawns := {"north": {"facing": "south", "points": []}, "south": {"facing": "north", "points": []}}
	for block: Array in map_def.get("blocks", []):
		var end := str(block_def(str(block[0])).get("spawn", ""))
		if end == "":
			continue
		var centre := block_transform(map_def, block).origin
		for offset: Vector2 in [Vector2(-6, -6), Vector2(6, -6), Vector2(-6, 6), Vector2(6, 6)]:
			spawns[end]["points"].append([centre.x + offset.x, centre.z + offset.y, centre.y + 0.2])
	map_def["spawns"] = spawns
	map_def["altitude_limit"] = dome_height(map_def) - 15.0 if is_round(map_def) else Arena.MATCH_ALTITUDE_LIMIT
	return map_def


## Problems that stop a map being played, empty if it is fine.
static func validate(map_def: Dictionary, tag: String) -> Array[String]:
	var p: Array[String] = []
	var n := grid_size(map_def)
	if n.x < MIN_SIZE or n.y < MIN_SIZE or n.x > MAX_SIZE or n.y > MAX_SIZE:
		p.append("%s: size must be %d to %d cells each way" % [tag, MIN_SIZE, MAX_SIZE])
		return p
	if not SHAPES.has(str(map_def.get("shape", "square"))):
		p.append("%s: shape must be square or round" % tag)
	if map_def.has("floor"):
		var floor_def: Variant = map_def["floor"]
		if not (floor_def is Array and floor_def.size() == 2 and str(floor_def[0]).is_valid_html_color() and str(floor_def[1]).is_valid_html_color()):
			p.append("%s: floor must be two colours, such as [\"#7d8a6a\", \"#84916f\"]" % tag)
	var taken := {}
	for block: Variant in map_def.get("blocks", []):
		if not (block is Array and block.size() == 5):
			p.append("%s: every block is [kind, i, layer, k, turn]" % tag)
			continue
		if block_def(str(block[0])).is_empty():
			p.append("%s: unknown block kind '%s'" % [tag, block[0]])
			continue
		if not fits(map_def, block):
			p.append("%s: block %s is off the map" % [tag, block])
			continue
		for c in cells_of(block):
			if taken.has(c):
				p.append("%s: blocks overlap at cell %s" % [tag, c])
				break
			taken[c] = true
	return p


## Problems with the catalog in data/blocks.json.
static func validate_catalog() -> Array[String]:
	var p: Array[String] = []
	var data := catalog()
	if float(data.get("cell", 0)) <= 0.0 or float(data.get("layer", 0)) <= 0.0:
		p.append("blocks.json: cell and layer must be above 0")
	var categories: Array = data.get("categories", [])
	var tones: Dictionary = data.get("tones", {})
	var seen := {}
	for block: Dictionary in data.get("blocks", []):
		var id := str(block.get("id", ""))
		var tag := "blocks.json: %s" % id
		if id == "" or seen.has(id):
			p.append("blocks.json: every block needs its own id (%s)" % id)
		seen[id] = true
		if not categories.has(block.get("category", "")):
			p.append("%s: category must be one of %s" % [tag, categories])
		var size: Variant = block.get("size")
		if not (size is Array and size.size() == 3 and int(size[0]) >= 1 and int(size[1]) >= 1 and int(size[2]) >= 1):
			p.append("%s: size must be [cells x, layers, cells z], each at least 1" % tag)
			continue
		var room := Vector3(float(size[0]) * cell() * 0.5, float(size[1]) * layer(), float(size[2]) * cell() * 0.5)
		var parts: Variant = block.get("parts")
		if not (parts is Array and not parts.is_empty()):
			p.append("%s: needs parts" % tag)
			continue
		for part: Dictionary in parts:
			var tone := str(part.get("tone", ""))
			if not (tones.has(tone) or tone == "team" or tone == "container"):
				p.append("%s: unknown tone '%s'" % [tag, tone])
			if not ["box", "wedge"].has(str(part.get("shape", ""))):
				p.append("%s: a part's shape must be box or wedge" % tag)
			if part.has("solid") and not (part["solid"] is bool and (part["solid"] or part.get("shape", "") == "box")):
				p.append("%s: solid must be true or false (and only a box can be not solid)" % tag)
			var lo := _vec(part.get("min", [0, 0, 0]))
			var hi := _vec(part.get("max", [0, 0, 0]))
			if hi.x <= lo.x or hi.y <= lo.y or hi.z <= lo.z:
				p.append("%s: a part's max must be above its min" % tag)
			# A part that is only drawn (detail on a face) may stand a little proud of the footprint.
			var slack := 0.01 if is_solid(part) else 0.15
			if lo.x < -room.x - slack or hi.x > room.x + slack or lo.z < -room.z - slack or hi.z > room.z + slack or lo.y < -0.01 or hi.y > room.y + slack:
				p.append("%s: a part sticks out of the block's footprint" % tag)
		if block.has("spawn") and not ["north", "south"].has(block["spawn"]):
			p.append("%s: spawn must be north or south" % tag)
	return p


## What a map needs before it can be played (shown in the editor): spawns for both teams, clear of cover.
static func play_problems(map_def: Dictionary) -> Array[String]:
	var p := validate(map_def, "map")
	if not p.is_empty():
		return p
	finish(map_def)
	for end in ["north", "south"]:
		if map_def["spawns"][end]["points"].is_empty():
			p.append("Place a %s spawn pad" % end)
	var grid := rasterize(map_def)
	for end in ["north", "south"]:
		for point: Array in map_def["spawns"][end]["points"]:
			if grid.blocked_at(float(point[0]), float(point[1])):
				p.append("The %s spawn pad is blocked: clear the cover off it" % end)
				break
	return p


# ---------------------------------------------------------------- building the world

## Builds the map under `parent`: floor, blocks, the edge (walls, or a dome on a round map) and the
## invisible walls that keep everyone in. Returns the computer pilots' grid.
static func build(parent: Node3D, map_def: Dictionary) -> Canyon.Grid:
	var grid := Canyon.grid_for(map_def)
	var solid := Geometry.new()
	_floor(solid, map_def)
	for block: Array in map_def.get("blocks", []):
		if not block_def(str(block[0])).is_empty():
			add_block(solid, map_def, block)
	_edge(solid, map_def)
	var body := StaticBody3D.new()
	body.name = "Blocks"
	body.collision_layer = Mech.LAYER_WORLD
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(solid.faces)
	shape.shape = concave
	body.add_child(shape)
	body.add_child(solid.mesh_instance())
	parent.add_child(body)
	if is_round(map_def):
		add_dome(parent, map_def)
	_invisible_walls(parent, map_def)
	# Weeds, grit and clouds: drawn only.
	Decor.build_blocks(parent, map_def)
	return grid


static func _floor(into: Geometry, map_def: Dictionary) -> void:
	var h := half_extent(map_def)
	var c := cell()
	var n := grid_size(map_def)
	var tones := floor_tones(map_def)
	var seam := SEAM if not map_def.has("floor") else tones[0].darkened(0.12)
	if is_round(map_def):
		var r := radius(map_def)
		var steps := 96
		for s in steps:
			var a0 := TAU * s / steps
			var a1 := TAU * (s + 1) / steps
			into.tri(Vector3(0, 0, 0), Vector3(cos(a0) * r, 0, sin(a0) * r), Vector3(cos(a1) * r, 0, sin(a1) * r), Vector3.UP, tones[0], true)
		# Seams every two cells, cut off at the edge.
		for g in range(-n.x / 2, n.x / 2 + 1, 2):
			var x := float(g) * c
			var half := sqrt(maxf(r * r - x * x, 0.0))
			if half > 1.0:
				into.box(Transform3D.IDENTITY, Vector3(x - 0.2, 0.0, -half), Vector3(x + 0.2, 0.03, half), seam, false, false)
				into.box(Transform3D.IDENTITY, Vector3(-half, 0.0, x - 0.2), Vector3(half, 0.03, x + 0.2), seam, false, false)
	else:
		for j in range(0, n.y, 2):
			for i in range(0, n.x, 2):
				var x0 := -h.x + i * c
				var z0 := -h.y + j * c
				var x1 := minf(x0 + 2.0 * c, h.x)
				var z1 := minf(z0 + 2.0 * c, h.y)
				var tone := tones[(i / 2 + j / 2) % 2]
				into.tri(Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3.UP, tone, true)
				into.tri(Vector3(x0, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1), Vector3.UP, tone, true)
	# The halfway line, where the map is mirrored.
	var line := radius(map_def) if is_round(map_def) else h.x
	into.box(Transform3D.IDENTITY, Vector3(-line + 2.0, 0.0, -0.6), Vector3(line - 2.0, 0.05, 0.6), Color("#e9e9e4"), false, false)


## The wall round the edge of the floor.
static func _edge(into: Geometry, map_def: Dictionary) -> void:
	var dark := Color("#6f757c")
	var band := Color("#dfe8f0")
	if is_round(map_def):
		var r := radius(map_def) + 1.5
		var steps := 96
		for s in steps:
			var a0 := TAU * s / steps
			var a1 := TAU * (s + 1) / steps
			var p0 := Vector2(cos(a0), sin(a0)) * r
			var p1 := Vector2(cos(a1), sin(a1)) * r
			var mid := (p0 + p1) * 0.5
			var length := p0.distance_to(p1) + 0.4
			var xf := Transform3D(Basis(Vector3.UP, -atan2(p1.y - p0.y, p1.x - p0.x)), Vector3(mid.x, 0.0, mid.y))
			into.box(xf, Vector3(-length * 0.5, 0.0, -1.5), Vector3(length * 0.5, EDGE_WALL, 1.5), dark)
			into.box(xf, Vector3(-length * 0.5, EDGE_WALL - 2.0, -1.7), Vector3(length * 0.5, EDGE_WALL - 1.2, -1.5), band, true, false)
		return
	var h := half_extent(map_def)
	for side in [[Vector3(-h.x - 3.0, 0.0, -h.y - 3.0), Vector3(h.x + 3.0, EDGE_WALL, -h.y)], [Vector3(-h.x - 3.0, 0.0, h.y), Vector3(h.x + 3.0, EDGE_WALL, h.y + 3.0)],
			[Vector3(-h.x - 3.0, 0.0, -h.y), Vector3(-h.x, EDGE_WALL, h.y)], [Vector3(h.x, 0.0, -h.y), Vector3(h.x + 3.0, EDGE_WALL, h.y)]]:
		into.box(Transform3D.IDENTITY, side[0], side[1], dark)


## The glass dome over a round map, with steel ribs (drawn only).
static func add_dome(parent: Node3D, map_def: Dictionary) -> void:
	var r := radius(map_def) + 3.0
	var top := dome_height(map_def)
	var rings := 10
	var meridians := 36
	var points := []
	for i in rings + 1:
		var row := []
		var phi := PI * 0.5 * float(i) / rings
		for j in meridians + 1:
			var th := TAU * float(j) / meridians
			row.append(Vector3(cos(th) * cos(phi) * r, EDGE_WALL + sin(phi) * (top - EDGE_WALL), sin(th) * cos(phi) * r))
		points.append(row)
	var glass := Geometry.new()
	var ribs := Geometry.new()
	var rib_color := Color("#3e464e")
	for i in rings + 1:
		for j in meridians:
			var a: Vector3 = points[i][j]
			var b: Vector3 = points[i][j + 1]
			if i < rings:
				var c: Vector3 = points[i + 1][j]
				var d: Vector3 = points[i + 1][j + 1]
				var normal := -((a + b + c + d) * 0.25 - Vector3(0, EDGE_WALL, 0)).normalized()
				glass.tri(a, b, d, normal, Color("#cfe6f5"), false)
				glass.tri(a, d, c, normal, Color("#cfe6f5"), false)
				ribs.beam(a, c, 1.0, rib_color)
			ribs.beam(a, b, 1.0, rib_color)
	var glass_mesh := glass.mesh_instance()
	glass_mesh.name = "DomeGlass"
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1, 1, 1, 0.12)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass_mesh.material_override = material
	parent.add_child(glass_mesh)
	var rib_mesh := ribs.mesh_instance()
	rib_mesh.name = "DomeRibs"
	parent.add_child(rib_mesh)


## Tall invisible walls round the edge (a ring of them on a round map).
static func _invisible_walls(parent: Node3D, map_def: Dictionary) -> void:
	if is_round(map_def):
		var r := radius(map_def) + 3.0
		var steps := 48
		for s in steps:
			var a := TAU * (s + 0.5) / steps
			var wall := StaticBody3D.new()
			wall.collision_layer = Mech.LAYER_WORLD
			wall.collision_mask = 0
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(TAU * r / steps + 2.0, 400.0, 4.0)
			shape.shape = box
			wall.add_child(shape)
			wall.transform = Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(cos(a) * (r + 2.0), 150.0, sin(a) * (r + 2.0)))
			parent.add_child(wall)
		return
	var h := half_extent(map_def)
	for wall: Array in [[Vector3(0.0, 150.0, -h.y - 4.0), Vector3(h.x * 2.0 + 16.0, 400.0, 8.0)], [Vector3(0.0, 150.0, h.y + 4.0), Vector3(h.x * 2.0 + 16.0, 400.0, 8.0)],
			[Vector3(-h.x - 4.0, 150.0, 0.0), Vector3(8.0, 400.0, h.y * 2.0)], [Vector3(h.x + 4.0, 150.0, 0.0), Vector3(8.0, 400.0, h.y * 2.0)]]:
		Arena.add_wall(parent, wall[0], wall[1])


## Flat-shaded triangles with vertex colours, and the same as collision faces.
class Geometry extends RefCounted:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var faces := PackedVector3Array()
	var glow_positions := PackedVector3Array()
	var glow_normals := PackedVector3Array()
	var glow_colors := PackedColorArray()

	## One triangle drawn facing along `normal` (and solid, unless `solid` is false).
	func tri(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color, solid: bool = true, glow: bool = false) -> void:
		# Godot draws triangles that go clockwise as seen from the front.
		if (b - a).cross(c - a).dot(normal) > 0.0:
			var t := b
			b = c
			c = t
		if glow:
			glow_positions.append_array([a, b, c])
			glow_normals.append_array([normal, normal, normal])
			glow_colors.append_array([color, color, color])
		else:
			positions.append_array([a, b, c])
			normals.append_array([normal, normal, normal])
			colors.append_array([color, color, color])
		if solid:
			faces.append_array([a, b, c])

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color, solid: bool, glow: bool) -> void:
		tri(a, b, c, normal, color, solid, glow)
		tri(a, c, d, normal, color, solid, glow)

	## A box from `lo` to `hi` in the space of `xf`.
	func box(xf: Transform3D, lo: Vector3, hi: Vector3, color: Color, glow: bool = false, solid: bool = true) -> void:
		var c := [
			xf * Vector3(lo.x, lo.y, lo.z), xf * Vector3(hi.x, lo.y, lo.z), xf * Vector3(hi.x, lo.y, hi.z), xf * Vector3(lo.x, lo.y, hi.z),
			xf * Vector3(lo.x, hi.y, lo.z), xf * Vector3(hi.x, hi.y, lo.z), xf * Vector3(hi.x, hi.y, hi.z), xf * Vector3(lo.x, hi.y, hi.z),
		]
		var b := xf.basis
		quad(c[4], c[5], c[6], c[7], b * Vector3.UP, color, solid, glow)
		quad(c[0], c[1], c[2], c[3], b * Vector3.DOWN, color.darkened(0.3), solid, glow)
		quad(c[0], c[1], c[5], c[4], b * Vector3.FORWARD, color.darkened(0.06), solid, glow)
		quad(c[3], c[2], c[6], c[7], b * Vector3.BACK, color.darkened(0.06), solid, glow)
		quad(c[0], c[3], c[7], c[4], b * Vector3.LEFT, color.darkened(0.12), solid, glow)
		quad(c[1], c[2], c[6], c[5], b * Vector3.RIGHT, color.darkened(0.12), solid, glow)

	## A wedge in the box from `lo` to `hi`: full height at the -z end, down to nothing at +z.
	func wedge(xf: Transform3D, lo: Vector3, hi: Vector3, color: Color, glow: bool = false) -> void:
		var b0 := xf * Vector3(lo.x, lo.y, lo.z)
		var b1 := xf * Vector3(hi.x, lo.y, lo.z)
		var b2 := xf * Vector3(hi.x, lo.y, hi.z)
		var b3 := xf * Vector3(lo.x, lo.y, hi.z)
		var t0 := xf * Vector3(lo.x, hi.y, lo.z)
		var t1 := xf * Vector3(hi.x, hi.y, lo.z)
		var slope := xf.basis * Vector3(0.0, hi.z - lo.z, hi.y - lo.y).normalized()
		quad(t0, t1, b2, b3, slope, color, true, glow)
		quad(b0, b1, b2, b3, xf.basis * Vector3.DOWN, color.darkened(0.3), true, glow)
		quad(b0, b1, t1, t0, xf.basis * Vector3.FORWARD, color.darkened(0.08), true, glow)
		tri(b0, b3, t0, xf.basis * Vector3.LEFT, color.darkened(0.14), true, glow)
		tri(b1, b2, t1, xf.basis * Vector3.RIGHT, color.darkened(0.14), true, glow)

	## A square beam from `a` to `b`, drawn only.
	func beam(a: Vector3, b: Vector3, width: float, color: Color) -> void:
		if a.distance_to(b) < 0.01:
			return
		var forward := (b - a).normalized()
		var up := Vector3.UP if absf(forward.y) < 0.95 else Vector3.RIGHT
		var side := forward.cross(up).normalized()
		up = side.cross(forward).normalized()
		var basis := Basis(side, up, -forward)
		var xf := Transform3D(basis, (a + b) * 0.5)
		var half := a.distance_to(b) * 0.5
		box(xf, Vector3(-width * 0.5, -width * 0.5, -half), Vector3(width * 0.5, width * 0.5, half), color, false, false)

	func mesh_instance() -> MeshInstance3D:
		var mesh := ArrayMesh.new()
		for surface in [[positions, normals, colors, false], [glow_positions, glow_normals, glow_colors, true]]:
			if (surface[0] as PackedVector3Array).is_empty():
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = surface[0]
			arrays[Mesh.ARRAY_NORMAL] = surface[1]
			arrays[Mesh.ARRAY_COLOR] = surface[2]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var material: Material = Surface.material(Surface.BUILT)
			if surface[3]:
				var lit := StandardMaterial3D.new()
				lit.vertex_color_use_as_albedo = true
				lit.roughness = 1.0
				lit.emission_enabled = true
				lit.emission = Color("#fff3d0")
				lit.emission_energy_multiplier = 2.0
				material = lit
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		return instance
