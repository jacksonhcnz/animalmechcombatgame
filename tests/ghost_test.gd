extends SceneTree
## Checks Ghost-style handling: the body turns toward the aim while the aim stays still in the world,
## the turn keys strafe, and reversing is slower. Run with:
##   godot --headless --path . --script tests/ghost_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: ghost test timed out")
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


func _start(mech_id: String) -> Mech:
	_range.start(mech_id, "practice")
	await _frames(40)
	_range.controller.set_physics_process(false)
	return _range.player


## Runs the pilot's Ghost steering for a number of frames, with the given keys held.
func _pilot(mech: Mech, frames: int, throttle: float = 0.0, turn_keys: float = 0.0) -> void:
	for i in frames:
		var c := mech.controls
		c.steer_to_aim = true
		c.throttle = throttle
		c.strafe = 0.0
		c.turn = turn_keys
		_range.controller._steer_to_aim(c)
		await physics_frame


func _run() -> void:
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(40)

	# The body swings round to the aim, and the aim stays pointing the same way in the world.
	var lion := await _start("lion")
	lion.controls.aim_yaw_delta = 1.2  # the mouse swings the view left
	await _frames(1)
	var start_body := lion.rotation.y
	var world_aim := lion.rotation.y + lion.aim_yaw
	await _pilot(lion, 20)
	_check(lion.rotation.y > start_body + 0.1, "the lion turns left toward an aim on its left")
	_check(absf(wrapf(lion.rotation.y + lion.aim_yaw - world_aim, -PI, PI)) < 0.02, "the aim holds still in the world while the body turns")
	await _pilot(lion, 180)
	_check(absf(lion.aim_yaw) < deg_to_rad(3.0), "the body catches up with the aim (left %.1f degrees)" % rad_to_deg(lion.aim_yaw))

	# With the aim on the nose, the turn keys strafe instead of turning.
	lion.controls.center_aim = true
	await _frames(1)
	var heading := lion.rotation.y
	await _pilot(lion, 60, 0.0, 1.0)
	var right := lion.global_transform.basis.x
	_check(absf(wrapf(lion.rotation.y - heading, -PI, PI)) < 0.02, "D does not turn the lion")
	_check(Vector3(lion.velocity.x, 0.0, lion.velocity.z).dot(right) > 2.0, "D strafes the lion right")

	# Classic handling leaves the body alone however far the aim is turned.
	lion.velocity = Vector3.ZERO
	lion.controls.steer_to_aim = false
	lion.controls.turn = 0.0
	lion.controls.strafe = 0.0
	lion.aim_yaw = 1.0
	heading = lion.rotation.y
	await _frames(30)
	_check(absf(wrapf(lion.rotation.y - heading, -PI, PI)) < 0.001, "classic handling does not turn toward the aim")

	# Reversing is slower than driving forward.
	var raptor := await _start("velociraptor")
	await _pilot(raptor, 90, 1.0)
	var forward_speed := Vector2(raptor.velocity.x, raptor.velocity.z).length()
	await _pilot(raptor, 120, -1.0)
	var reverse_speed := Vector2(raptor.velocity.x, raptor.velocity.z).length()
	_check(forward_speed > 1.0 and reverse_speed < forward_speed * 0.8, "the raptor reverses slower (%.1f forward, %.1f back)" % [forward_speed, reverse_speed])

	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
