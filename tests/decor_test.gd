extends SceneTree
## Checks the drawn-only scenery (Decor): every map gets grass, stones, rubble, building detail and
## clouds; none of it is solid; it stays off roads, out of buildings and boulders and off block-map
## blocks; small pieces are only drawn near the camera; Low quality draws less; it comes out the
## same every time; it is never built on a dedicated server; and boulders are still solid boxes.
## Run with: godot --headless --path . --script tests/decor_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(300.0).timeout.connect(func() -> void:
		printerr("FAIL: decor test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


## Builds a map under a fresh node; returns [world, grid].
func _build(map_id: String) -> Array:
	var world := Node3D.new()
	root.add_child(world)
	var grid := Arena.build_canyon(world, map_id)
	return [world, grid]


## Every scenery piece in a world: {kind: [positions]}.
func _pieces(world: Node3D) -> Dictionary:
	var found := {}
	var scenery := world.get_node_or_null("Scenery")
	if scenery == null or not scenery.has_meta("batch"):
		return found
	var batch: Decor.Batch = scenery.get_meta("batch")
	for key: String in batch.groups:
		var kind: String = batch.groups[key][0]
		if not found.has(kind):
			found[kind] = []
		for place: Transform3D in batch.groups[key][1]:
			found[kind].append(place.origin)
	return found


func _count(pieces: Dictionary) -> int:
	var total := 0
	for kind: String in pieces:
		total += (pieces[kind] as Array).size()
	return total


func _run() -> void:
	Settings.values = Settings.DEFAULTS.duplicate(true)
	# On a dedicated server (no screen) there is none.
	Decor.force = false
	var bare: Array = _build("mesa_basin")
	_check((bare[0] as Node3D).get_node_or_null("Scenery") == null, "no scenery is built without a screen")
	(bare[0] as Node3D).free()

	Decor.force = true
	var built: Array = _build("mesa_basin")
	var world: Node3D = built[0]
	var grid: Canyon.Grid = built[1]
	var pieces := _pieces(world)
	for kind in ["grass", "pebbles", "stone", "shrub", "rubble", "outcrop", "cloud"]:
		_check(pieces.has(kind) and (pieces[kind] as Array).size() > 10, "Mesa Basin has %s (%d)" % [kind, (pieces.get(kind, []) as Array).size()])
	_check(world.get_node("Scenery").find_children("*", "CollisionObject3D", true, false).is_empty(), "no scenery is solid")
	var ranged := true
	for node in world.get_node("Scenery").get_children():
		var kind := str(node.name).rsplit("_", true, 2)[0]
		var far := (node as GeometryInstance3D).visibility_range_end
		if kind in ["grass", "dry_grass", "flowers", "pebbles"] and (far <= 0.0 or far > 400.0):
			ranged = false
	_check(ranged, "small pieces are only drawn near the camera")
	var inside := 0
	for kind: String in pieces:
		if kind in ["cloud", "pine", "rubble", "outcrop"]:
			continue
		for p: Vector3 in pieces[kind]:
			for box: AABB in grid.boulders:
				if p.x > box.position.x + 0.3 and p.x < box.end.x - 0.3 and p.z > box.position.z + 0.3 and p.z < box.end.z - 0.3:
					inside += 1
	_check(inside == 0, "nothing grows inside a boulder (%d)" % inside)
	var floating := 0
	for p: Vector3 in pieces.get("grass", []):
		if absf(p.y - grid.height_at(p.x, p.z)) > 0.5:
			floating += 1
	_check(floating == 0, "grass sits on the ground (%d off it)" % floating)
	# Boulders look like rocks but are still solid boxes: a ray down on a boulder's middle stops at its top.
	await physics_frame
	var box: AABB = grid.boulders[0]
	var middle := box.get_center()
	var hit := root.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(middle.x, box.end.y + 20.0, middle.z), Vector3(middle.x, box.position.y - 5.0, middle.z)))
	_check(not hit.is_empty() and absf((hit["position"] as Vector3).y - box.end.y) < 0.05, "a boulder is still solid to its box's top")
	var medium := _count(pieces)
	world.free()

	# The same every time.
	var again: Array = _build("mesa_basin")
	var repeat := _pieces(again[0])
	_check(_count(repeat) == medium, "scenery comes out the same each time (%d, %d)" % [medium, _count(repeat)])
	_check((repeat.get("stone", [Vector3.ZERO]) as Array)[0] == (pieces.get("stone", [Vector3.ONE]) as Array)[0], "stones land in the same spots each time")
	(again[0] as Node3D).free()

	# Low quality draws less.
	Settings.values["quality"] = "low"
	var low: Array = _build("mesa_basin")
	var low_count := _count(_pieces(low[0]))
	_check(low_count < medium * 0.7, "Low quality draws less scenery (%d against %d)" % [low_count, medium])
	(low[0] as Node3D).free()
	Settings.values["quality"] = "medium"

	# A town: windows and rooftop kit, and nothing in the streets' roads or inside buildings.
	var town: Array = _build("crater_town")
	var town_pieces := _pieces(town[0])
	var town_grid: Canyon.Grid = town[1]
	var kit := (town_pieces.get("box", []) as Array).size() + (town_pieces.get("panel", []) as Array).size()
	_check(kit > town_grid.buildings.size() * 10, "buildings get windows, ledges and roof kit (%d pieces)" % kit)
	_check((town_pieces.get("panel", []) as Array).size() > 0, "flat facade panels are their own kind (they cast no shadow)")
	var in_building := 0
	var on_road := 0
	for kind in ["grass", "dry_grass", "pebbles", "stone", "dry_bush", "shrub", "flowers"]:
		for p: Vector3 in town_pieces.get(kind, []):
			for b: AABB in town_grid.buildings:
				if p.x > b.position.x and p.x < b.end.x and p.z > b.position.z and p.z < b.end.z:
					in_building += 1
			for rd: Dictionary in town_grid.roads:
				var points: Array[Vector2] = rd["points"]
				for k in points.size() - 1:
					if Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), points[k], points[k + 1]).distance_to(Vector2(p.x, p.z)) < float(rd["width"]) * 0.5:
						on_road += 1
	_check(in_building == 0, "nothing grows inside a building (%d)" % in_building)
	_check(on_road == 0, "nothing grows on a road (%d)" % on_road)
	_check((town_pieces.get("dry_grass", []) as Array).size() > 50, "sand gets dry grass, not green")
	(town[0] as Node3D).free()

	# A map with land beyond its sides gets woods out there.
	var ford: Array = _build("river_ford")
	var ford_pieces := _pieces(ford[0])
	var ford_grid: Canyon.Grid = ford[1]
	var outside := 0
	for p: Vector3 in ford_pieces.get("pine", []):
		if absf(p.x) > ford_grid.half_x() or absf(p.z) > ford_grid.half_z():
			outside += 1
	_check(outside > 100 and outside == (ford_pieces.get("pine", []) as Array).size(), "woods stand only beyond the map's sides (%d)" % outside)
	_check((ford_pieces.get("reeds", []) as Array).size() > 50, "reeds grow along the river (%d)" % (ford_pieces.get("reeds", []) as Array).size())
	var wet := 0
	for p: Vector3 in ford_pieces.get("reeds", []):
		for river: Dictionary in Canyon.load_map("river_ford")["rivers"]:
			var line: Array = river["points"]
			for k in line.size() - 1:
				var a := Vector2(float(line[k][0]), float(line[k][1]))
				var b := Vector2(float(line[k + 1][0]), float(line[k + 1][1]))
				if Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), a, b).distance_to(Vector2(p.x, p.z)) < float(river["width"]) * 0.5:
					wet += 1
	_check(wet == 0, "no reeds stand in the water (%d)" % wet)
	var ranges: Array = ford_pieces.get("range", [])
	var near := 0
	for p: Vector3 in ranges:
		if Vector2(p.x, p.z).length() < maxf(ford_grid.half_x(), ford_grid.half_z()) + 1500.0:
			near += 1
	_check(ranges.size() > 30 and near == 0, "far mountains ring the horizon, well beyond play (%d, %d near)" % [ranges.size(), near])
	(ford[0] as Node3D).free()

	# A block map: weeds and grit on open floor only, no walk-through crates.
	var map_def := Canyon.load_map("shattered_towers")
	var blocks: Array = _build("shattered_towers")
	var block_pieces := _pieces(blocks[0])
	_check(_count(block_pieces) > 100, "a block map gets scenery (%d)" % _count(block_pieces))
	_check(not block_pieces.has("box") and not block_pieces.has("panel") and not block_pieces.has("barrel"), "no walk-through crates on a block map")
	var taken := {}
	for block: Array in map_def["blocks"]:
		for c: Vector3i in BlockMap.cells_of(block):
			if c.y == 0:
				taken[Vector2i(c.x, c.z)] = true
	var on_block := 0
	for kind: String in block_pieces:
		if kind == "cloud":
			continue
		for p: Vector3 in block_pieces[kind]:
			if taken.has(BlockMap.cell_at(map_def, p)):
				on_block += 1
	_check(on_block == 0, "nothing grows where a block stands (%d)" % on_block)
	(blocks[0] as Node3D).free()
	var dome: Array = _build("dome")
	_check(not _pieces(dome[0]).has("cloud"), "no clouds under a dome")

	# The realistic materials: ground and blocks get the photo textures and their average colours.
	var ground := Surface.material(Surface.GROUND) as ShaderMaterial
	var concrete := Surface.material(Surface.BUILT) as ShaderMaterial
	_check(ground != null and concrete != null and ground.shader != concrete.shader, "ground and blocks get their own detailed shaders")
	var photos := ground.get_shader_parameter("photos") as Texture2DArray
	_check(photos != null and photos.get_layers() == 4 and photos.get_width() == 1024, "the four photos are layers of one array")
	var mean: Vector3 = ground.get_shader_parameter("grass_mean_linear")
	_check(mean.y > mean.z and mean.length() > 0.05, "the grass photo's average colour is green (%s)" % mean)
	_check(ground.shader.code.contains("#define GROUND") and concrete.shader.code.contains("#define BUILT"), "each shader reads only its own photos")
	var noise := Surface.noise()
	_check(noise.get_width() == 512 and noise.get_image().get_pixel(100, 100).r > 0.0, "the detail noise is made at once, not in the background")
	(dome[0] as Node3D).free()

	Decor.force = false
	print("decor_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
