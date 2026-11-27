extends SceneTree
## Close combat gear: the Thruster's charge, the Side Blades (a slash both ways that knocks out the
## part it lands on) and the Energy Shield (a front arc that stops shots, blasts and blades for up to
## 5 s, and rams whoever it touches). Also that the flak cannon is gone. Run with:
##   godot --headless --path . --script tests/close_combat_test.gd

var _checks := 0
var _failures := 0
var _range: Node


func _initialize() -> void:
	create_timer(240.0).timeout.connect(func() -> void:
		printerr("FAIL: close combat test timed out")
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
	InputSetup.ensure_actions()
	_check(GameData.validate_all().is_empty(), "game data is valid: %s" % [GameData.validate_all()])
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(30)
	_range.controller.set_physics_process(false)
	_test_loadouts()
	await _test_thruster()
	await _test_blades()
	await _test_shield()
	print("close_combat_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_loadouts() -> void:
	_check(GameData.get_entry("weapons", "flak_cannon").is_empty(), "the flak cannon is gone")
	_check(Loadout.complete({"secondary": "flak_cannon"})["secondary"] == "rocket_pod", "a saved loadout with the flak cannon gets the default gun instead")
	_check(not GameData.get_entry("weapons", "flak_burst").is_empty(), "the flak burst stays")
	_check(GameData.get_entry("equipment", "booster")["name"] == "Thruster", "the booster is now the Thruster")
	for mech_id in ["lion", "velociraptor", "pterodactyl"]:
		var mech_def := GameData.get_entry("mechs", mech_id)
		_check(Loadout.options("primary", mech_id).has("side_blades") and Loadout.options("secondary", mech_id).has("side_blades"), "the %s can take the side blades in either weapon slot" % mech_id)
		_check(Loadout.options("equipment", mech_id).has("energy_shield"), "the %s can carry the energy shield" % mech_id)
		_check(Loadout.fits(mech_def, Loadout.complete({"primary": "side_blades", "secondary": "autocannon", "equipment": "energy_shield"}, mech_id)), "the %s can carry blades, a gun and the shield together" % mech_id)
	var twice := Loadout.complete({"primary": "side_blades", "secondary": "side_blades"})
	_check(twice["primary"] == "side_blades" and twice["secondary"] == "rocket_pod", "the side blades can only be carried once")
	_check(not Loadout.options("primary", "lion").has("claw_strike"), "the mechs' own claws stay out of the weapon slots")


## Clears the range: the dummies go away under the floor and the player far off.
func _clear() -> void:
	_range.start("lion", "standard")
	await _frames(5)
	_range.player.global_position = Vector3(0.0, 40.0, 600.0)
	for dummy in _range.targets:
		dummy.global_position.y -= 500.0


func _make(mech_id: String, loadout: Dictionary, team: int, at: Vector3) -> Mech:
	var mech := Mech.create(mech_id, _range.rules, loadout)
	mech.team = team
	_range.add_child(mech)
	mech.global_position = Vector3(at.x, mech.spawn_height() - Mech.SPAWN_DROP, at.z)
	return mech


func _press_equipment(mech: Mech) -> void:
	mech.controls.use_equipment = true
	await _frames(2)
	mech.controls.use_equipment = false
	await _frames(1)


func _aim(shooter: Mech, point: Vector3) -> void:
	var direction := (point - shooter.aim_origin()).normalized()
	var local := shooter.global_transform.basis.orthonormalized().inverse() * direction
	shooter.aim_yaw = atan2(-local.x, -local.z)
	shooter.aim_pitch = asin(clampf(local.y, -1.0, 1.0))
	shooter._apply_aim_pivots()


func _test_thruster() -> void:
	await _clear()
	var lion := _make("lion", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "booster"}, 1, Vector3(0.0, 0.0, 0.0))
	await _frames(40)
	_check(Countermeasures.kind(lion) == "thrust" and lion.countermeasure_charges == 5, "the Thruster has 5 charges")
	# Standing still, it charges straight ahead.
	var start := lion.global_position
	await _press_equipment(lion)
	await _frames(40)
	var moved := lion.global_position - start
	var ahead := -lion.global_transform.basis.z
	_check(moved.dot(ahead) > 20.0, "standing still, the charge goes straight ahead (%.1f m)" % moved.dot(ahead))
	_check(lion.countermeasure_charges == 4 and lion.countermeasure_cooldown > 0.0, "a charge is used and the next waits")
	# Walking sideways, it charges sideways: the direction of travel.
	await _frames(int(2.6 * 60))
	lion.controls.strafe = 1.0
	await _frames(40)
	start = lion.global_position
	var right := lion.global_transform.basis.x
	var walked := 0.0
	await _press_equipment(lion)
	await _frames(40)
	lion.controls.strafe = 0.0
	moved = lion.global_position - start
	walked = float(lion.def["base"]["speed"]) * (43.0 / 60.0)
	_check(moved.dot(right) > walked + 15.0, "moving sideways, the charge goes sideways (%.1f m; walking alone covers %.1f m)" % [moved.dot(right), walked])
	_check(absf(moved.dot(ahead)) < 6.0, "and not forward (%.1f m)" % moved.dot(ahead))
	# A charge into a wall stops at the wall.
	lion.queue_free()
	await _frames(2)


func _test_blades() -> void:
	await _clear()
	var slicer := _make("lion", {"primary": "side_blades", "secondary": "autocannon", "equipment": "none"}, 1, Vector3(0.0, 0.0, 0.0))
	var victim := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(6.5, 0.0, 0.0))
	var far := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(0.0, 0.0, -45.0))
	await _frames(45)
	var blades: WeaponState
	for weapon in slicer.weapons:
		if weapon.def.get("id", "") == "side_blades":
			blades = weapon
	_check(blades != null and blades.slot() == "primary", "the side blades are on the primary button")
	_check(blades != null and slicer._guns.has(blades.mount_id), "the blades are drawn on the mech")
	var far_before := far.damage.total_ratio()
	slicer.controls.fire_primary = true
	await _frames(2)
	slicer.controls.fire_primary = false
	await _frames(10)
	var knocked := []
	for part: Dictionary in victim.def["parts"]:
		if victim.damage.is_part_disabled(str(part["id"])):
			knocked.append(part["id"])
	_check(not knocked.is_empty() or victim.is_dead(), "a slash knocks out the part of the enemy alongside that it lands on (%s)" % [knocked])
	_check(is_equal_approx(far.damage.total_ratio(), far_before), "an enemy well ahead is out of reach")
	slicer.queue_free()
	victim.queue_free()
	far.queue_free()
	await _frames(2)


func _test_shield() -> void:
	await _clear()
	var guard := _make("lion", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "energy_shield"}, 1, Vector3(0.0, 0.0, 0.0))
	var gunner := _make("lion", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(0.0, 0.0, -70.0))
	await _frames(45)
	_check(Countermeasures.kind(guard) == "shield" and not guard.shield_up(), "the shield starts down")
	_aim(guard, gunner.shield_center())
	await _press_equipment(guard)
	_check(guard.shield_up() and guard.shield_left > 4.5, "F raises the shield for 5 s (%.2f)" % guard.shield_left)
	_check(guard.find_child("Shield", true, false) != null and (guard.find_child("Shield", true, false) as Node3D).visible, "the shield is drawn")
	# Shots from in front stop on it.
	var before := guard.damage.total_ratio()
	for i in 50:
		_aim(gunner, guard.shield_center())
		gunner.controls.fire_primary = true
		gunner.controls.fire_secondary = i < 5
		await physics_frame
	gunner.controls.fire_primary = false
	gunner.controls.fire_secondary = false
	await _frames(40)
	_check(is_equal_approx(guard.damage.total_ratio(), before), "gunfire and rockets from in front do nothing (%.3f lost)" % (before - guard.damage.total_ratio()))
	# From behind they get through.
	gunner.global_position = Vector3(0.0, gunner.global_position.y, 70.0)
	_aim(guard, Vector3(0.0, 3.0, -70.0))
	await _frames(5)
	for i in 30:
		_aim(gunner, guard.shield_center())
		gunner.controls.fire_primary = true
		await physics_frame
	gunner.controls.fire_primary = false
	await _frames(20)
	_check(guard.damage.total_ratio() < before, "shots from behind get through")
	# The shield drops by itself after 5 s and recharges for 8.
	while guard.shield_up():
		await physics_frame
	_check(guard.countermeasure_cooldown > 7.0, "after 5 s it comes down and recharges (%.1f s)" % guard.countermeasure_cooldown)
	await _press_equipment(guard)
	_check(not guard.shield_up(), "it cannot go up again while recharging")
	guard.countermeasure_cooldown = 0.0
	await _press_equipment(guard)
	_check(guard.shield_up(), "once recharged it goes up again")
	await _press_equipment(guard)
	_check(not guard.shield_up() and guard.countermeasure_cooldown > 7.0, "pressing F again drops it early, and it recharges")
	gunner.queue_free()

	# Ramming: an enemy the shield touches takes a melee hit and is shoved away.
	guard.countermeasure_cooldown = 0.0
	var rammed := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(0.0, 0.0, -14.0))
	await _frames(40)
	_aim(guard, rammed.shield_center())
	var hit_before := rammed.damage.total_ratio()
	var spot := rammed.global_position
	await _press_equipment(guard)
	guard.controls.throttle = 1.0
	for i in 90:
		_aim(guard, rammed.shield_center())
		await physics_frame
		if rammed.damage.total_ratio() < hit_before:
			break
	guard.controls.throttle = 0.0
	_check(rammed.damage.total_ratio() < hit_before, "running into an enemy with the shield up hits it")
	await _frames(15)
	_check(rammed.global_position.distance_to(spot) > 1.0, "and shoves it back (%.1f m)" % rammed.global_position.distance_to(spot))

	# Blades swung from in front of a shield do nothing.
	guard.drop_shield()
	guard.countermeasure_cooldown = 0.0
	rammed.queue_free()
	var slicer := _make("lion", {"primary": "side_blades", "secondary": "autocannon", "equipment": "none"}, 3, Vector3(guard.global_position.x + 6.5, 0.0, guard.global_position.z))
	await _frames(40)
	_aim(guard, slicer.shield_center())
	await _press_equipment(guard)
	var guard_before := guard.damage.total_ratio()
	slicer.controls.fire_primary = true
	await _frames(2)
	slicer.controls.fire_primary = false
	await _frames(10)
	_check(is_equal_approx(guard.damage.total_ratio(), guard_before), "a blade swung into the front of a shield does nothing")
	guard.queue_free()
	slicer.queue_free()
	await _frames(2)
