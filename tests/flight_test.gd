extends SceneTree
## Flying mechs dive faster and have a boost with a tank and a cooldown. Run with:
##   godot --headless --path . --script tests/flight_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	create_timer(90.0).timeout.connect(func() -> void:
		printerr("FAIL: flight test timed out")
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


## Puts the pterodactyl high up at cruise speed, holds the controls for `frames`, and returns it.
func _fly(pterodactyl: Mech, throttle: float, vertical: float, turn: float, sprint: bool, frames: int) -> Mech:
	pterodactyl.global_position = Vector3(0.0, 300.0, 0.0)
	pterodactyl.rotation = Vector3.ZERO
	pterodactyl.air_speed = -1.0
	pterodactyl.flight_pitch = 0.0
	pterodactyl.flight_roll = 0.0
	pterodactyl._sink = 0.0
	pterodactyl.velocity = Vector3.ZERO
	pterodactyl.controls.throttle = throttle
	pterodactyl.controls.vertical = vertical
	pterodactyl.controls.turn = turn
	pterodactyl.controls.sprint = sprint
	await _frames(frames)
	pterodactyl.controls.clear()
	return pterodactyl


func _run() -> void:
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(40)
	_range.controller.set_physics_process(false)
	_range.start("pterodactyl", "standard")
	await _frames(10)
	var pterodactyl: Mech = _range.player
	pterodactyl.start_airborne()
	await _frames(5)
	pterodactyl.altitude_limit = 900.0
	var top := pterodactyl.top_air_speed()
	var cruise := top * Points.flight("cruise_fraction")

	# It never hovers: with no input it flies straight ahead at cruise speed.
	var start := Vector3(0.0, 300.0, 0.0)
	await _fly(pterodactyl, 0.0, 0.0, 0.0, false, 60)
	_check(absf(pterodactyl.air_speed - cruise) < 2.0, "with no input it flies at cruise speed (%.0f of %.0f)" % [pterodactyl.air_speed, cruise])
	_check(pterodactyl.global_position.distance_to(start) > cruise * 0.8, "and it keeps moving forward")
	_check(absf(pterodactyl.global_position.y - 300.0) < 1.0 and not pterodactyl.stalled, "level flight holds its altitude")

	await _fly(pterodactyl, 1.0, 0.0, 0.0, false, 240)
	_check(pterodactyl.air_speed > cruise * 1.15, "pushing the throttle speeds it up (%.0f)" % pterodactyl.air_speed)
	await _fly(pterodactyl, -1.0, 0.0, 0.0, false, 240)
	_check(pterodactyl.air_speed < cruise * 0.85 and not pterodactyl.stalled, "pulling the throttle back slows it but does not stall it (%.0f)" % pterodactyl.air_speed)

	# Pitch trades speed for height: a dive builds speed, a climb bleeds it.
	await _fly(pterodactyl, 0.0, -1.0, 0.0, false, 90)
	var dive_speed := pterodactyl.air_speed
	var dive_y := pterodactyl.global_position.y
	_check(pterodactyl.flight_pitch < -0.3 and dive_y < 290.0, "pushing the nose down loses height")
	await _fly(pterodactyl, 0.0, 1.0, 0.0, false, 90)
	_check(pterodactyl.flight_pitch > 0.3 and pterodactyl.global_position.y > 310.0, "pulling the nose up gains height")
	_check(dive_speed > pterodactyl.air_speed + 8.0, "a dive is faster than a climb (%.0f against %.0f)" % [dive_speed, pterodactyl.air_speed])

	# Banking turns it.
	await _fly(pterodactyl, 0.0, 0.0, 1.0, false, 90)
	_check(pterodactyl.rotation.z < -0.5 and pterodactyl.rotation.y < -0.5, "holding right banks right and turns right (roll %.2f, heading %.2f)" % [pterodactyl.rotation.z, pterodactyl.rotation.y])

	# Stall: slow and nose high, the wings stop lifting, the nose drops and it falls; diving recovers.
	pterodactyl.global_position = Vector3(0.0, 600.0, 0.0)
	pterodactyl.air_speed = pterodactyl.stall_air_speed() * 0.6
	pterodactyl.flight_pitch = 0.9
	pterodactyl.controls.clear()
	await _frames(20)
	_check(pterodactyl.stalled, "too slow and the wings stall")
	_check(pterodactyl.flight_pitch < 0.9 - 0.1, "the nose drops in a stall (%.2f)" % pterodactyl.flight_pitch)
	var fastest_fall := 0.0
	for i in 300:
		await physics_frame
		fastest_fall = maxf(fastest_fall, pterodactyl._sink)
	_check(fastest_fall > 3.0, "it drops while stalled (%.1f m/s)" % fastest_fall)
	_check(not pterodactyl.stalled, "the dive builds speed and the stall ends (%.0f m/s)" % pterodactyl.air_speed)
	# A mech with both wings gone cannot hold the air.
	var broken := await _fly(pterodactyl, 0.0, 0.0, 0.0, false, 5)
	# The big hits break just the wings: without this the rest spills into the body (0.44.0).
	broken.damage._rules.damage_spill = 0.0
	broken.take_hit("wing_l", 9999.0)
	broken.take_hit("wing_r", 9999.0)
	await _frames(40)
	_check(broken.stalled and broken.global_position.y < 295.0, "with both wings gone it falls")
	pterodactyl.set_boost(1.0, false)

	# The tank: 10 seconds, then locked until refilled.
	pterodactyl.controls.throttle = 1.0
	pterodactyl.controls.sprint = true
	var seconds := 0.0
	while pterodactyl.boost_left > 0.0 and seconds < 20.0:
		pterodactyl._update_boost(0.1)
		seconds += 0.1
	_check(absf(seconds - 10.0) < 0.3, "a full tank lasts about 10 seconds (%.1f)" % seconds)
	_check(pterodactyl.boost_locked and not pterodactyl.boosting, "an empty tank locks the boost")
	pterodactyl._update_boost(0.1)
	_check(not pterodactyl.boosting, "holding Shift does nothing while it is locked")
	var wait := 0.0
	while pterodactyl.boost_locked and wait < 30.0:
		pterodactyl._update_boost(0.1)
		wait += 0.1
	_check(absf(wait - 8.0) < 0.5, "it unlocks after the cooldown, about 8 seconds (%.1f)" % wait)
	_check(pterodactyl.boost_ratio() > 0.99, "and the tank is full again")
	pterodactyl._update_boost(0.1)
	_check(pterodactyl.boosting, "boost works again once refilled")
	pterodactyl.controls.clear()

	# Ground mechs sprint as before and do not use the tank.
	_range.start("lion", "standard")
	await _frames(10)
	var lion: Mech = _range.player
	lion.controls.throttle = 1.0
	lion.controls.sprint = true
	_check(is_equal_approx(lion.sprint_mult(), 1.5) and not lion.boosting, "a ground mech sprints with no tank")
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
