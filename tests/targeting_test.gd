extends SceneTree
## The Targeting Computer: it works out where to aim at a moving enemy (the lead point), the HUD
## marks it, and a shot fired with the aim on the mark hits an enemy that keeps going the same
## way, where a shot aimed at the enemy itself misses. Run with:
##   godot --headless --path . --script tests/targeting_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	OldWeapons.use()
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: targeting test timed out")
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
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(30)
	_range.controller.set_physics_process(false)
	_test_equipment()
	await _test_hit("autocannon", true)
	await _test_hit("autocannon", false)
	await _test_hit("aa_gun", true)
	await _test_hit("grenade_launcher", true)
	await _test_lock()
	await _test_markers()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_equipment() -> void:
	_check(GameData.ids("equipment").has("targeting_computer"), "the Targeting Computer is equipment")
	_check(Loadout.validate().is_empty(), "loadout data is valid: %s" % [Loadout.validate()])
	for id in ["lion", "velociraptor", "pterodactyl"]:
		var choice := {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "targeting_computer", "perk": "none"}
		_check(Loadout.fits(GameData.get_entry("mechs", id), choice), "the %s can carry it with the default weapons" % id)
		var def := Loadout.apply(GameData.get_entry("mechs", id), choice)
		_check(not (def["targeting"] as Dictionary).is_empty(), "the %s's mech knows it has one" % id)
	var plain := Loadout.apply(GameData.get_entry("mechs", "lion"), {})
	_check((plain["targeting"] as Dictionary).is_empty(), "without it, there is no targeting computer")


## A shooter with the computer (or not), and an enemy 120 m ahead crossing from left to right.
func _setup(weapon_id: String, computer: bool) -> Array:
	_range.start("lion", "standard")
	await _frames(5)
	var rules: Ruleset = _range.rules
	var choice := {"primary": weapon_id if Loadout.options("primary").has(weapon_id) else "autocannon", "secondary": weapon_id if not Loadout.options("primary").has(weapon_id) else "rocket_pod", "equipment": "targeting_computer" if computer else "none", "perk": "none"}
	var shooter := Mech.create("lion", rules, choice)
	shooter.team = 1
	_range.add_child(shooter)
	shooter.global_position = Vector3(0.0, shooter.spawn_height(), 60.0)
	var target := Mech.create("lion", rules)
	target.team = 3
	_range.add_child(target)
	target.set_physics_process(false)  # moved by the test, steadily
	target.global_position = Vector3(-60.0, target.spawn_height() - Mech.SPAWN_DROP, -60.0)
	target.velocity = Vector3(14.0, 0.0, 0.0)
	# The range's own player and dummies out of the way.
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


func _weapon(shooter: Mech, weapon_id: String) -> WeaponState:
	for weapon in shooter.weapons:
		if weapon.def.get("id", "") == weapon_id:
			return weapon
	return null


func _test_hit(weapon_id: String, computer: bool) -> void:
	var pair: Array = await _setup(weapon_id, computer)
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	var weapon := _weapon(shooter, weapon_id)
	var slot := weapon.slot()
	var before := target.damage.total_ratio()
	# Aim with the computer at its mark, without it at the enemy itself (as a pilot would).
	var aim_at: Vector3 = Targeting.target_point(target)
	if computer:
		var lead: Variant = Targeting.lead(shooter, weapon, target)
		_check(lead != null, "%s: the computer finds a lead on a crossing enemy" % weapon_id)
		if lead == null:
			return
		aim_at = lead
		_check((lead as Vector3).x > target.global_position.x + 2.0, "%s: the lead is ahead of the enemy, the way it is going" % weapon_id)
	_aim(shooter, aim_at)
	await physics_frame
	_aim(shooter, aim_at)
	if slot == "primary":
		shooter.controls.fire_primary = true
	else:
		shooter.controls.fire_secondary = true
	await physics_frame
	shooter.controls.fire_primary = false
	shooter.controls.fire_secondary = false
	for i in 300:
		target.global_position += target.velocity / Engine.physics_ticks_per_second
		await physics_frame
		if target.damage.total_ratio() < before:
			break
	var hit := target.damage.total_ratio() < before
	if computer:
		_check(hit, "%s: aimed at the lead mark, the shot hits the moving enemy" % weapon_id)
	else:
		_check(not hit, "%s: without the computer, a shot aimed at the moving enemy itself misses" % weapon_id)
	shooter.queue_free()
	target.queue_free()
	await physics_frame


func _test_lock() -> void:
	var pair: Array = await _setup("autocannon", true)
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	var weapon := _weapon(shooter, "autocannon")
	var lead: Vector3 = Targeting.lead(shooter, weapon, target)
	var origin := shooter.aim_origin()
	var near: Variant = Targeting.locked_lead(shooter, weapon, origin, (lead + Vector3(1.0, 0.5, 0.0) - origin).normalized())
	_check(near != null and (near as Vector3).distance_to(lead) < 0.01, "an aim close to the mark (within the lock distance) locks on to it")
	var off: Variant = Targeting.locked_lead(shooter, weapon, origin, (lead + Vector3(12.0, 0.0, 0.0) - origin).normalized())
	_check(off == null, "an aim well off the mark does not")
	# Out of sight, out of mind: a wall between hides the enemy from the computer.
	var wall := StaticBody3D.new()
	wall.collision_layer = Mech.LAYER_WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 60.0, 2.0)
	shape.shape = box
	wall.add_child(shape)
	_range.add_child(wall)
	wall.global_position = Vector3(0.0, 20.0, 0.0)
	await _frames(2)
	_check(not Targeting.targets(shooter).has(target), "an enemy behind a wall gets no mark")
	wall.queue_free()
	await _frames(2)
	_check(Targeting.targets(shooter).has(target), "in sight again, it does")
	var friend := Mech.create("lion", _range.rules)
	friend.team = 1
	_range.add_child(friend)
	friend.global_position = target.global_position + Vector3(0.0, 0.0, 20.0)
	await _frames(2)
	_check(not Targeting.targets(shooter).has(friend), "team mates get no mark")
	friend.queue_free()
	shooter.queue_free()
	target.queue_free()
	await physics_frame


func _test_markers() -> void:
	var pair: Array = await _setup("autocannon", true)
	var shooter: Mech = pair[0]
	var target: Mech = pair[1]
	var camera := Camera3D.new()
	_range.add_child(camera)
	camera.global_position = shooter.aim_origin()
	camera.look_at(Targeting.target_point(target))
	camera.current = true
	var markers := LeadMarkers.new()
	root.add_child(markers)
	markers.refresh(shooter, camera, func(p: Vector2) -> Vector2: return p)
	var marks: Array = markers._marks
	_check(marks.size() == 2, "the HUD marks the lead for each gun (autocannon and rocket pod): %d" % marks.size())
	var colors := {}
	for mark in marks:
		colors[(mark["color"] as Color).to_html(false)] = true
	_check(colors.size() == 2, "each gun's mark is in its own tracer colour")
	var plain := Mech.create("lion", _range.rules)
	plain.team = 1
	_range.add_child(plain)
	plain.global_position = shooter.global_position + Vector3(10.0, 0.0, 0.0)
	await _frames(2)
	markers.refresh(plain, camera, func(p: Vector2) -> Vector2: return p)
	_check(markers._marks.is_empty(), "without the computer there are no marks")
	markers.queue_free()
	camera.queue_free()
	plain.queue_free()
	shooter.queue_free()
	target.queue_free()
	await physics_frame
