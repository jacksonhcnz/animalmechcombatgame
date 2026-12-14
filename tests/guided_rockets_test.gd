extends SceneTree
## Rockets: the rocket pod fires fast from a 16-round magazine and reloads; lock-on rockets lock
## on to an enemy kept in the aim and chase it; laser-guided rockets fly to wherever the laser
## (the aim) points while they are in the air. Run with:
##   godot --headless --path . --script tests/guided_rockets_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	OldWeapons.use()
	create_timer(150.0).timeout.connect(func() -> void:
		printerr("FAIL: guided rockets test timed out")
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
	_check(GameData.validate_all().is_empty(), "the game data is valid: %s" % [GameData.validate_all()])
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(30)
	_range.controller.set_physics_process(false)
	_test_defaults()
	await _test_rocket_pod()
	await _test_lock_on()
	await _test_height()
	await _test_laser()
	_test_guided_copy()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_defaults() -> void:
	_check(int(GameData.get_entry("weapons", "laser_rockets")["ammo"]) == 6, "6 laser-guided rockets")
	_check(int(GameData.get_entry("weapons", "lockon_rockets")["ammo"]) == 4, "4 lock-on rockets")
	var pod := GameData.get_entry("weapons", "rocket_pod")
	_check(int(pod["magazine"]) == 16 and int(pod["ammo"]) == 32, "the rocket pod holds 16, and 16 more to reload")
	for id in ["laser_rockets", "lockon_rockets"]:
		_check(Loadout.options("secondary").has(id) and Loadout.options("primary").has(id), "%s can go in either weapon slot" % id)
		for mech_id in ["lion", "velociraptor", "pterodactyl"]:
			var choice := {"primary": "autocannon", "secondary": id, "equipment": "none", "perk": "none"}
			_check(Loadout.fits(GameData.get_entry("mechs", mech_id), choice), "the %s can carry the %s with an autocannon" % [mech_id, id])


## A shooter with `secondary`, and an enemy 110 m ahead, still unless the test moves it.
func _setup(secondary: String) -> Array:
	_range.start("lion", "standard")
	await _frames(5)
	var shooter := Mech.create("lion", _range.rules, {"primary": "autocannon", "secondary": secondary, "equipment": "none", "perk": "none"})
	shooter.team = 1
	_range.add_child(shooter)
	shooter.global_position = Vector3(0.0, shooter.spawn_height(), 60.0)
	var target := Mech.create("lion", _range.rules)
	target.team = 3
	_range.add_child(target)
	target.set_physics_process(false)
	target.global_position = Vector3(-30.0, target.spawn_height() - Mech.SPAWN_DROP, -50.0)
	_range.player.global_position = Vector3(0.0, 40.0, 400.0)
	for dummy in _range.targets:
		dummy.global_position.y -= 500.0
	await _frames(5)
	return [shooter, target]


func _aim(shooter: Mech, point: Vector3) -> void:
	var direction := (point - shooter.aim_origin()).normalized()
	var local := shooter.global_transform.basis.orthonormalized().inverse() * direction
	shooter.aim_yaw = atan2(-local.x, -local.z)
	shooter.aim_pitch = asin(clampf(local.y, -1.0, 1.0))
	shooter._apply_aim_pivots()


func _weapon(mech: Mech, id: String) -> WeaponState:
	for weapon in mech.weapons:
		if weapon.def.get("id", "") == id:
			return weapon
	return null


func _clear(pair: Array) -> void:
	for node in pair:
		if is_instance_valid(node):
			node.queue_free()
	for shot in get_nodes_in_group_safe("guided_shots"):
		shot.queue_free()
	await _frames(2)


func get_nodes_in_group_safe(group: String) -> Array:
	return root.get_tree().get_nodes_in_group(group)


func _test_rocket_pod() -> void:
	var pair: Array = await _setup("rocket_pod")
	var shooter: Mech = pair[0]
	var pod := _weapon(shooter, "rocket_pod")
	var shots := [0]
	shooter.projectile_launched.connect(func(_info: Dictionary) -> void: shots[0] += 1)
	_aim(shooter, Vector3(0.0, 10.0, -300.0))
	shooter.controls.fire_secondary = true
	var frames := 0
	while shots[0] < 16 and frames < 400:
		await physics_frame
		frames += 1
	_check(shots[0] == 16 and frames < 60 * 16 * 0.25, "it fires 16 rockets fast (%d in %.1f s)" % [shots[0], frames / 60.0])
	_check(pod.reloading() and pod.loaded == 0, "then reloads")
	await _frames(60)
	_check(shots[0] == 16, "nothing fires while it reloads")
	await _frames(int(pod.reload_time() * 60.0) + 10)
	_check(shots[0] > 16, "after the reload it fires again")
	while shots[0] < 40 and frames < 1500:
		await physics_frame
		frames += 1
	_check(shots[0] == 32 and pod.ammo == 0, "16 and 16 more, and then it is empty (%d fired)" % shots[0])
	shooter.controls.fire_secondary = false
	await _clear(pair)


func _test_lock_on() -> void:
	var pair: Array = await _setup("lockon_rockets")
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	target.velocity = Vector3(10.0, 0.0, 0.0)
	# Tough enough to live through the rocket, so it can be locked again.
	target.damage = DamageModel.new(target.def, Ruleset.from_dict({"durability_mult": 10.0}))
	var frames := 0
	var locked_at := -1
	while frames < 150:
		target.global_position += target.velocity / 60.0
		_aim(shooter, Targeting.target_point(target))
		await physics_frame
		frames += 1
		if locked_at < 0 and Guidance.locked(shooter):
			locked_at = frames
	_check(shooter.lock_target == target, "keeping the aim on an enemy picks it for the lock")
	_check(locked_at > 60 and locked_at < 85, "the lock takes about 1.2 s (%.2f s)" % (locked_at / 60.0))
	var before := target.damage.total_ratio()
	shooter.controls.fire_secondary = true
	await physics_frame
	shooter.controls.fire_secondary = false
	var guided := get_nodes_in_group_safe("guided_shots")
	_check(guided.size() == 1 and (guided[0] as Projectile).guide_target == target, "fired locked, the rocket chases the enemy")
	# The enemy keeps moving, and the aim leaves it: the rocket still finds it.
	_aim(shooter, Vector3(80.0, 30.0, -200.0))
	for i in 300:
		target.global_position += target.velocity / 60.0
		await physics_frame
		if target.damage.total_ratio() < before:
			break
	_check(target.damage.total_ratio() < before, "the lock-on rocket hits the moving enemy")
	_check(shooter.lock_target == null, "with the aim off the enemy, the lock is lost")
	# A turn of the aim away and back starts the lock again from nothing.
	_aim(shooter, Targeting.target_point(target))
	await _frames(20)
	_check(shooter.lock_ratio > 0.0 and not Guidance.locked(shooter), "a new lock starts from the beginning")
	await _clear(pair)


## The homing launcher only follows enemies more than 10 m off the ground.
func _test_height() -> void:
	# As the game has it, not the test copy that locks on to anything.
	(GameData.test_entries["weapons"] as Dictionary).erase("lockon_rockets")
	GameData._cache.erase("weapons/hornet_homing")
	_check(float(GameData.get_entry("weapons", "hornet_homing")["guidance"]["min_height"]) == 10.0, "the homing launcher needs 10 m of height")
	var pair: Array = await _setup("hornet_homing")
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	for i in 120:
		_aim(shooter, Targeting.target_point(target))
		await physics_frame
	_check(shooter.lock_target == null, "an enemy on the ground can't be locked")
	_check(not Guidance.wants_lock(shooter, _weapon(shooter, "hornet_homing").def, target), "so a computer pilot doesn't wait for a lock")
	target.global_position.y += 8.0 - target.global_position.y
	await _frames(3)
	_aim(shooter, Targeting.target_point(target))
	await _frames(5)
	_check(shooter.lock_target == null, "nor one 8 m up")
	target.global_position.y = 25.0
	for i in 120:
		_aim(shooter, Targeting.target_point(target))
		await physics_frame
	_check(Guidance.locked(shooter), "one 25 m up can")
	shooter.controls.fire_secondary = true
	await physics_frame
	shooter.controls.fire_secondary = false
	var rocket := get_nodes_in_group_safe("guided_shots")[0] as Projectile
	await _frames(15)
	target.global_position.y = 4.0
	await _frames(2)
	var heading := rocket.velocity.normalized()
	await _frames(10)
	_check(is_instance_valid(rocket) and rocket.velocity.normalized().distance_to(heading) < 0.001, "a rocket stops following an enemy that dives under 10 m")
	await _clear(pair)


func _test_laser() -> void:
	var pair: Array = await _setup("laser_rockets")
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	var before := target.damage.total_ratio()
	# Fired well off to the side, the rocket then follows the laser as it moves onto the enemy.
	var away := Targeting.target_point(target) + Vector3(70.0, 15.0, 0.0)
	_aim(shooter, away)
	await physics_frame
	_aim(shooter, away)
	shooter.controls.fire_secondary = true
	await physics_frame
	shooter.controls.fire_secondary = false
	var guided := get_nodes_in_group_safe("guided_shots")
	_check(guided.size() == 1 and (guided[0] as Projectile).guide_laser, "a laser-guided rocket is in the air")
	await _frames(10)
	var rocket: Projectile = guided[0] if not guided.is_empty() else null
	_check(rocket != null and rocket.laser_on, "its laser shines while it flies")
	if rocket != null:
		_check(rocket.laser_to.distance_to(shooter.aim_point()) < 1.0, "from the launcher to the spot the aim is on")
	for i in 400:
		_aim(shooter, Targeting.target_point(target))
		await physics_frame
		if target.damage.total_ratio() < before:
			break
	_check(target.damage.total_ratio() < before, "the rocket turns and flies to the laser spot on the enemy")
	await _clear(pair)


func _test_guided_copy() -> void:
	var real := Projectile.new()
	real.id = 99
	real.guide_laser = true
	real.velocity = Vector3(0, 0, -80)
	real.position = Vector3(1, 2, 3)
	real.laser_on = true
	real.laser_from = Vector3.ZERO
	real.laser_to = Vector3(0, 0, -100)
	var info := real.to_info()
	_check(bool(info["guided"]), "a client is told the rocket is guided")
	var copy := Projectile.from_info(info)
	_range.add_child(copy)
	var state := [99, Vector3(5, 6, 7), Vector3(10, 0, -70), true, Vector3.ZERO, Vector3(0, 0, -120)]
	copy.apply_guided_state(state)
	_check(copy.global_position == Vector3(5, 6, 7) and copy.velocity == Vector3(10, 0, -70) and copy.laser_on, "and its copy follows the server's course and laser")
	copy.queue_free()
	real.free()
