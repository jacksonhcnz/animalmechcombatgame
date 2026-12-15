extends SceneTree
## The Cliff Falls map: a round battle area with a 100 m cliff across the middle, switchback
## ramps up it and a waterfall; leaving the battle area warns, and 10 s outside it takes a pilot
## out of the round. Run with:
##   godot --headless --path . --script tests/cliff_falls_test.gd

var _checks := 0
var _failures := 0


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	create_timer(280.0).timeout.connect(func() -> void:
		printerr("FAIL: cliff falls test timed out")
		quit(1))
	_run()


func _run() -> void:
	var map := Canyon.load_map("cliff_falls")
	_check(Canyon.validate("cliff_falls").is_empty(), "the map data is valid: %s" % [Canyon.validate("cliff_falls")])
	var grid := Canyon.grid_for(map)
	var shape := Terrain._Shape.new(map, grid.half_x(), grid.half_z())

	# The cliff: high ground to the north, low ground to the south, 100 m between them.
	var lip := shape.cliff_lip_z(150.0)
	_check(absf(grid.height_at(150.0, -200.0) - grid.height_at(150.0, 200.0) - 100.0) < 12.0, "the north half stands about 100 m above the south (%.0f m)" % (grid.height_at(150.0, -200.0) - grid.height_at(150.0, 200.0)))
	var sheer := 0
	for z in range(int(lip), int(lip) + 12, 2):
		if grid.blocked_at(150.0, float(z) + 1.0):
			sheer += 1
	_check(sheer >= 3, "the cliff face cannot be walked up")
	_check(grid.height_at(0.0, -300.0) > 90.0 and grid.height_at(-40.0, 420.0) < 15.0, "the north team starts on the high ground, the south team below")

	# Two sets of switchbacks: four legs each, climbing a quarter of the cliff, walkable all along.
	var legs := 0
	var walkable := true
	for slope: Dictionary in shape.slopes:
		var a: Vector2 = slope["from"]
		var b: Vector2 = slope["to"]
		var rise := absf(float(slope["to_height"]) - float(slope["from_height"]))
		if rise > 1.0:
			legs += 1
			_check(rise / a.distance_to(b) < 0.3, "a leg climbs gently enough to walk (%.2f)" % (rise / a.distance_to(b)))
			for k in range(1, 10):
				var p := a.lerp(b, float(k) / 10.0)
				if grid.blocked_at(p.x, p.y):
					walkable = false
	_check(legs == 8, "two switchbacks of four legs (%d legs)" % legs)
	_check(walkable, "the ramps are open ground all the way")

	# Computer pilots find a way up: their route from the low spawn to the high one climbs a switchback.
	var pilot := AiPilot.new("hard")
	pilot.grid = grid
	var low: Vector3 = Arena.map_spawn("cliff_falls", "south", 0).origin
	var high: Vector3 = Arena.map_spawn("cliff_falls", "north", 0).origin
	var route := pilot.plan(low, high)
	var by_switchback := false
	for point in route:
		if absf(absf(point.x) - 300.0) < 90.0 and absf(point.z) < 60.0:
			by_switchback = true
	_check(route.size() > 3 and by_switchback, "a route from the low ground to the high ground goes up a switchback (%d points)" % route.size())
	var inside := true
	for point in route:
		if Vector2(point.x, point.z).length() > float(map["boundary"]["radius"]):
			inside = false
	_check(inside, "the route stays inside the battle area")

	await _match()
	print("cliff_falls_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


## A practice match on the map: the water is built, a computer pilot climbs or descends the cliff
## toward the player, and leaving the battle area warns and then takes the player out of the round.
func _match() -> void:
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 1
	LaunchConfig.bot_level = "hard"
	LaunchConfig.map = "cliff_falls"
	LaunchConfig.mech_id = "lion"
	LaunchConfig.loadout = {}
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 30:
		await process_frame
	var session: NetSession = scene.session
	_check(session.rules.map == "cliff_falls", "a match runs on cliff falls")
	for name in ["Water", "Waterfall", "Pool", "Mist", "River"]:
		_check(scene.find_child(name, true, false) != null, "the %s is built" % name.to_lower())
	var trees := scene.find_child("BoundaryTrees", true, false) as MeshInstance3D
	_check(trees != null and trees.mesh.get_faces().size() > 3 * 18 * 100, "a ring of trees marks the boundary")
	var tree_points := trees.mesh.get_faces() if trees != null else PackedVector3Array()
	var on_ring := true
	for k in range(0, tree_points.size(), 97):
		on_ring = on_ring and absf(Vector2(tree_points[k].x, tree_points[k].z).length() - 560.0) < 12.0
	_check(on_ring, "the trees stand on the boundary line")
	_check(trees != null and trees.get_children().is_empty() and not (trees.get_parent() is CollisionObject3D), "the trees have no collision: mechs pass through")
	session.press_ready()
	for i in 60 * 8:
		await physics_frame
		if session.phase == NetSession.Phase.ACTIVE:
			break
	_check(session.phase == NetSession.Phase.ACTIVE, "the round begins")
	var me: NetSession.Slot = session._slots[1]
	var bot: NetSession.Slot
	for slot: NetSession.Slot in session._slots.values():
		if slot.pilot != null:
			bot = slot
	_check(bot != null and me.mech != null, "both pilots are in")
	if bot == null or me.mech == null:
		scene.queue_free()
		return
	_check(absf(me.mech.global_position.y - bot.mech.global_position.y) > 70.0, "one team starts high and the other low (%.0f m apart in height)" % absf(me.mech.global_position.y - bot.mech.global_position.y))
	_check(me.mech.altitude_limit >= 200.0, "flyers may climb well above the high ground here")
	var bot_start := bot.mech.global_position
	# The player waits at the top of the nearer switchback, so the bot has to change level to fight.
	for i in 60 * 45:
		await physics_frame
		if bot.mech == null or bot.mech.is_dead():
			break
		if absf(bot.mech.global_position.y - bot_start.y) > 70.0:
			break
	_check(bot.mech != null and absf(bot.mech.global_position.y - bot_start.y) > 70.0, "the computer pilot changes level by the switchbacks (from %.0f m to %.0f m)" % [bot_start.y, bot.mech.global_position.y if bot.mech != null else 0.0])

	# Out of bounds: a warning near the edge, a countdown outside, out of the round after 10 s.
	var mech := me.mech
	var radius := float(Canyon.load_map("cliff_falls")["boundary"]["radius"])
	mech.global_position = Vector3(0.0, Canyon.grid_for(Canyon.load_map("cliff_falls")).height_at(0.0, radius - 20.0) + 3.0, radius - 20.0)
	mech.velocity = Vector3.ZERO
	await physics_frame
	await process_frame
	_check(mech.near_edge and mech.out_of_bounds == 0.0, "near the edge: a warning, no countdown yet")
	_check(session.hud._message_label.text.begins_with("Edge of the battle area"), "the HUD says to turn back: %s" % session.hud._message_label.text)
	var outside_z := radius + 25.0
	for i in 60 * 3:
		mech.global_position = Vector3(0.0, Canyon.grid_for(Canyon.load_map("cliff_falls")).height_at(0.0, outside_z) + 3.0, outside_z)
		# Held in place, so falling back onto the ground every frame never adds up to fall damage.
		mech.velocity = Vector3.ZERO
		await physics_frame
	await process_frame
	_check(mech.out_of_bounds > 2.5 and not mech.is_dead(), "outside, the clock runs (%.1f s)" % mech.out_of_bounds)
	_check(session.hud._message_label.text.begins_with("OUT OF BOUNDS"), "the HUD counts down: %s" % session.hud._message_label.text.replace("\n", " / "))
	mech.global_position = Vector3(0.0, Canyon.grid_for(Canyon.load_map("cliff_falls")).height_at(0.0, 300.0) + 3.0, 300.0)
	await physics_frame
	await physics_frame
	_check(mech.out_of_bounds == 0.0, "coming back in resets the clock")
	for i in 60 * 11:
		if mech.is_dead():
			break
		mech.global_position = Vector3(0.0, Canyon.grid_for(Canyon.load_map("cliff_falls")).height_at(0.0, outside_z) + 3.0, outside_z)
		# Held in place, so falling back onto the ground every frame never adds up to fall damage.
		mech.velocity = Vector3.ZERO
		await physics_frame
	_check(mech.is_dead() and mech.removed_out_of_bounds, "10 seconds outside takes the pilot out of the round")
	await process_frame
	# (With one pilot a side the round ends at once, and the round result takes over the message.)
	_check(session.hud._message_label.text.contains("You left the battle area") or session.phase == NetSession.Phase.ROUND_OVER, "and the HUD says why: %s" % session.hud._message_label.text.replace("\n", " / "))
	_check(me.respawn_left < 0.0, "with one life, the pilot is out until the next round")
	var kills := 0
	for slot: NetSession.Slot in session._slots.values():
		kills += slot.kills
	_check(kills == 0, "nobody is credited with the kill")
	scene.queue_free()
	await process_frame
