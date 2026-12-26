class_name Arena
extends RefCounted
## Builds a field of low-poly flat-colour blocks: sky, sun, ground, boundary walls and a
## deterministic scatter of obstacles. The test range and the multiplayer arena both use it,
## so a server and its clients build exactly the same world from the same numbers.

const BLOCK_COLORS: Array[String] = ["#7d8f69", "#a39171", "#6f7f94", "#9c6f5a", "#85a07a"]

## Multiplayer arena: a smaller field with spawn points ringed round the edge, facing the centre.
const MATCH_HALF := 170.0
const MATCH_ALTITUDE_LIMIT := 120.0
const MATCH_SPAWN_RADIUS := 130.0
const MATCH_SPAWNS := 8


## Builds the world under `parent`. `keep_clear` lists rectangles (x, z, width, depth) that get no blocks.
static func build(parent: Node3D, half: float, block_count: int, keep_clear: Array[Rect2], seed_value: int) -> void:
	add_environment(parent)

	add_block(parent, Vector3(0.0, -0.5, 0.0), Vector3(half * 2.0, 1.0, half * 2.0), Color("#7c9a68"))
	_scatter(parent, half, block_count, keep_clear, seed_value)


## Sky, light and ambient colour.
static func add_environment(parent: Node3D) -> void:
	var environment := Environment.new()
	# A sky that deepens from a pale haze at the horizon to blue overhead. The plain colour is
	# kept too: fog takes its colour from it.
	environment.background_color = Color("#8fc4e8")
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	environment.sky.sky_material = sky_material(SKY_DAY)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#dce6f0")
	environment.ambient_light_energy = 0.45
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	parent.add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.light_energy = 0.7
	Settings.apply_light(sun)
	Surface.dress_environment(environment, sun, str(Settings.get_value("quality")))
	parent.add_child(sun)


## Sky colours: overhead, at the horizon, and below the horizon.
const SKY_DAY: Array[String] = ["#4f8fd6", "#bfe0f4", "#9fb8c4"]
const SKY_NIGHT: Array[String] = ["#05080f", "#1a2438", "#0c1220"]
const SKY_FOG: Array[String] = ["#a9b2b9", "#b4bcc2", "#b4bcc2"]


## A sky shading from `colors` [overhead, horizon, below], with a soft sun.
static func sky_material(colors: Array[String]) -> ProceduralSkyMaterial:
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = Color(colors[0])
	material.sky_horizon_color = Color(colors[1])
	material.ground_horizon_color = Color(colors[1])
	material.ground_bottom_color = Color(colors[2])
	material.sky_curve = 0.12
	material.ground_curve = 0.05
	material.sun_angle_max = 8.0
	material.sun_curve = 0.2
	material.sky_energy_multiplier = 1.0
	return material


## Story mode's weather on a built world: "night" (a dark sky, a low blue moon, little ambient
## light) or "fog" (grey haze that closes in from 40 m to 260 m).
static func apply_weather(parent: Node3D, weather: String) -> void:
	for node in parent.get_children():
		if node is WorldEnvironment:
			var environment: Environment = (node as WorldEnvironment).environment
			match weather:
				"night":
					environment.background_color = Color("#0c1220")
					if environment.sky != null:
						environment.sky.sky_material = sky_material(SKY_NIGHT)
					environment.ambient_light_color = Color("#3a4a6a")
					environment.ambient_light_energy = 0.35
					if environment.ambient_light_source == Environment.AMBIENT_SOURCE_SKY:
						# The realistic look lights from the sky, which is nearly black at night:
						# take most of the shade's light from the moonlit blue instead.
						environment.ambient_light_sky_contribution = 0.35
						environment.ambient_light_energy = 0.7
					if environment.fog_enabled:
						environment.fog_light_color = environment.background_color
				"fog":
					environment.background_color = Color("#b4bcc2")
					if environment.sky != null:
						environment.sky.sky_material = sky_material(SKY_FOG)
					environment.fog_enabled = true
					environment.fog_mode = Environment.FOG_MODE_DEPTH
					environment.fog_light_color = Color("#b4bcc2")
					environment.fog_density = 1.0
					environment.fog_depth_begin = 40.0
					environment.fog_depth_end = 260.0
					environment.fog_sky_affect = 1.0
		elif node is DirectionalLight3D and weather == "night":
			(node as DirectionalLight3D).light_energy = 0.36 if Surface.enabled() else 0.18
			(node as DirectionalLight3D).light_color = Color("#9fb4ff")


static func _scatter(parent: Node3D, half: float, block_count: int, keep_clear: Array[Rect2], seed_value: int) -> void:
	# Walls around the field, so nothing wanders off the edge.
	var wall_color := Color("#5d6b5a")
	add_block(parent, Vector3(0.0, 20.0, -half), Vector3(half * 2.0, 40.0, 8.0), wall_color)
	add_block(parent, Vector3(0.0, 20.0, half), Vector3(half * 2.0, 40.0, 8.0), wall_color)
	add_block(parent, Vector3(-half, 20.0, 0.0), Vector3(8.0, 40.0, half * 2.0), wall_color)
	add_block(parent, Vector3(half, 20.0, 0.0), Vector3(8.0, 40.0, half * 2.0), wall_color)

	# A fixed scatter of blocks: the same every time for the same seed.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var placed := 0
	while placed < block_count:
		var x := rng.randf_range(-half + 30.0, half - 30.0)
		var z := rng.randf_range(-half + 30.0, half - 30.0)
		var w := rng.randf_range(5.0, 20.0)
		var d := rng.randf_range(5.0, 20.0)
		var h := rng.randf_range(2.0, 16.0)
		var color := Color(BLOCK_COLORS[rng.randi() % BLOCK_COLORS.size()])
		var blocked := false
		for zone in keep_clear:
			if zone.intersects(Rect2(x - w * 0.5, z - d * 0.5, w, d)):
				blocked = true
		if blocked:
			continue
		add_block(parent, Vector3(x, h * 0.5, z), Vector3(w, h, d), color)
		placed += 1


## A canyon map from data/maps. Returns its grid. A tall barrier closes the edge of the map.
static func build_canyon(parent: Node3D, map_id: String) -> Canyon.Grid:
	add_environment(parent)
	var map_def := Canyon.load_map(map_id)
	var grid := Canyon.build(parent, map_def)
	var rock := Color("#a98a5c")
	var half_x := grid.half_x()
	var half_z := grid.half_z()
	if BlockMap.is_block_map(map_def):
		return grid  # a block map builds its own edge
	if str(map_def.get("beyond", "")) == "flat":
		# The land carries on flat beyond the sides, so the walls there are invisible, and a haze
		# softens the far horizon.
		for wall: Array in [[Vector3(0.0, 150.0, -half_z - 4.0), Vector3(half_x * 2.0 + 16.0, 400.0, 8.0)], [Vector3(0.0, 150.0, half_z + 4.0), Vector3(half_x * 2.0 + 16.0, 400.0, 8.0)],
				[Vector3(-half_x - 4.0, 150.0, 0.0), Vector3(8.0, 400.0, half_z * 2.0)], [Vector3(half_x + 4.0, 150.0, 0.0), Vector3(8.0, 400.0, half_z * 2.0)]]:
			add_wall(parent, wall[0], wall[1])
		for node in parent.get_children():
			if node is WorldEnvironment:
				var environment: Environment = (node as WorldEnvironment).environment
				environment.fog_enabled = true
				environment.fog_mode = Environment.FOG_MODE_DEPTH
				environment.fog_light_color = environment.background_color
				environment.fog_density = 1.0
				environment.fog_depth_begin = 1100.0
				environment.fog_depth_end = 2900.0
				environment.fog_sky_affect = 0.0
		return grid
	add_block(parent, Vector3(0.0, 40.0, -half_z - 4.0), Vector3(half_x * 2.0 + 16.0, 80.0, 8.0), rock)
	add_block(parent, Vector3(0.0, 40.0, half_z + 4.0), Vector3(half_x * 2.0 + 16.0, 80.0, 8.0), rock)
	add_block(parent, Vector3(-half_x - 4.0, 40.0, 0.0), Vector3(8.0, 80.0, half_z * 2.0), rock)
	add_block(parent, Vector3(half_x + 4.0, 40.0, 0.0), Vector3(8.0, 80.0, half_z * 2.0), rock)
	return grid


## Where spawn `index` is in one of a map's spawn zones ("north" or "south", or a numbered zone on
## a map with random spawns): a point from the map data, facing the other end or the middle.
static func map_spawn(map_id: String, end: String, index: int) -> Transform3D:
	var spawns: Dictionary = Canyon.load_map(map_id)["spawns"][end]
	var points: Array = spawns["points"]
	var point: Array = points[index % points.size()]
	# A third number is the height of the spot (a spawn pad up on a block map).
	var position := Vector3(float(point[0]), float(point[2]) if point.size() > 2 else 0.0, float(point[1]))
	# On a terrain map the ground rolls, so start from its height there.
	var map_def := Canyon.load_map(map_id)
	if map_def.get("terrain", false):
		position.y = Canyon.grid_for(map_def).height_at(position.x, position.z)
	# Forward is -Z: facing north is yaw 0, facing south is yaw PI, and facing the middle turns
	# toward the map's centre.
	var yaw := PI if str(spawns["facing"]) == "south" else 0.0
	if str(spawns["facing"]) == "centre":
		yaw = atan2(position.x, position.z)
	return Transform3D(Basis(Vector3.UP, yaw), position)


## The multiplayer arena. Spawn areas are kept clear of blocks.
static func build_match_arena(parent: Node3D) -> void:
	var clear: Array[Rect2] = []
	for i in MATCH_SPAWNS:
		var spot := spawn_transform(i).origin
		clear.append(Rect2(spot.x - 22.0, spot.z - 22.0, 44.0, 44.0))
	build(parent, MATCH_HALF, 36, clear, 20261114)


## Where spawn number `index` is: on a ring round the field, facing the middle.
## Slots 0 and 1 are opposite each other, so a 1v1 match starts with the players facing off.
static func spawn_transform(index: int) -> Transform3D:
	var order: Array[int] = [0, 4, 2, 6, 1, 5, 3, 7]
	var slot := order[index % MATCH_SPAWNS]
	var angle := TAU * float(slot) / float(MATCH_SPAWNS)
	var position := Vector3(sin(angle) * MATCH_SPAWN_RADIUS, 0.0, cos(angle) * MATCH_SPAWN_RADIUS)
	# Forward is -Z, so face the centre: yaw so that -Z points from the spawn to the origin.
	var yaw := atan2(position.x, position.z)
	return Transform3D(Basis(Vector3.UP, yaw), position)


## A wall nothing can pass that is not drawn.
static func add_wall(parent: Node3D, center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Mech.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	parent.add_child(body)


static func add_block(parent: Node3D, center: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Mech.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	mesh.material_override = material
	body.add_child(mesh)
	parent.add_child(body)
