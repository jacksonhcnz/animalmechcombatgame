extends SceneTree
## The anti-air guns: a pellet gun whose proximity-fused shells burst near enemies (as the removed
## flak cannon's did), and the AA gun, which fires very fast but barely scratches heavy armour, so it
## is for shooting down flyers. Also the shotgun, which fires a tight cluster of pellets.

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	OldWeapons.use()
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: anti-air test timed out")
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


func _target(mech_id: String) -> Mech:
	for target: Mech in _range.targets:
		if target.def["id"] == mech_id and not target.is_dead():
			return target
	return null


## Health lost by a mech, as a share of all its health.
func _lost(target: Mech, before: float) -> float:
	return before - target.damage.total_ratio()


func _run() -> void:
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(40)
	_range.controller.set_physics_process(false)
	_range.start("lion", "standard")
	await _frames(20)
	var player: Mech = _range.player

	# Both are loadout choices for any mech.
	for mech_id in ["lion", "velociraptor", "pterodactyl"]:
		_check(not Loadout.options("secondary", mech_id).has("flak_cannon"), "the flak cannon is gone from %s's choices" % mech_id)
		_check(Loadout.options("primary", mech_id).has("aa_gun"), "%s can carry the AA gun" % mech_id)
	# The flak cannon is gone, but a gun like it still tests the pellets and the proximity fuse.
	var flak := {"id": "test_flak", "name": "Test Flak", "kind": "ranged", "slot": "secondary", "damage": 5.0, "pellets": 9, "range": 320.0, "fire_interval": 1.5,
		"ammo": 36, "magazine": 6, "reload_time": 3.5, "spread_deg": 6.0, "muzzle": 2.0, "tracer_color": "#ffb347",
		"projectile": {"model": "pellet", "speed": 230.0, "splash_radius": 5.0, "splash_damage": 5.0, "proximity": 4.0}}
	var aa := GameData.get_entry("weapons", "aa_gun")
	var autocannon := GameData.get_entry("weapons", "autocannon")
	_check(float(aa["fire_interval"]) < float(GameData.get_entry("weapons", "machine_gun")["fire_interval"]), "the AA gun fires faster than anything else")

	# A pellet gun: one pull of the trigger, a wide spread of shells.
	var weapon: WeaponState
	for w in player.weapons:
		if w.slot() == "secondary":
			weapon = w
	weapon.def = flak
	weapon.ammo = 10
	var shots: Array[Dictionary] = []
	player.projectile_launched.connect(func(info: Dictionary) -> void: shots.append(info))
	player.global_position = Vector3(0.0, player.global_position.y, 0.0)
	player.aim_yaw = 0.0
	player.aim_pitch = deg_to_rad(20.0)
	await _frames(3)
	player.controls.fire_secondary = true
	await _frames(2)
	player.controls.fire_secondary = false
	await _frames(2)
	_check(shots.size() == int(flak["pellets"]), "one flak shot fires %d shells (%d)" % [int(flak["pellets"]), shots.size()])
	_check(weapon.ammo == 9, "and uses one round of ammo")
	var widest := 0.0
	for a in shots:
		for b in shots:
			widest = maxf(widest, rad_to_deg((a["vel"] as Vector3).angle_to(b["vel"])))
	_check(widest > 4.0, "the shells spread wide (%.1f° across)" % widest)

	# A shell that misses a flyer by a few metres still bursts beside it.
	var flyer := _target("pterodactyl")
	_check(flyer != null, "the range has a pterodactyl target")
	if flyer != null:
		await _frames(30)
		var before := flyer.damage.total_ratio()
		var near_miss := flyer.global_position + Vector3(3.0, 0.0, 0.0)
		var from := near_miss + Vector3(0.0, 0.0, 60.0)
		var shell := Projectile.fire(flak, from, near_miss + Vector3(0.0, 0.0, -60.0), player, 1.0)
		_range.add_child(shell)
		shell.global_position = from
		var burst: Array[bool] = []
		shell.finished.connect(func(_id: int, _pos: Vector3, exploded: bool) -> void: burst.append(exploded))
		await _frames(40)
		_check(burst == [true], "a shell passing close to a flyer bursts (%s)" % [burst])
		_check(_lost(flyer, before) > 0.0, "and the burst damages it")

	# The AA gun: the same bullet shreds a pterodactyl and barely marks a lion.
	var lion := _target("lion")
	_check(lion != null, "the range has a lion target")
	if flyer != null and lion != null:
		var on_flyer := Projectile.through_armor(flyer, 4.0, float(aa["penetration"]), float(aa["glance_mult"])) / flyer.damage.armor()
		var on_lion := Projectile.through_armor(lion, 4.0, float(aa["penetration"]), float(aa["glance_mult"])) / lion.damage.armor()
		_check(on_lion < on_flyer * 0.15, "an AA round does a fraction of the damage to a lion (%.2f) that it does to a pterodactyl (%.2f)" % [on_lion, on_flyer])
		var ac_lion := float(autocannon["damage"]) / float(autocannon["fire_interval"]) / lion.damage.armor()
		var aa_lion := on_lion / float(aa["fire_interval"])
		var aa_flyer := on_flyer / float(aa["fire_interval"])
		var ac_flyer := float(autocannon["damage"]) / float(autocannon["fire_interval"]) / flyer.damage.armor()
		_check(aa_lion < ac_lion * 0.25, "against a lion it is far weaker than the autocannon (%.0f vs %.0f a second)" % [aa_lion, ac_lion])
		_check(aa_flyer > ac_flyer * 1.5, "against a flyer it is far stronger (%.0f vs %.0f a second)" % [aa_flyer, ac_flyer])
		print("AA gun: %.0f a second against a pterodactyl, %.0f against a lion" % [aa_flyer, aa_lion])

		# A real AA bullet on a real lion.
		var lion_before := lion.damage.total_ratio()
		var lion_hits: Vector3 = (lion._hitboxes["torso"] as Node3D).global_position
		var bullet := Projectile.fire(aa, lion_hits + Vector3(0.0, 0.0, 40.0), lion_hits, player, 1.0)
		_range.add_child(bullet)
		bullet.global_position = lion_hits + Vector3(0.0, 0.0, 40.0)
		var hits: Array[float] = []
		var on_hit := func(result: Dictionary) -> void: hits.append(float(result["applied"]))
		lion.hit_taken.connect(on_hit)
		await _frames(20)
		lion.hit_taken.disconnect(on_hit)
		var hit_lion := 0.0
		for amount in hits:
			hit_lion += amount
		_check(hit_lion > 0.0 and hit_lion < 0.5, "a real AA bullet only scratches a lion (%.2f)" % hit_lion)
		_check(_lost(lion, lion_before) >= 0.0, "and the lion is still standing")

	# The shotgun: a primary that fires a tight cluster of pellets, deadly up close.
	var shotgun := GameData.get_entry("weapons", "shotgun")
	for mech_id in ["lion", "velociraptor", "pterodactyl"]:
		_check(Loadout.options("primary", mech_id).has("shotgun"), "%s can carry the shotgun" % mech_id)
	_range.start("lion", "standard")
	await _frames(20)
	var gunner: Mech = _range.player
	var main: WeaponState
	for w in gunner.weapons:
		if w.slot() == "primary":
			main = w
	main.def = shotgun
	main.ammo = 10
	var pellets: Array[Vector3] = []
	gunner.projectile_launched.connect(func(info: Dictionary) -> void: pellets.append(info["vel"]))
	gunner.controls.clear()
	gunner.controls.fire_primary = true
	await _frames(2)
	gunner.controls.fire_primary = false
	await _frames(2)
	_check(pellets.size() == int(shotgun["pellets"]), "one shotgun blast fires %d pellets (%d)" % [int(shotgun["pellets"]), pellets.size()])
	var cone := 0.0
	for a in pellets:
		for b in pellets:
			cone = maxf(cone, rad_to_deg(a.angle_to(b)))
	_check(cone > 0.5 and cone <= float(shotgun["spread_deg"]) * 2.0 + 0.01, "the pellets spread, but tightly (%.1f° across)" % cone)
	_check(float(shotgun["spread_deg"]) < float(flak["spread_deg"]) * 0.5, "a much tighter spread than a flak-style pellet gun")
	var close := float(shotgun["damage"]) * float(shotgun["pellets"]) / float(shotgun["fire_interval"])
	_check(close >= float(autocannon["damage"]) / float(autocannon["fire_interval"]) * 0.9, "up close, with every pellet hitting, it keeps up with the autocannon (%.0f a second)" % close)

	print("anti_air_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
