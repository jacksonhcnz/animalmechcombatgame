extends SceneTree
## Checks a map the way the game will use it, for the map-builder skill: a block map (made in the
## map editor, or by tools/mapkit.py) or a terrain map (organic ground made from features). Run it
## through tools/map_check.sh:
##
##   tools/map_check.sh <map id> [--write] [--bots SECONDS] [--shots DIR]
##
## The map is read from data/maps/<id>.json. It prints one line per check, PASS / WARN / FAIL, and
## exits 1 if anything fails.
##   --write          block maps: fills in the spawn points and flight ceiling (as the editor does)
##   --bots SECONDS   plays a 3v3 bot match for that long and reports any bot that gets stuck
##   --shots DIR      saves pictures: from above, and from each spawn (needs a display: the .sh
##                    wrapper starts one)

const LION_HEIGHT := 4.8
const RAPTOR_HEIGHT := 7.2
const WALK_SPEED := 14.0  # m/s, roughly a lion's walk

var _fails := 0
var _warns := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("usage: map_check.sh <map id> [--write] [--bots SECONDS] [--shots DIR]")
		quit(2)
		return
	var id := args[0]
	var path := "res://data/maps/%s.json" % id
	if not FileAccess.file_exists(path):
		_fail("no map at data/maps/%s.json" % id)
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or not (BlockMap.is_block_map(parsed) or (parsed as Dictionary).get("terrain", false)):
		_fail("data/maps/%s.json is neither a block map (\"format\": \"blocks\") nor a terrain map (\"terrain\": true)" % id)
		quit(1)
		return
	var def: Dictionary = parsed
	var blocks := BlockMap.is_block_map(def)
	if str(def.get("id", "")) != id:
		_fail("its \"id\" is \"%s\": it must match the file name, \"%s\"" % [def.get("id", ""), id])
	if blocks:
		print("== %s (%s): block map, %d x %d cells, %d m across, %s, %d blocks" % [def.get("name", id), id, BlockMap.grid_size(def).x, BlockMap.grid_size(def).y, int(BlockMap.grid_size(def).x * BlockMap.cell()), def.get("shape", "square"), (def.get("blocks", []) as Array).size()])
	else:
		print("== %s (%s): terrain map, %d x %d m" % [def.get("name", id), id, int(def["size"][0]), int(def["size"][1])])

	var problems: Array[String] = []
	if blocks:
		problems = BlockMap.validate(def, id)
		if problems.is_empty():
			problems = BlockMap.play_problems(def)
	else:
		problems = Canyon.validate(id)
		if problems.is_empty() and (def.get("spawns", {}) as Dictionary).size() < 2:
			problems.append("it needs at least two spawn zones (\"spawns\": north and south, or numbered zones)")
	for p in problems:
		_fail(p)
	if problems.is_empty():
		_pass("the game accepts it: %s" % ("blocks fit, nothing overlaps, both spawn pads are clear" if blocks else "every feature is complete"))
	if blocks:
		BlockMap.finish(def)

	if args.has("--write") and blocks:
		var out := FileAccess.open(path, FileAccess.WRITE)
		out.store_string(JSON.stringify(def, "\t") + "\n")
		out.close()
		_pass("wrote the spawn points and flight ceiling into data/maps/%s.json" % id)

	if problems.is_empty():
		if blocks:
			_routes(def)
		else:
			_terrain_routes(def)
		await _sightline(def, id)

	var at := args.find("--bots")
	if at >= 0 and problems.is_empty():
		await _bots(id, float(args[at + 1]) if args.size() > at + 1 else 60.0)
	at = args.find("--shots")
	if at >= 0 and problems.is_empty():
		await _shots(def, args[at + 1] if args.size() > at + 1 else "/tmp/map_shots")

	print("== %d failed, %d warnings" % [_fails, _warns])
	quit(1 if _fails > 0 else 0)


func _pass(text: String) -> void:
	print("PASS  " + text)


func _warn(text: String) -> void:
	_warns += 1
	print("WARN  " + text)


func _fail(text: String) -> void:
	_fails += 1
	print("FAIL  " + text)


## The spawn zones, in order: north and south, or numbered ones.
func _zones(def: Dictionary) -> Array:
	var zones: Array = (def.get("spawns", {}) as Dictionary).keys()
	zones.sort()
	return zones


func _spawn_point(def: Dictionary, end: String) -> Vector3:
	var p: Array = def["spawns"][end]["points"][0]
	var at := Vector3(float(p[0]), float(p[2]) if p.size() > 2 else 0.0, float(p[1]))
	if def.get("terrain", false):
		at.y = Canyon.grid_for(def).height_at(at.x, at.z)
	return at


## On a terrain map: can computer pilots get from each spawn zone to every other one?
func _terrain_routes(def: Dictionary) -> void:
	var pilot := AiPilot.new("hard")
	pilot.grid = Canyon.grid_for(def)
	var zones := _zones(def)
	var longest := 0.0
	var cut := false
	for a in zones.size():
		for b in range(a + 1, zones.size()):
			var from := _spawn_point(def, zones[a])
			var to := _spawn_point(def, zones[b])
			var route := pilot.plan(from, to)
			if route.is_empty() or Vector2(route[-1].x - to.x, route[-1].z - to.z).length() > 40.0:
				_fail("computer pilots can't get from the %s spawn to the %s spawn: a cliff, mesa or water cuts them off (add a slope, ramp or gap)" % [zones[a], zones[b]])
				cut = true
				continue
			var length := from.distance_to(route[0])
			for n in range(1, route.size()):
				length += route[n - 1].distance_to(route[n])
			longest = maxf(longest, length)
	if not cut:
		_pass("computer pilots can get between every pair of spawns: the longest walk is %d m, about %d s" % [int(longest), int(longest / WALK_SPEED)])


## Can computer pilots walk between the spawns, and how much of the map can they reach?
func _routes(def: Dictionary) -> void:
	var base := LevelNav.build(def)
	var ends := _zones(def)
	for entry: Array in [["a lion", LION_HEIGHT], ["a raptor", RAPTOR_HEIGHT]]:
		var nav := base.for_height(float(entry[1]))
		var north := nav.locate(_spawn_point(def, ends[0]))
		var south := nav.locate(_spawn_point(def, ends[1]))
		if north < 0 or south < 0 or nav.patch[north] != nav.patch[south]:
			_fail("%s can't walk from one spawn to the other%s. Check ramps meet the tops they lead to, walls have gaps, and gaps are high enough (a raptor needs 7.5 m: a gate's 6.2 m opening only lets a lion through)" % [entry[0], _where_cut(def, base, nav)])
			continue
		var route := nav.plan(_spawn_point(def, ends[0]), _spawn_point(def, ends[1]))
		var length := 0.0
		var highest := 0.0
		for n in range(1, route.size()):
			length += route[n - 1].distance_to(route[n])
			highest = maxf(highest, route[n].y)
		var reach := 0
		for s in nav.spot_y.size():
			if nav.patch[s] == nav.patch[north]:
				reach += 1
		var share := float(reach) / maxf(float(nav.spot_y.size()), 1.0)
		_pass("%s walks spawn to spawn: %d m, about %d s, climbing to %d m" % [entry[0], int(length), int(length / WALK_SPEED), int(highest)])
		if share < 0.7:
			_warn("%s can reach only %d%% of the places to stand: raised tops with no ramp up are wasted (fine for sniper perches a flyer can reach)" % [entry[0], int(share * 100.0)])
		else:
			_pass("%s can reach %d%% of the places to stand" % [entry[0], int(share * 100.0)])
	_dead_ramps(def, base)


## Where a taller mech loses the shortest mech's route (empty if the shortest is cut too).
func _where_cut(def: Dictionary, base: LevelNav, nav: LevelNav) -> String:
	if nav == base:
		return ""
	var start := nav.locate(_spawn_point(def, "north"))
	for p in base.plan(_spawn_point(def, "north"), _spawn_point(def, "south")):
		var s := nav.locate(p + Vector3.UP * 0.5)
		if s < 0 or absf(nav.spot_y[s] - p.y) > 0.6 or nav.patch[s] != nav.patch[start]:
			var c := BlockMap.cell_at(def, p)
			return ": the lion's route is too low or narrow for it at cell (%d, %d), %d m up" % [c.x, c.y, int(p.y)]
	return ""


## Ramps whose top meets nothing to stand on (or whose foot is blocked) get walkers nowhere.
func _dead_ramps(def: Dictionary, nav: LevelNav) -> void:
	var dead: Array = []
	for block: Array in def.get("blocks", []):
		if str(block[0]) != "ramp":
			continue
		# Its own spots (the slope over its two cells), then: does the highest join anything
		# higher still, outside the ramp (a top to stand on, or the next ramp up)?
		var own: Array[int] = []
		var floor_y := int(block[2]) * BlockMap.layer()
		for c: Vector3i in BlockMap.cells_of(block):
			var ci := c.z * nav.nx + c.x
			for s in range(nav.cell_first[ci], nav.cell_first[ci + 1]):
				if nav.spot_axis[s] != Vector2i.ZERO and nav.spot_y[s] > floor_y and nav.spot_y[s] < floor_y + BlockMap.layer():
					own.append(s)
		var climbs := false
		for s in own:
			for t in nav.links[s]:
				if not own.has(t) and nav.spot_y[t] > nav.spot_y[s] + 0.5:
					climbs = true
		if not climbs:
			dead.append(block)
	if dead.is_empty():
		_pass("every ramp leads up onto something")
	else:
		_warn("%d ramp(s) lead nowhere (nothing walkable at the top, or the top is blocked): %s" % [dead.size(), str(dead.slice(0, 6))])


## Two spawns in plain sight of each other make for spawn camping.
func _sightline(def: Dictionary, id: String) -> void:
	var world := Node3D.new()
	root.add_child(world)
	if BlockMap.is_block_map(def):
		BlockMap.build(world, def)
	else:
		Arena.build_canyon(world, id)
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var seen := 0
	var tries := 0
	var zones := _zones(def)
	for za in zones.size():
		for zb in range(za + 1, zones.size()):
			for a: Array in def["spawns"][zones[za]]["points"]:
				for b: Array in def["spawns"][zones[zb]]["points"]:
					tries += 1
					var from := _point(def, a) + Vector3.UP * 3.0
					var to := _point(def, b) + Vector3.UP * 3.0
					if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to)).is_empty():
						seen += 1
	if seen > 0:
		_warn("the spawns can see each other (%d of %d lines clear): put cover between them" % [seen, tries])
	else:
		_pass("the spawns can't see each other")
	world.queue_free()
	await process_frame


func _point(def: Dictionary, p: Array) -> Vector3:
	var at := Vector3(float(p[0]), float(p[2]) if p.size() > 2 else 0.0, float(p[1]))
	if def.get("terrain", false):
		at.y = Canyon.grid_for(def).height_at(at.x, at.z)
	return at


## A short 3v3 bot match: does anyone get stuck?
func _bots(id: String, seconds: float) -> void:
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 3
	LaunchConfig.bot_level = "hard"
	LaunchConfig.map = id
	LaunchConfig.player_name = "Checker"
	LaunchConfig.mech_id = "lion"
	LaunchConfig.loadout = {}
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 120:
		await physics_frame
	scene.session.press_ready()
	var last := {}
	var stuck := {}
	var kills := 0
	for f in int(seconds * 60.0):
		await physics_frame
		if f % 300 != 299:
			continue
		for slot in scene.session._slots.values():
			if slot.pilot == null or slot.mech == null or not is_instance_valid(slot.mech):
				continue
			var mech: Mech = slot.mech
			if mech.is_dead():
				continue
			var p := mech.global_position
			var moved := p.distance_to(last.get(slot.pilot_name, p + Vector3(99, 0, 0)))
			last[slot.pilot_name] = p
			var target: Variant = slot.pilot._target
			var hunting: bool = target != null and is_instance_valid(target) and slot.pilot._seen_for <= 0.0
			if moved < 6.0 and hunting:
				var key := "%s (%s)" % [slot.pilot_name, mech.def.get("id", "?")]
				stuck[key] = stuck.get(key, []) + [p.snapped(Vector3.ONE)]
	for slot in scene.session._slots.values():
		kills += int(slot.kills) if "kills" in slot else 0
	var long_stuck := []
	for key: String in stuck:
		if (stuck[key] as Array).size() >= 3:
			long_stuck.append("%s for %d s near %s" % [key, (stuck[key] as Array).size() * 5, stuck[key][0]])
	if long_stuck.is_empty():
		_pass("in %d s of a 3v3 bot match no bot stood stuck for 15 s or more" % int(seconds))
	else:
		for line in long_stuck:
			_warn("a bot was stuck: " + line)
	scene.queue_free()
	await process_frame


## Pictures: the whole map from above, and the view out of each spawn.
func _shots(def: Dictionary, dir: String) -> void:
	if DisplayServer.get_name() == "headless":
		_warn("no pictures: run through tools/map_check.sh, which starts a display")
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var world := Node3D.new()
	root.add_child(world)
	if BlockMap.is_block_map(def):
		Arena.add_environment(world)
		BlockMap.build(world, def)
	else:
		Arena.build_canyon(world, str(def["id"]))
	var camera := Camera3D.new()
	camera.far = 5000.0
	world.add_child(camera)
	camera.make_current()
	var across := float(BlockMap.grid_size(def).x) * BlockMap.cell() if BlockMap.is_block_map(def) else float(def["size"][0])
	var zones := _zones(def)
	var views := {
		"top": [Vector3(0, across * 0.68, 0.01), Vector3.ZERO],
		"overview": [Vector3(across * 0.32, across * 0.32, across * 0.45), Vector3.ZERO],
	}
	for n in zones.size():
		var here := _spawn_point(def, zones[n])
		var there := _spawn_point(def, zones[(n + 1) % zones.size()])
		views["from_%s_spawn" % zones[n]] = [here + Vector3(0, 6, 0) + (here - there).normalized() * 4.0, there]
	for name: String in views:
		var view: Array = views[name]
		camera.global_position = view[0]
		camera.look_at(view[1] + Vector3(0, 2, 0), Vector3.FORWARD if name == "top" else Vector3.UP)
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var file := dir.path_join("%s_%s.png" % [def.get("id", "map"), name])
		root.get_viewport().get_texture().get_image().save_png(file)
		print("SHOT  " + file)
	world.queue_free()
	await process_frame
