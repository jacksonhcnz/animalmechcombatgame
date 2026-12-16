extends SceneTree
## Close combat gear: the Thruster's charge, the Side Blades (katana blades held out with the fire
## button and folded away otherwise; while they are out they knock out whatever part of an enemy they touch) and the Energy Shield (a hood round the
## front, on a weapon button, that stops shots, blasts and blades for up to 5 s and rams whoever
## it touches). Also that the flak cannon and flak burst are gone. Run with:
##   godot --headless --path . --script tests/close_combat_test.gd

var _checks := 0
var _failures := 0
var _range: Node


func _initialize() -> void:
	OldWeapons.use()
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
	_check(Loadout.complete({"secondary": "flak_cannon"})["secondary"] == "hornet_launcher", "a saved loadout with the flak cannon gets the default gun instead")
	_check(GameData.get_entry("weapons", "flak_burst").is_empty(), "the flak burst is gone too")
	_check(GameData.get_entry("equipment", "booster")["name"] == "Thruster", "the booster is now the Thruster")
	for mech_id in ["lion", "velociraptor", "pterodactyl"]:
		var mech_def := GameData.get_entry("mechs", mech_id)
		_check(Loadout.options("primary", mech_id).has("side_blades") and Loadout.options("secondary", mech_id).has("side_blades"), "the %s can take the side blades in either weapon slot" % mech_id)
		_check(Loadout.options("primary", mech_id).has("energy_shield") and Loadout.options("secondary", mech_id).has("energy_shield"), "the %s can take the energy shield in either weapon slot" % mech_id)
		_check(not Loadout.options("equipment", mech_id).has("energy_shield"), "the shield is a weapon now, not equipment")
		_check(Loadout.complete({"primary": "side_blades", "secondary": "energy_shield", "equipment": "booster"}, mech_id)["primary"] == "side_blades", "the %s can carry the blades, the shield and the Thruster together" % mech_id)
	var twice := Loadout.complete({"primary": "side_blades", "secondary": "side_blades"})
	_check(twice["primary"] == "side_blades" and twice["secondary"] == "hornet_launcher", "the side blades can only be carried once")
	twice = Loadout.complete({"primary": "energy_shield", "secondary": "energy_shield"})
	_check(twice["secondary"] == "hornet_launcher", "and so can the shield")
	_check(GameData.ids("weapons").find("flak_cannon") < 0 and GameData.ids("weapons").find("flak_burst") < 0, "the retired guns never show up, even if an old file is left behind")
	_check(not Loadout.options("primary", "lion").has("claw_strike"), "the mechs' own claws stay out of the weapon slots")
	for mech_id in ["lion", "pterodactyl"]:
		var bare := Loadout.apply(GameData.get_entry("mechs", mech_id), {"primary": "side_blades", "secondary": "energy_shield"})
		var armed := Loadout.apply(GameData.get_entry("mechs", mech_id), {"primary": "side_blades", "secondary": "autocannon"})
		var kinds := func(d: Dictionary) -> Array: return d["parts"].map(func(part: Dictionary) -> String: return str(part.get("kind", "")))
		_check(not kinds.call(bare).has("mast") and not kinds.call(bare).has("pod"), "with no gun, the %s has no gun mast or pods" % mech_id)
		_check(kinds.call(armed).has("mast") and kinds.call(armed).has("pod"), "with a gun, the %s keeps its gun mast" % mech_id)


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
	await _frames(40)
	moved = lion.global_position - start
	_check(moved.dot(ahead) > 45.0, "standing still, the charge goes straight ahead, about 60 m (%.1f m)" % moved.dot(ahead))
	_check(lion.countermeasure_charges == 4 and lion.countermeasure_cooldown > 0.0, "a charge is used and the next waits")
	# Walking sideways, it charges sideways: the direction of travel.
	await _frames(int(2.0 * 60))
	lion.controls.strafe = 1.0
	await _frames(40)
	start = lion.global_position
	var right := lion.global_transform.basis.x
	var walked := 0.0
	await _press_equipment(lion)
	await _frames(70)
	lion.controls.strafe = 0.0
	moved = lion.global_position - start
	walked = float(lion.def["base"]["speed"]) * (73.0 / 60.0)
	_check(moved.dot(right) > walked + 35.0, "moving sideways, the charge goes sideways (%.1f m; walking alone covers %.1f m)" % [moved.dot(right), walked])
	_check(absf(moved.dot(ahead)) < 6.0, "and not forward (%.1f m)" % moved.dot(ahead))
	# A charge into a wall stops at the wall.
	lion.queue_free()
	await _frames(2)


func _press(mech: Mech, slot: String) -> void:
	if slot == "primary":
		mech.controls.fire_primary = true
	else:
		mech.controls.fire_secondary = true
	await _frames(2)
	mech.controls.fire_primary = false
	mech.controls.fire_secondary = false
	await _frames(1)


func _knocked(mech: Mech) -> Array:
	var parts := []
	for part: Dictionary in mech.def["parts"]:
		if mech.damage.is_part_disabled(str(part["id"])):
			parts.append(part["id"])
	return parts


func _test_blades() -> void:
	await _clear()
	var slicer := _make("lion", {"primary": "side_blades", "secondary": "autocannon", "equipment": "none"}, 1, Vector3(0.0, 0.0, 0.0))
	var victim := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(6.0, 0.0, 0.0))
	var far := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(0.0, 0.0, -45.0))
	await _frames(45)
	_check(slicer.get("_katanas").size() == 2, "a katana on each side")
	_check(not slicer.blades_out and slicer.blades_unfold == 0.0, "the blades start folded away")
	var before := victim.damage.total_ratio()
	await _frames(30)
	_check(is_equal_approx(victim.damage.total_ratio(), before), "folded, they cut nothing alongside")
	var far_before := far.damage.total_ratio()
	# Right alongside: 6 m off the slicer's right flank.
	victim.global_position = slicer.global_position + slicer.global_transform.basis.x.normalized() * 6.0
	await _frames(5)
	slicer.controls.fire_primary = true
	await _frames(2)
	_check(slicer.blades_out, "holding fire swings them out")
	await _frames(40)
	_check(slicer.blades_unfold == 1.0, "they are all the way out")
	var knocked := _knocked(victim)
	_check(not knocked.is_empty() or victim.is_dead(), "out, a blade touching the enemy alongside knocks out the part it touches (%s)" % [knocked])
	_check(is_equal_approx(far.damage.total_ratio(), far_before), "an enemy well ahead is not touched")
	var lines := slicer.blade_lines()
	_check(lines.size() == 2 and absf((lines[1][1] - lines[1][0]).normalized().dot(slicer.global_transform.basis.x)) > 0.9, "out, the blades point to the sides")
	slicer.controls.fire_primary = false
	await _frames(40)
	_check(not slicer.blades_out and slicer.blades_unfold == 0.0 and slicer.blade_lines().is_empty(), "letting go folds them away")
	victim.queue_free()
	var second := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(-6.0, 0.0, 0.0))
	await _frames(20)
	second.global_position = slicer.global_position - slicer.global_transform.basis.x.normalized() * 6.0
	await _frames(40)
	_check(_knocked(second).is_empty(), "folded again, they cut nothing")
	slicer.queue_free()
	second.queue_free()
	far.queue_free()
	await _frames(2)


func _test_shield() -> void:
	await _clear()
	var guard := _make("lion", {"primary": "autocannon", "secondary": "energy_shield", "equipment": "none"}, 1, Vector3(0.0, 0.0, 0.0))
	var gunner := _make("lion", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(0.0, 0.0, -70.0))
	await _frames(45)
	_check(not guard.shield_up(), "the shield starts down")
	_aim(guard, gunner.shield_center())
	await _press(guard, "secondary")
	_check(guard.shield_up() and guard.shield_left > 4.5, "its fire button raises the shield for 5 s (%.2f)" % guard.shield_left)
	var c := guard.shield_center()
	var facing := guard.shield_facing()
	var side := facing.cross(Vector3.UP).normalized()
	_check(guard.shield_covers(c + facing * 50.0), "it covers straight ahead")
	_check(guard.shield_covers(c + facing * 5.0 + Vector3.UP * 30.0) and guard.shield_covers(c + facing * 5.0 + side * 30.0), "and wraps up over the top and round the sides in front of the shoulders")
	var ahead: Variant = guard.shield_point(c + facing * 60.0, c)
	_check(ahead != null and absf((ahead as Vector3).distance_to(c) - guard.shield_axes().x) < 0.1, "the shell stands out past the nose")
	var over: Variant = guard.shield_point(c + Vector3.UP * 60.0 + facing * 0.5, c + facing * 0.5)
	_check(over != null and (over as Vector3).y > guard.global_position.y + 6.0, "and curves up over the guns (top at %.1f m)" % ((over as Vector3).y - guard.global_position.y if over != null else 0.0))
	_check(not guard.shield_covers(c - facing * 50.0), "and nothing behind")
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
	_check(guard.shield_recharge > 7.0, "after 5 s it comes down and recharges (%.1f s)" % guard.shield_recharge)
	await _press(guard, "secondary")
	_check(not guard.shield_up(), "it cannot go up again while recharging")
	guard.shield_recharge = 0.0
	await _press(guard, "secondary")
	_check(guard.shield_up(), "once recharged it goes up again")
	await _press(guard, "secondary")
	_check(not guard.shield_up() and guard.shield_recharge > 7.0, "pressing fire again drops it early, and it recharges")
	gunner.queue_free()

	# Ramming: an enemy the shield touches takes a melee hit and is shoved away.
	guard.shield_recharge = 0.0
	var rammed := _make("velociraptor", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none"}, 3, Vector3(0.0, 0.0, -14.0))
	await _frames(40)
	_aim(guard, rammed.shield_center())
	var hit_before := rammed.damage.total_ratio()
	var spot := rammed.global_position
	await _press(guard, "secondary")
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

	# A blade against the front of a shield does nothing.
	guard.drop_shield()
	guard.shield_recharge = 0.0
	rammed.queue_free()
	var slicer := _make("lion", {"primary": "side_blades", "secondary": "autocannon", "equipment": "none"}, 3, Vector3(guard.global_position.x + 7.0, 0.0, guard.global_position.z))
	await _frames(40)
	slicer.global_position = guard.global_position - slicer.global_transform.basis.x.normalized() * 7.0
	await _frames(5)
	_aim(guard, slicer.shield_center())
	await _press(guard, "secondary")
	var guard_before := guard.damage.total_ratio()
	slicer.controls.fire_primary = true
	await _frames(40)
	_check(slicer.blades_unfold == 1.0, "the blades are out against the shield")
	_check(is_equal_approx(guard.damage.total_ratio(), guard_before), "a blade against the front of a shield does nothing")
	slicer.controls.fire_primary = false
	guard.queue_free()
	slicer.queue_free()
	await _frames(2)
