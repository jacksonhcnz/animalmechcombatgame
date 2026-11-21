extends SceneTree
## Checks VTOL-jet flying (Battlefield style): it starts landed, lifts straight off into a hover,
## hovers in place, climbs and yaws, speeds up into jet flight, drops back into a hover instead of
## stalling when it slows, and lands by sinking onto the ground. Run with:
##   godot --headless --path . --script tests/vtol_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(150.0).timeout.connect(func() -> void:
		printerr("FAIL: vtol test timed out")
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


func _keys(mech: Mech, throttle: float = 0.0, turn: float = 0.0, vertical: float = 0.0) -> void:
	var c := mech.controls
	c.vtol = true
	c.banshee = false
	c.throttle = throttle
	c.turn = turn
	c.strafe = 0.0
	c.vertical = vertical
	c.jump = false
	c.sprint = false


func _run() -> void:
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(40)
	range_scene.controller.set_physics_process(false)
	range_scene.start("pterodactyl", "standard")
	await _frames(5)
	var jet: Mech = range_scene.player
	jet.global_position = Vector3(0.0, jet.global_position.y, 150.0)
	_keys(jet)
	await _frames(30)
	_check(jet.landed and Vector2(jet.velocity.x, jet.velocity.z).length() < 0.5, "it starts landed and still")

	# Space: straight up into a hover.
	jet.controls.jump = true
	await _frames(2)
	_keys(jet)
	await _frames(150)
	_check(not jet.landed and jet.vtol_hover, "Space lifts it off into a hover")
	_check(jet.velocity.length() < 1.5, "hands off, it hangs in the air (%.1f m/s)" % jet.velocity.length())
	_check(not jet.stalled, "hovering is not stalling")

	# W climbs, A turns.
	var y := jet.global_position.y
	_keys(jet, 0.0, 0.0, 1.0)
	await _frames(90)
	_check(jet.global_position.y > y + 4.0, "W climbs in the hover")
	var heading := jet.rotation.y
	_keys(jet, 0.0, -1.0)
	await _frames(60)
	_check(jet.rotation.y > heading + 0.3, "A yaws it left in the hover")

	# Shift: pushes forward until the jets swing back and it flies as a jet.
	_keys(jet, 1.0)
	var became_jet := false
	for i in 900:
		await physics_frame
		if not jet.vtol_hover:
			became_jet = true
			break
	_check(became_jet, "holding Shift speeds it up into jet flight")
	_check(jet.air_speed >= jet.vtol_transition_speed() * 0.95, "it changes over at the transition speed")
	await _frames(60)
	_check(not jet.vtol_hover and not jet.landed, "it keeps flying as a jet")

	# Ctrl: slow right down and it drops back into a hover instead of stalling.
	var back_to_hover := false
	var ever_stalled := false
	_keys(jet, -1.0)
	for i in 900:
		await physics_frame
		ever_stalled = ever_stalled or jet.stalled
		if jet.vtol_hover:
			back_to_hover = true
			break
	_check(back_to_hover, "slowing down drops it back into a hover")
	_check(not ever_stalled, "a VTOL never stalls")

	# Brake to a stop, then sink onto open ground: it lands.
	_keys(jet, -1.0)
	await _frames(150)
	jet.global_position = Vector3(0.0, 6.0, 150.0)
	jet.velocity = Vector3.ZERO
	_keys(jet, 0.0, 0.0, -1.0)
	for i in 300:
		await physics_frame
		if jet.landed:
			break
	_check(jet.landed, "sinking onto the ground lands it")

	print("vtol_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
