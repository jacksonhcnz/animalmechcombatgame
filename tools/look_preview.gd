extends SceneTree
## Takes still pictures of a mech or a map, for checking how they look by eye.
##
##   xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --resolution 1280x720 \
##     --script tools/look_preview.gd -- --mech=lion --out=/tmp/look
##   ... --script tools/look_preview.gd -- --map=mesa_basin --out=/tmp/look
##
## A mech is shot from eight sides and close up on its head and legs; a map from above, from each
## spawn zone looking in, and from a few spots at mech height. Pictures are saved as
## <out>/<mech or map>_<view>.png. --views=a,b shoots only those views. --damaged=1 shoots the
## mech with some parts destroyed.

var _out := "/tmp/look"
var _camera: Camera3D


func _initialize() -> void:
	_run()


func _arg(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % name):
			return arg.get_slice("=", 1)
	return fallback


func _run() -> void:
	_out = _arg("out", "/tmp/look")
	DirAccess.make_dir_recursive_absolute(_out)
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	_camera.far = 6000.0
	world.add_child(_camera)
	_camera.make_current()
	var only := _arg("views", "").split(",", false)
	if _arg("map", "") != "":
		await _shoot_map(world, _arg("map", ""), only)
	else:
		await _shoot_mech(world, _arg("mech", "lion"), only)
	quit()


func _save(name: String) -> void:
	for i in 3:
		await process_frame
	var image := root.get_texture().get_image()
	image.save_png(_out.path_join(name + ".png"))
	print("saved ", _out.path_join(name + ".png"))


func _shoot_mech(world: Node3D, mech_id: String, only: PackedStringArray) -> void:
	Arena.add_environment(world)
	Arena.add_block(world, Vector3(0, -0.5, 0), Vector3(400, 1, 400), Color("#7c9a68"))
	if _arg("weather", "") != "":
		Arena.apply_weather(world, _arg("weather", ""))
	var rules := Ruleset.load_id("standard")
	var mech := Mech.create(mech_id, rules)
	world.add_child(mech)
	mech.global_position = Vector3(0, 1, 0)
	if mech.is_flying() and mech.has_method("_land"):
		mech._land()
	for i in 90:
		await physics_frame
	if _arg("damaged", "") != "":
		for part_id in ["leg_fl", "wing_l", "arm_l", "tail"]:
			if mech.damage.parts.has(part_id):
				mech.damage.apply_damage(part_id, 9999.0)
		for i in 30:
			await physics_frame
	var bounds := _mech_bounds(mech)
	var centre := bounds.get_center()
	var reach := bounds.size.length() * 0.75
	var views := {}
	for k in 8:
		var angle := TAU * float(k) / 8.0
		views["side%d" % k] = [centre + Vector3(sin(angle), 0.35, -cos(angle)) * reach, centre]
	var head: Node3D = mech.get("_part_meshes").get("head")
	if head != null:
		var at := head.global_position
		views["head"] = [at + Vector3(2.5, 1.2, -5.5), at]
	views["legs"] = [Vector3(centre.x + reach * 0.45, 1.5, centre.z - reach * 0.4), Vector3(centre.x, bounds.position.y + bounds.size.y * 0.3, centre.z)]
	views["top"] = [centre + Vector3(0.1, reach * 1.1, 0.1), centre]
	for view: String in views:
		if not only.is_empty() and not only.has(view):
			continue
		_camera.global_position = views[view][0]
		_camera.look_at(views[view][1], Vector3.UP)
		await _save("%s_%s" % [mech_id, view])


func _mech_bounds(mech: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for node in mech.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null or not mesh_node.is_visible_in_tree():
			continue
		var part := mesh_node.global_transform * mesh_node.get_aabb()
		if first:
			box = part
			first = false
		else:
			box = box.merge(part)
	return box


func _shoot_map(world: Node3D, map_id: String, only: PackedStringArray) -> void:
	var grid := Arena.build_canyon(world, map_id)
	var map_def := Canyon.load_map(map_id)
	var weather := _arg("weather", "")
	if weather != "":
		Arena.apply_weather(world, weather)
	for i in 10:
		await physics_frame
	var half_x := grid.half_x()
	var half_z := grid.half_z()
	var views := {}
	views["above"] = [Vector3(0.1, maxf(half_x, half_z) * 1.6, half_z * 0.9), Vector3.ZERO]
	views["low_wide"] = [Vector3(-half_x * 0.9, 60.0, half_z * 0.9), Vector3(half_x * 0.2, 0.0, -half_z * 0.2)]
	var spawns: Dictionary = map_def.get("spawns", {})
	for zone: String in spawns:
		var points: Array = spawns[zone].get("points", [])
		if points.is_empty():
			continue
		var p: Array = points[0]
		var at := Vector3(float(p[0]), 0.0, float(p[1]))
		at.y = _ground(grid, at, float(p[2]) if p.size() > 2 else 0.0) + 6.0
		var toward := Vector3(-at.x, 0.0, -at.z)
		if toward.length() < 1.0:
			toward = Vector3(0, 0, -1)
		views["spawn_" + zone] = [at, at + toward.normalized() * 60.0 + Vector3(0, -4.0, 0)]
	var roads: Array = map_def.get("roads", [])
	if not roads.is_empty():
		var line: Array = roads[0]["points"]
		var a := Vector3(float(line[0][0]), 0.0, float(line[0][1]))
		var b := Vector3(float(line[1][0]), 0.0, float(line[1][1]))
		var eye := a.lerp(b, 0.3) + (b - a).normalized().cross(Vector3.UP) * 3.0
		eye.y = _ground(grid, eye, 0.0) + 5.0
		views["road"] = [eye, a.lerp(b, 0.45) + Vector3(0, eye.y - 4.0, 0)]
	var town: Dictionary = map_def.get("town", {})
	if not town.is_empty():
		var eye := Vector3(0.0, 0.0, -float(town["radius"]) * 0.75)
		eye.y = _ground(grid, eye, 0.0) + 6.0
		views["town"] = [eye, Vector3(0.0, eye.y + 4.0, 0.0)]
	var rivers: Array = map_def.get("rivers", [])
	if not rivers.is_empty():
		var line: Array = rivers[0]["points"]
		var a := Vector3(float(line[0][0]), 0.0, float(line[0][1]))
		var b := Vector3(float(line[1][0]), 0.0, float(line[1][1]))
		var mid := a.lerp(b, 0.5)
		var side := (b - a).normalized().cross(Vector3.UP) * (float(rivers[0]["width"]) * 0.5 + 10.0)
		var eye := mid + side
		eye.y = _ground(grid, eye, 0.0) + 4.0
		views["river"] = [eye, mid + (b - a).normalized() * 30.0 + Vector3(0, eye.y - 6.0, 0)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 4:
		var at := Vector3(rng.randf_range(-half_x * 0.6, half_x * 0.6), 0.0, rng.randf_range(-half_z * 0.6, half_z * 0.6))
		at.y = _ground(grid, at, 0.0) + 5.0
		var angle := rng.randf() * TAU
		views["ground%d" % k] = [at, at + Vector3(sin(angle), -0.08, cos(angle)) * 40.0]
		views["close%d" % k] = [at + Vector3(0, -2.5, 0), at + Vector3(sin(angle), -0.25, cos(angle)) * 14.0]
	for view: String in views:
		if not only.is_empty() and not only.has(view):
			continue
		_camera.global_position = views[view][0]
		_camera.look_at(views[view][1], Vector3.UP)
		await _save("%s_%s" % [map_id, view])


func _ground(grid: Canyon.Grid, at: Vector3, fallback: float) -> float:
	var space := root.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, 600.0, at.z), Vector3(at.x, -50.0, at.z))
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		return (hit["position"] as Vector3).y
	return maxf(fallback, grid.height_at(at.x, at.z))
