extends SceneTree
## Every start point on every map holds the pterodactyl up (its collision box hangs below its middle,
## unlike the ground mechs'): started there, it settles onto the
## ground and stays on it (the pterodactyl used to drop through the ground at two of Crater Town's
## start points). And a mech that does get under the ground of a terrain map is put back on top.
## Run with:
##   godot --headless --path . --script tests/spawn_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(280.0).timeout.connect(func() -> void:
		printerr("FAIL: spawn test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	for map_id in GameData.ids("maps"):
		var map_def := Canyon.load_map(map_id)
		LaunchConfig.mode = LaunchConfig.PRACTICE
		LaunchConfig.ruleset_id = "practice_match"
		LaunchConfig.team_size = 1
		LaunchConfig.bot_level = "easy"
		LaunchConfig.map = map_id
		LaunchConfig.mech_id = "pterodactyl"
		var scene := MatchScene.new()
		root.add_child(scene)
		await _frames(20)
		var session: NetSession = scene.session
		scene.controller.set_physics_process(false)
		var me: NetSession.Slot = session._slots[1]
		var ground := Canyon.grid_for(map_def)
		var terrain := bool(map_def.get("terrain", false))
		for mech_id in ["pterodactyl"]:
			me.mech_id = mech_id
			session._spawn_mech(me, 0)
			var mech: Mech = me.mech
			var fell: Array[String] = []
			for zone: String in map_def["spawns"]:
				for index in (map_def["spawns"][zone]["points"] as Array).size():
					# Everyone else well out of the way (the match keeps putting them back on their
					# start points, where the test mech could land on one).
					for slot: NetSession.Slot in session._slots.values():
						if slot != me and slot.mech != null:
							slot.mech.set_physics_process(false)
							slot.mech.global_position = Vector3(4000.0, 5000.0, 4000.0)
					var spot := Arena.map_spawn(map_id, zone, index)
					mech.velocity = Vector3.ZERO
					mech.global_transform = Transform3D(spot.basis, spot.origin + Vector3(0.0, mech.spawn_height(), 0.0))
					var lowest := 99.0
					for i in 60:
						await physics_frame
						var at := mech.global_position
						var floor_y := ground.height_at(at.x, at.z) if terrain else spot.origin.y
						lowest = minf(lowest, at.y - floor_y)
					if lowest < -1.0 or not mech.is_on_floor():
						fell.append("%s %d (%.1f m)" % [zone, index, lowest])
			_check(fell.is_empty(), "on %s a %s stays on the ground at every start point (not at %s)" % [map_id, mech_id, ", ".join(fell)])

		if terrain:
			# Under the ground: put back on top.
			var mech: Mech = me.mech
			var at := Arena.map_spawn(map_id, map_def["spawns"].keys()[0], 0).origin
			mech.velocity = Vector3(0.0, -30.0, 0.0)
			mech.global_position = at + Vector3(0.0, -40.0, 0.0)
			await _frames(30)
			var now := mech.global_position
			_check(now.y > ground.height_at(now.x, now.z) - 1.0, "on %s a mech under the ground is put back on top (at %.1f, ground %.1f)" % [map_id, now.y, ground.height_at(now.x, now.z)])
		scene.queue_free()
		await _frames(5)

	print("spawn_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
