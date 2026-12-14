extends SceneTree
## Flares and smoke screens: flares break lock-ons (and stop new ones for a few seconds) and pull
## lock-on rockets after them; smoke hides a mech from lock-ons, the targeting computer and
## computer pilots, and makes a chasing rocket lose it. Run with:
##   godot --headless --path . --script tests/countermeasures_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	OldWeapons.use()
	create_timer(150.0).timeout.connect(func() -> void:
		printerr("FAIL: countermeasures test timed out")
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
	_check(Loadout.validate().is_empty(), "loadout data is valid: %s" % [Loadout.validate()])
	_check(GameData.validate_all().is_empty(), "game data is valid: %s" % [GameData.validate_all()])
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(30)
	_range.controller.set_physics_process(false)
	_test_equipment()
	await _test_flares_break_lock()
	await _test_flares_decoy()
	await _test_smoke()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_equipment() -> void:
	for id in ["flares", "smoke_screen"]:
		_check(GameData.ids("equipment").has(id), "%s is equipment" % id)
		for mech_id in ["lion", "velociraptor", "pterodactyl"]:
			var choice := {"primary": "autocannon", "secondary": "rocket_pod", "equipment": id, "perk": "none"}
			_check(Loadout.fits(GameData.get_entry("mechs", mech_id), choice), "the %s can carry %s with the default weapons" % [mech_id, id])
	var flares := Mech.create("lion", _range.rules, {"equipment": "flares"})
	var smoke := Mech.create("lion", _range.rules, {"equipment": "smoke_screen"})
	_check(flares.countermeasure_charges == 4 and Countermeasures.kind(flares) == "flares", "4 lots of flares")
	_check(smoke.countermeasure_charges == 2 and Countermeasures.kind(smoke) == "smoke", "2 smoke screens")
	flares.free()
	smoke.free()


## A shooter with lock-on rockets, and an enemy with `equipment` 110 m ahead.
func _setup(equipment: String) -> Array:
	Countermeasures.clear_smoke()
	_range.start("lion", "standard")
	await _frames(5)
	var shooter := Mech.create("lion", _range.rules, {"primary": "autocannon", "secondary": "lockon_rockets", "equipment": "targeting_computer", "perk": "none"})
	shooter.team = 1
	_range.add_child(shooter)
	shooter.global_position = Vector3(0.0, shooter.spawn_height(), 60.0)
	var target := Mech.create("lion", _range.rules, {"primary": "autocannon", "secondary": "rocket_pod", "equipment": equipment, "perk": "none"})
	target.team = 3
	_range.add_child(target)
	target.global_position = Vector3(-30.0, target.spawn_height(), -50.0)
	_range.player.global_position = Vector3(0.0, 40.0, 400.0)
	for dummy in _range.targets:
		dummy.global_position.y -= 500.0
	await _frames(30)
	return [shooter, target]


func _aim(shooter: Mech, point: Vector3) -> void:
	var direction := (point - shooter.aim_origin()).normalized()
	var local := shooter.global_transform.basis.orthonormalized().inverse() * direction
	shooter.aim_yaw = atan2(-local.x, -local.z)
	shooter.aim_pitch = asin(clampf(local.y, -1.0, 1.0))
	shooter._apply_aim_pivots()


func _hold_lock(shooter: Mech, target: Mech, frames: int) -> void:
	for i in frames:
		_aim(shooter, Targeting.target_point(target))
		await physics_frame


func _use(mech: Mech) -> void:
	mech.controls.use_equipment = true
	await physics_frame
	mech.controls.use_equipment = false
	await physics_frame


func _clear(pair: Array) -> void:
	for node in pair:
		if is_instance_valid(node):
			node.queue_free()
	for shot in get_root().get_tree().get_nodes_in_group("guided_shots"):
		shot.queue_free()
	await _frames(2)


func _test_flares_break_lock() -> void:
	var pair: Array = await _setup("flares")
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	await _hold_lock(shooter, target, 90)
	_check(Guidance.locked(shooter), "the shooter locks on")
	var effects_before := _range.find_children("*", "CountermeasureEffect", true, false).size()
	await _use(target)
	_check(target.countermeasure_charges == 3, "flares fired (3 left)")
	_check(not Guidance.locked(shooter) and shooter.lock_ratio == 0.0, "flares break the lock")
	_check(_range.find_children("*", "CountermeasureEffect", true, false).size() > effects_before, "and the flares show")
	await _hold_lock(shooter, target, 120)
	_check(shooter.lock_ratio == 0.0, "for a few seconds no new lock can be made")
	await _use(target)
	_check(target.countermeasure_charges == 3, "a second burst needs the cooldown first")
	await _hold_lock(shooter, target, 130)
	_check(Guidance.locked(shooter), "then the lock can be made again")
	await _clear(pair)


func _test_flares_decoy() -> void:
	var pair: Array = await _setup("flares")
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	await _hold_lock(shooter, target, 90)
	shooter.controls.fire_secondary = true
	await physics_frame
	shooter.controls.fire_secondary = false
	var rockets := get_root().get_tree().get_nodes_in_group("guided_shots")
	_check(rockets.size() == 1 and (rockets[0] as Projectile).guide_target == target, "a locked rocket is chasing the target")
	var before := target.damage.total_ratio()
	await _frames(20)
	await _use(target)
	var rocket: Projectile = rockets[0] if not rockets.is_empty() and is_instance_valid(rockets[0]) else null
	_check(rocket != null and rocket.guide_target == null and rocket._decoyed, "flares pull the rocket off the target and after them")
	await _frames(240)
	_check(target.damage.total_ratio() > before - 0.02, "and it misses (or only singes) the target (%.3f to %.3f)" % [before, target.damage.total_ratio()])
	await _clear(pair)


func _test_smoke() -> void:
	var pair: Array = await _setup("smoke_screen")
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	await _hold_lock(shooter, target, 90)
	_check(Guidance.locked(shooter), "the shooter locks on")
	shooter.controls.fire_secondary = true
	await physics_frame
	shooter.controls.fire_secondary = false
	var rockets := get_root().get_tree().get_nodes_in_group("guided_shots")
	await _use(target)
	_check(target.countermeasure_charges == 1, "a smoke screen goes up (1 left)")
	await _frames(int(Countermeasures.SMOKE_GROW * 60.0) + 5)
	await _hold_lock(shooter, target, 10)
	_check(shooter.lock_target == null, "no lock through the smoke")
	_check(not Targeting.targets(shooter).has(target), "and no targeting-computer mark")
	_check(not rockets.is_empty() and (not is_instance_valid(rockets[0]) or (rockets[0] as Projectile).guide_target == null), "the rocket chasing it loses it in the smoke")
	_check(Countermeasures.smoke_blocks(shooter.aim_origin(), Targeting.target_point(target)), "computer pilots cannot see through it either")
	var side := target.global_position + Vector3(60.0, 0.0, 0.0)
	_check(not Countermeasures.smoke_blocks(shooter.aim_origin(), side + Vector3.UP * 3.0), "it only hides what is in or behind it")
	# Smoke thins away after its time.
	Countermeasures.clear_smoke()
	Countermeasures.add_smoke(target.global_position, 14.0, 0.5)
	await _frames(50)
	_check(not Countermeasures.smoke_blocks(shooter.aim_origin(), Targeting.target_point(target)), "after it clears, it hides nothing")
	await _clear(pair)
