extends SceneTree
## Fall damage: jumps and short drops are safe; longer falls hurt the legs (the pterodactyl's
## talons and body), more the further the fall.

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: fall test timed out")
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


func _health(mech: Mech) -> Dictionary:
	return mech.damage.health.duplicate()


func _lost(before: Dictionary, after: Dictionary) -> Dictionary:
	var lost := {}
	for part_id: String in before:
		var d: float = before[part_id] - after[part_id]
		if d > 0.001:
			lost[part_id] = d
	return lost


## Drops a fresh mech from `height` metres onto the range floor and returns what each part lost.
func _drop(mech_id: String, height: float) -> Dictionary:
	_range.start(mech_id, "standard")
	await _frames(10)
	var mech: Mech = _range.player
	mech.controls.clear()
	await _frames(30)
	var ground := mech.global_position.y
	var before := _health(mech)
	mech.global_position = Vector3(0.0, ground + height, 120.0)
	mech.velocity = Vector3.ZERO
	await _frames(int(60.0 * (sqrt(2.0 * height / Mech.GRAVITY) + 1.0)))
	_check(mech.is_on_floor(), "%s dropped %.0f m ends up on the ground" % [mech_id, height])
	return _lost(before, _health(mech))


func _run() -> void:
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(40)
	_range.controller.set_physics_process(false)

	# A jump comes down safely.
	_range.start("lion", "standard")
	await _frames(40)
	var lion: Mech = _range.player
	var before := _health(lion)
	lion.controls.clear()
	lion.controls.jump = true
	await _frames(5)
	lion.controls.jump = false
	await _frames(120)
	_check(_lost(before, _health(lion)).is_empty(), "a jump lands without damage")

	var short: Dictionary = await _drop("lion", 4.0)
	_check(short.is_empty(), "a 4 m drop does no damage (%s)" % [short])

	var roof: Dictionary = await _drop("lion", 30.0)
	_check(roof.size() == 4, "a 30 m fall hurts all four legs (%s)" % [roof.keys()])
	for part_id: String in roof:
		_check(part_id.begins_with("leg_"), "only the legs are hurt (%s)" % part_id)
	var roof_hit := float(roof.values()[0]) if not roof.is_empty() else 0.0
	var rim: Dictionary = await _drop("lion", 56.0)
	var rim_hit := float(rim.values()[0]) if not rim.is_empty() else 0.0
	_check(roof_hit > 10.0 and rim_hit > roof_hit * 1.4, "a longer fall hurts more (%.0f from 30 m, %.0f from 56 m)" % [roof_hit, rim_hit])
	_check(not _range.player.damage.is_destroyed(), "a lion survives a fall off the crater rim")

	var raptor: Dictionary = await _drop("velociraptor", 30.0)
	_check(raptor.has("leg_l") and raptor.has("leg_r") and raptor.size() == 2, "a velociraptor's two legs take it (%s)" % [raptor.keys()])

	var ptero: Dictionary = await _drop("pterodactyl", 30.0)
	_check(ptero.has("talon_l") and ptero.has("torso"), "a pterodactyl's talons and body take it (%s)" % [ptero.keys()])

	# Diving under power into the ground is flying, not falling.
	_range.start("pterodactyl", "standard")
	await _frames(10)
	var flyer: Mech = _range.player
	flyer.start_airborne()
	flyer.controls.clear()
	await _frames(10)
	var flyer_before := _health(flyer)
	flyer.global_position = Vector3(0.0, 30.0, 120.0)
	flyer.velocity = Vector3(0.0, -25.0, 0.0)
	await _frames(90)
	_check(_lost(flyer_before, _health(flyer)).is_empty(), "a flying pterodactyl driven into the ground takes no fall damage")

	print("fall damage: lion leg %.0f from 30 m, %.0f from 56 m; raptor %s; pterodactyl %s" % [roof_hit, rim_hit, raptor, ptero])
	print("fall_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
