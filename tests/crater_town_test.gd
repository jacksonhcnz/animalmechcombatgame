extends SceneTree
## Checks the Crater Town map: the rim stands high all round with tunnels open through it and rock
## over them, the steep outside ramps can be walked to the rim top, the town's streets are open,
## computer pilots can route everywhere, a mech can drive through a tunnel and up a ramp, and the
## teams start in two different start zones picked at random each round. Run with:
##   godot --headless --path . --script tests/crater_town_test.gd

var _failed := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	create_timer(300.0).timeout.connect(func() -> void:
		print("FAIL: crater town test timed out")
		quit(1))
	_go()


## A point at a compass bearing (0 north, 90 east) and a distance from the middle.
func _at(bearing: float, radius: float) -> Vector2:
	var b := deg_to_rad(bearing)
	return Vector2(sin(b), -cos(b)) * radius


func _steepest(grid: Canyon.Grid, from: Vector2, to: Vector2) -> float:
	var steps := int(from.distance_to(to) / 2.0)
	var worst := 0.0
	for k in steps:
		var a := from.lerp(to, float(k) / steps)
		var b := from.lerp(to, float(k + 1) / steps)
		worst = maxf(worst, absf(grid.height_at(b.x, b.y) - grid.height_at(a.x, a.y)) / a.distance_to(b))
	return worst


func _go() -> void:
	var map := Canyon.load_map("crater_town")
	_check(not map.is_empty() and Canyon.validate("crater_town").is_empty(), "the crater town map data is valid: %s" % [Canyon.validate("crater_town")])
	var grid := Canyon.grid_for(map)
	_check(grid.buildings.size() > 30, "the town has buildings (%d)" % grid.buildings.size())
	_check(grid.roofs.size() > 10, "the tunnels have rock over them (%d slices)" % grid.roofs.size())

	# The rim all round, apart from the tunnels.
	var low_rim := 999.0
	for bearing in range(0, 360, 10):
		if absf(wrapf(bearing - 315.0, -180.0, 180.0)) < 8.0 or absf(wrapf(bearing - 135.0, -180.0, 180.0)) < 8.0:
			continue
		var p := _at(bearing, 722.0)
		low_rim = minf(low_rim, grid.height_at(p.x, p.y))
	_check(low_rim > 48.0, "the rim stands high all the way round (lowest %.0f m)" % low_rim)
	var inner_face := _steepest(grid, _at(30.0, 650.0), _at(30.0, 720.0))
	_check(inner_face > 1.2, "the rim's inside is a cliff (steepest %.2f)" % inner_face)
	for bearing in [315.0, 135.0]:
		var floor_at := _at(bearing, 722.0)
		_check(grid.height_at(floor_at.x, floor_at.y) < 10.0, "the %.0f° tunnel runs through the rim at ground level" % bearing)
		_check(not grid.blocked_at(floor_at.x, floor_at.y), "the %.0f° tunnel floor is open" % bearing)
		var covered := false
		for roof: Array in grid.roofs:
			var place: Transform3D = roof[0]
			var size: Vector3 = roof[1]
			var local := place.affine_inverse() * Vector3(floor_at.x, place.origin.y, floor_at.y)
			if absf(local.x) < size.x * 0.5 and absf(local.z) < size.z * 0.5 and place.origin.y - size.y * 0.5 > 12.0 and place.origin.y + size.y * 0.5 > 48.0:
				covered = true
		_check(covered, "rock roofs the %.0f° tunnel, with headroom under it" % bearing)
	for slope: Dictionary in map["slopes"]:
		var a := Vector2(float(slope["from"][0]), float(slope["from"][1]))
		var b := Vector2(float(slope["to"][0]), float(slope["to"][1]))
		var steepest := _steepest(grid, a, b)
		_check(steepest < 0.65 and steepest > 0.35, "the outside ramp is steep but walkable (steepest %.2f)" % steepest)
		_check(grid.height_at(b.x, b.y) > 48.0, "the ramp reaches the rim top")
	_check(absf(grid.height_at(0.0, 0.0)) < 1.0 and not grid.blocked_at(0.0, 0.0), "the town's crossroads is open, level ground")

	# The dunes: a wide ring between the town and the rim, with dunes big enough to hide behind.
	var dune_low := 999.0
	var dune_high := -999.0
	for bearing in range(0, 360, 3):
		for radius in range(280, 660, 6):
			var p := _at(bearing, radius)
			dune_low = minf(dune_low, grid.height_at(p.x, p.y))
			dune_high = maxf(dune_high, grid.height_at(p.x, p.y))
	_check(dune_high - dune_low > 10.0, "the dunes rise and fall a long way (%.0f m)" % (dune_high - dune_low))
	_check(not grid.blocked_at(_at(45.0, 600.0).x, _at(45.0, 600.0).y), "the dunes reach out to 600 m from the middle")

	# Roads: from the town's corners out through each tunnel, clear and smooth.
	_check(grid.roads.size() == 2, "two roads are laid (%d)" % grid.roads.size())
	for rd: Dictionary in grid.roads:
		var points: Array[Vector2] = rd["points"]
		var a: Vector2 = points[0]
		var b: Vector2 = points[points.size() - 1]
		_check(a.length() < 250.0 and b.length() > 650.0, "a road runs from inside the town to beyond the rim")
		var clear := true
		var bumpiest := 0.0
		var steps := int(a.distance_to(b) / 2.0)
		for k in steps + 1:
			var p := a.lerp(b, float(k) / steps)
			for side: float in [-6.0, 0.0, 6.0]:
				var q: Vector2 = p + (b - a).normalized().orthogonal() * side
				if grid.blocked_at(q.x, q.y):
					clear = false
			if k > 0:
				var prev := a.lerp(b, float(k - 1) / steps)
				bumpiest = maxf(bumpiest, absf(grid.height_at(p.x, p.y) - grid.height_at(prev.x, prev.y)) / 2.0)
		_check(clear, "nothing stands on the road")
		_check(bumpiest < 0.2, "the road runs smooth, with no dunes across it (steepest %.2f)" % bumpiest)
		for box: AABB in grid.buildings:
			var c := Vector2(box.get_center().x, box.get_center().z)
			var half := Vector2(box.size.x, box.size.z).length() * 0.5
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < half - 2.0 + float(rd["width"]) * 0.5:
				_check(false, "a building stands on the road at %s" % c)
		var tunnel_mouth := b.normalized() * 722.0
		_check(Geometry2D.get_closest_point_to_segment(tunnel_mouth, a, b).distance_to(tunnel_mouth) < 1.0, "the road goes through the tunnel")

	# Start zones: on open sand, facing the town.
	for zone in ["1", "2", "3", "4"]:
		var spot := Arena.map_spawn("crater_town", zone, 0)
		var facing := -spot.basis.z
		var inward := -Vector3(spot.origin.x, 0.0, spot.origin.z).normalized()
		_check(facing.dot(inward) > 0.99, "start zone %s faces the town" % zone)
		_check(absf(spot.origin.y - grid.height_at(spot.origin.x, spot.origin.z)) < 0.01, "start zone %s starts on the ground" % zone)

	# Routes for computer pilots.
	var pilot := AiPilot.new("hard")
	pilot.grid = grid
	var one := Arena.map_spawn("crater_town", "1", 0).origin
	var reach := func(to: Vector3) -> bool:
		var route := pilot.plan(one, to)
		return not route.is_empty() and Vector2(route[route.size() - 1].x, route[route.size() - 1].z).distance_to(Vector2(to.x, to.z)) < 24.0
	_check(reach.call(Arena.map_spawn("crater_town", "3", 0).origin), "a route crosses the crater from start 1 to start 3")
	_check(reach.call(Vector3(0.0, 0.0, -60.0)), "a route leads into the town")
	var outside := _at(0.0, 825.0)
	_check(reach.call(Vector3(outside.x, 0.0, outside.y)), "a route leads out through a tunnel to outside the rim")
	var rim := _at(0.0, 722.0)
	_check(reach.call(Vector3(rim.x, 0.0, rim.y)), "a route leads up a ramp onto the rim top")

	# A real mech: through a tunnel and up a ramp.
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 1
	LaunchConfig.bot_level = "easy"
	LaunchConfig.map = "crater_town"
	LaunchConfig.mech_id = "lion"
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 30:
		await process_frame
	var session: NetSession = scene.session
	_check(session.rules.map == "crater_town", "a match runs on crater town")
	scene.controller.set_physics_process(false)
	var me: NetSession.Slot = session._slots[1]
	if me.mech == null:
		_check(false, "the player's mech is in the world")
		_finish()
		return
	var mech := me.mech
	var start := _at(315.0, 650.0)
	var outward := _at(315.0, 1.0)
	await _place(mech, Vector3(start.x, 0.0, start.y), atan2(-outward.x, -outward.y), grid)
	mech.controls.clear()
	mech.controls.steer_to_aim = false
	mech.controls.throttle = 1.0
	var highest := -99.0
	var out := 0.0
	for i in 60 * 40:
		await physics_frame
		highest = maxf(highest, mech.global_position.y)
		out = Vector2(mech.global_position.x, mech.global_position.z).length()
		if out > 810.0:
			break
	_check(out > 790.0, "a lion drives out through the tunnel (reached %.0f m from the middle)" % out)
	_check(highest < 16.0, "it stays on the tunnel floor, under the roof (highest %.0f m)" % highest)

	var foot: Array = map["slopes"][0]["from"]
	var top: Array = map["slopes"][0]["to"]
	var up := Vector2(float(top[0]) - float(foot[0]), float(top[1]) - float(foot[1]))
	await _place(mech, Vector3(float(foot[0]), 0.0, float(foot[1])) + Vector3(up.normalized().x, 0.0, up.normalized().y) * 6.0, atan2(-up.x, -up.y), grid)
	mech.controls.clear()
	mech.controls.throttle = 1.0
	var climbed := 0.0
	for i in 60 * 30:
		await physics_frame
		climbed = maxf(climbed, mech.global_position.y)
		if climbed > 50.0:
			break
	_check(climbed > 48.0, "a lion climbs the steep ramp to the rim top (reached %.0f m)" % climbed)
	mech.controls.clear()

	# Random start zones: two different ones for the two teams, picked afresh each round.
	var team_one := NetSession.Slot.new()
	team_one.team = 1
	var team_two := NetSession.Slot.new()
	team_two.team = 2
	var pairs := {}
	var always_apart := true
	for round_index in 40:
		session.round_number = round_index
		var a := session._random_zone(team_one, map)
		var b := session._random_zone(team_two, map)
		always_apart = always_apart and a != b
		pairs[a + b] = true
	_check(always_apart, "the two teams never start in the same zone")
	_check(pairs.size() >= 5, "the start zones change from round to round (%d different pairs in 40 rounds)" % pairs.size())
	_finish()


func _place(mech: Mech, at: Vector3, yaw: float, grid: Canyon.Grid) -> void:
	mech.velocity = Vector3.ZERO
	mech.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, grid.height_at(at.x, at.z) + mech.spawn_height(), at.z))
	for i in 3:
		await physics_frame


func _finish() -> void:
	print("crater_town_test: %d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)
