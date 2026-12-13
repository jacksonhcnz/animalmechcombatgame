extends SceneTree
## A flyer that gets close to the ground settles onto its feet and walks slowly; Space takes off.

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(90.0).timeout.connect(func() -> void:
		printerr("FAIL: landing test timed out")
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
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(40)
	range_scene.controller.set_physics_process(false)
	range_scene.start("pterodactyl", "standard")
	await _frames(10)
	var pterodactyl: Mech = range_scene.player
	pterodactyl.start_airborne()
	var cruise := pterodactyl.top_air_speed() * Points.flight("cruise_fraction")
	var walk_speed := float(pterodactyl.def["landing"]["walk_speed"])

	# High up it just flies.
	pterodactyl.controls.clear()
	await _frames(30)
	_check(not pterodactyl.landed, "high above the ground it stays in the air")

	# Slowed down and low over open ground, it settles onto its feet.
	pterodactyl.global_position = Vector3(0.0, 2.2, 150.0)
	pterodactyl.rotation = Vector3.ZERO
	pterodactyl.air_speed = cruise * 0.5
	pterodactyl.flight_pitch = 0.0
	pterodactyl.velocity = Vector3.ZERO
	await _frames(90)
	_check(pterodactyl.landed, "close to the ground and slow, it lands")
	_check(pterodactyl.is_on_floor(), "and stands on the ground")
	_check(absf(pterodactyl.rotation.x) < 0.01 and absf(pterodactyl.rotation.z) < 0.01, "level on its feet")

	# It walks, but slowly.
	var before := pterodactyl.global_position
	pterodactyl.controls.throttle = 1.0
	await _frames(120)
	var walked := pterodactyl.global_position.distance_to(before)
	var speed := Vector2(pterodactyl.velocity.x, pterodactyl.velocity.z).length()
	_check(walked > 3.0, "it walks forward (%.1f m in two seconds)" % walked)
	_check(speed <= walk_speed * 1.05, "and only slowly (%.1f m/s, the limit is %.1f)" % [speed, walk_speed])
	_check(pterodactyl.landed, "walking does not take off")
	pterodactyl.controls.clear()

	# Space takes off again, and it does not just settle straight back down.
	pterodactyl.controls.jump = true
	await _frames(3)
	pterodactyl.controls.jump = false
	_check(not pterodactyl.landed, "Space takes off")
	var start_y := pterodactyl.global_position.y
	await _frames(90)
	_check(not pterodactyl.landed, "it stays in the air after taking off")
	_check(pterodactyl.global_position.y > start_y + 3.0, "and climbs (%.1f m up)" % (pterodactyl.global_position.y - start_y))
	_check(not pterodactyl.stalled, "without stalling")

	# Cruising fast just above the ground does not land: it must slow down first.
	pterodactyl.global_position = Vector3(0.0, 2.2, 100.0)
	pterodactyl.air_speed = cruise
	pterodactyl.flight_pitch = 0.0
	await _frames(5)
	_check(not pterodactyl.landed, "at cruise speed it skims instead of landing")

	# Come down stalled across a hole in a broken floor: solid under both sides, nothing under its
	# middle. It still gets onto its feet, and can take off again.
	for side: float in [-1.0, 1.0]:
		Arena.add_block(range_scene, Vector3(side * 4.0, 39.0, 150.0), Vector3(6.4, 2.0, 12.0), Color.GRAY)
	pterodactyl.global_position = Vector3(0.0, 41.5, 150.0)
	pterodactyl.rotation = Vector3.ZERO
	pterodactyl.air_speed = 1.8
	pterodactyl.flight_pitch = 0.0
	pterodactyl.flight_roll = 0.0
	pterodactyl.velocity = Vector3.ZERO
	pterodactyl.controls.clear()
	await _frames(90)
	_check(pterodactyl._ground_gap() == INF and pterodactyl.global_position.y > 39.0, "it rests across the hole")
	_check(pterodactyl.landed, "stalled and resting across a hole, it lands")
	pterodactyl.controls.jump = true
	await _frames(3)
	pterodactyl.controls.jump = false
	await _frames(60)
	_check(not pterodactyl.landed and not pterodactyl.stalled, "and takes off again from there")

	# Stalled in mid-air with nothing under it, it falls: it does not land on nothing.
	pterodactyl.global_position = Vector3(150.0, 90.0, 150.0)
	pterodactyl.air_speed = 1.8
	pterodactyl.velocity = Vector3.ZERO
	await _frames(10)
	_check(pterodactyl.stalled and not pterodactyl.landed, "stalled in mid-air it does not land")

	print("landing_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
