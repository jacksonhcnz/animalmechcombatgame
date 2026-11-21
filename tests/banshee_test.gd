extends SceneTree
## Checks Banshee-style flight: hovering without stalling, the nose following the aim while the aim
## holds still, flying along the nose, strafing, landing by sinking onto the ground and lifting off
## again. Run with:
##   godot --headless --path . --script tests/banshee_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: banshee test timed out")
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


func _keys(hawk: Mech, throttle: float = 0.0, strafe: float = 0.0, vertical: float = 0.0) -> void:
	hawk.controls.banshee = true
	hawk.controls.throttle = throttle
	hawk.controls.strafe = strafe
	hawk.controls.vertical = vertical
	hawk.controls.turn = 0.0
	hawk.controls.jump = false
	hawk.controls.sprint = false


func _run() -> void:
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(40)
	range_scene.controller.set_physics_process(false)
	range_scene.start("hawk", "standard")
	await _frames(5)
	var hawk: Mech = range_scene.player
	_check(hawk.landed and hawk.velocity.length() < 0.5, "the pterodactyl starts the round landed and still")
	hawk.landed = false
	hawk.global_position = Vector3(0.0, 40.0, 150.0)
	hawk.rotation = Vector3.ZERO
	hawk.flight_pitch = 0.0
	hawk.velocity = Vector3.ZERO
	_keys(hawk)

	# Hands off: it slows to a hover and does not stall or fall.
	await _frames(120)
	_check(hawk.banshee_steering(), "Halo handling flies the pterodactyl like the Banshee")
	_check(not hawk.stalled, "it never stalls")
	_check(hawk.velocity.length() < 1.0, "with no keys held it hovers (%.1f m/s)" % hawk.velocity.length())
	_check(absf(hawk.global_position.y - 40.0) < 2.0, "it holds its height while hovering")

	# Look left: the nose swings round and the view stays put.
	var heading := hawk.rotation.y
	hawk.controls.aim_yaw_delta = 1.0
	await _frames(1)
	var world_aim := hawk.aim_world_dir()
	await _frames(20)
	_check(hawk.rotation.y > heading + 0.1, "the nose turns left toward the aim")
	_check(hawk.aim_world_dir().dot(world_aim) > 0.999, "the aim holds still while the body turns")
	await _frames(180)
	_check(absf(hawk.aim_yaw) < deg_to_rad(3.0), "the nose catches up with the aim")

	# Look up and fly forward: it climbs along its nose.
	hawk.controls.aim_pitch_delta = 0.35
	await _frames(120)
	_check(hawk.flight_pitch > 0.2, "the nose pitches up toward the aim (%.2f)" % hawk.flight_pitch)
	_keys(hawk, 1.0)
	await _frames(90)
	_check(hawk.velocity.y > 3.0 and Vector2(hawk.velocity.x, hawk.velocity.z).length() > 5.0, "W flies it up along the nose")

	# Level off and strafe right.
	hawk.controls.center_aim = true
	await _frames(1)
	hawk.controls.aim_pitch_delta = -hawk.flight_pitch
	_keys(hawk)
	await _frames(200)
	_keys(hawk, 0.0, 1.0)
	await _frames(90)
	var right := Basis(Vector3.UP, hawk.rotation.y).x
	_check(hawk.velocity.dot(right) > 5.0, "D strafes it right")

	# Sink gently onto open ground: it lands on its feet.
	_keys(hawk)
	hawk.global_position = Vector3(0.0, 6.0, 150.0)
	hawk.velocity = Vector3.ZERO
	hawk.flight_pitch = 0.0
	_keys(hawk, 0.0, 0.0, -1.0)
	for i in 240:
		await physics_frame
		if hawk.landed:
			break
	_check(hawk.landed, "sinking onto the ground lands it")

	# Space lifts it off again, and it hovers.
	_keys(hawk)
	hawk.controls.jump = true
	await _frames(2)
	hawk.controls.jump = false
	await _frames(90)
	_check(not hawk.landed, "Space lifts it off")
	_check(hawk.global_position.y > 3.0 and hawk.velocity.length() < 3.0, "it hovers after lifting off")

	print("banshee_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
