extends SceneTree
## How mechs move and carry their weight: crouching (lower, slower, steadier aim, sent to other
## players), the velociraptor's planted feet at a walk, run and sprint, leaning into speed changes
## and turns, tails swinging out of turns, jumps (push off, tuck, reach, absorb the landing), the
## melee lunge, and the pterodactyl's planted steps on the ground. Run with:
##   godot --headless --path . --script tests/movement_feel_test.gd

var _checks := 0
var _failures := 0
var _world: Node3D


func _initialize() -> void:
	OldWeapons.use()
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: movement feel test timed out")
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
	await process_frame
	_world = Node3D.new()
	root.add_child(_world)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000, 2, 4000)
	shape.shape = box
	shape.position.y = -1.0
	floor.add_child(shape)
	_world.add_child(floor)
	await _crouch()
	_planted_raptor()
	_weight()
	await _jump()
	_strike()
	_pterodactyl()
	print("movement_feel_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _spawn(id: String, at: Vector3) -> Mech:
	var mech := Mech.create(id, Ruleset.load_id("standard"), {"primary": "autocannon", "secondary": "", "equipment": "none", "perk": "none"})
	_world.add_child(mech)
	mech.global_position = at
	return mech


func _crouch() -> void:
	var cat := _spawn("lion", Vector3(0, 1, 0))
	await _frames(40)
	var torso: Node3D = cat.get_node("Rig").find_child("Hitbox_torso", true, false)
	var standing_torso := torso.global_position.y
	var standing_eye := cat.aim_origin().y
	cat.controls.vertical = -1.0
	await _frames(60)
	_check(cat.crouching, "holding Ctrl on the ground crouches")
	_check(standing_torso - torso.global_position.y > 0.6, "the body (and its hitbox) sinks (%.2f m)" % (standing_torso - torso.global_position.y))
	_check(standing_eye - cat.aim_origin().y > 0.6, "the view and the guns sink with it (%.2f m)" % (standing_eye - cat.aim_origin().y))
	cat.controls.throttle = 1.0
	cat.controls.sprint = true
	await _frames(90)
	var top := float(cat.def["base"]["speed"])
	var speed := Vector2(cat.velocity.x, cat.velocity.z).length()
	_check(absf(speed - top * 0.55) < 0.6, "crouched it moves at about half speed, sprint or not (%.1f of %.1f m/s)" % [speed, top])
	# Shots spread less.
	var forward := Vector3(0, 0, -1)
	var spread := deg_to_rad(4.0)
	var crouched_total := 0.0
	for i in 400:
		crouched_total += cat._apply_spread(forward, spread).angle_to(forward)
	cat.controls.vertical = 0.0
	cat.controls.throttle = 0.0
	cat.controls.sprint = false
	await _frames(5)
	_check(not cat.crouching, "letting go stands up")
	var standing_total := 0.0
	for i in 400:
		standing_total += cat._apply_spread(forward, spread).angle_to(forward)
	_check(crouched_total < standing_total * 0.8, "crouched, shots spread less (%.3f vs %.3f)" % [crouched_total / 400.0, standing_total / 400.0])
	await _frames(60)
	_check(absf(torso.global_position.y - standing_torso) < 0.15, "standing up, the body rises again")
	# Jumping out of a crouch stands up and jumps.
	cat.controls.vertical = -1.0
	await _frames(30)
	cat.controls.jump = true
	await _frames(3)
	cat.controls.jump = false
	_check(not cat.crouching and cat.velocity.y > 1.0, "jumping from a crouch jumps")
	cat.controls.vertical = 0.0
	await _frames(90)
	# Other players see it: the crouch rides in the snapshot.
	var session := NetSession.new()
	var entry := [7, Vector3.ZERO, 0.0, Vector3.ZERO, true, 0.0, 0.0, 0.0, 0.0, 0.0, false, true]
	var remote := Mech.create_remote("lion", Ruleset.load_id("standard"))
	_world.add_child(remote)
	session._buffers[7] = [{"t": 0.0, "pos": entry[1], "yaw": entry[2], "vel": entry[3], "gr": entry[4], "ay": 0.0, "ap": 0.0, "rx": 0.0, "rz": 0.0, "sh": 0.0, "bl": false, "cr": bool(entry[11])}]
	session._place_display_mech(7, remote)
	_check(remote.crouching, "another player's crouch shows on their mech")
	session.free()
	remote.queue_free()
	# A flyer doesn't crouch.
	var bird := _spawn("pterodactyl", Vector3(60, 2, 0))
	bird.controls.vertical = -1.0
	await _frames(20)
	_check(not bird.crouching, "a flyer never crouches")
	bird.queue_free()
	cat.queue_free()
	await _frames(2)


## Drives a remote mech straight ahead at `ratio` of its top speed, returning how far a planted
## foot slides and the gait it settles in.
func _drive(mech: Mech, ratio: float, frames: int, feet: Dictionary) -> Array:
	var base := float(mech.def["base"]["speed"])
	var dt := 1.0 / 60.0
	var z := mech.position.z
	var planted := {}
	var slip := 0.0
	var lowest := 99.0
	for k in frames:
		mech.velocity = Vector3(0, 0, -ratio * base)
		z -= ratio * base * dt
		mech.position = Vector3(mech.position.x, 0, z)
		mech.animator.update(dt)
		if k < frames / 2:
			continue
		for id in feet:
			var sole: Vector3 = mech.pivots[id].global_transform * feet[id]
			lowest = minf(lowest, sole.y)
			if sole.y < 0.06:
				if planted.has(id):
					slip = maxf(slip, absf(sole.z - float(planted[id])))
				else:
					planted[id] = sole.z
			else:
				planted.erase(id)
	var gait := ""
	for i in mech.animator._gait_w.size():
		if mech.animator._gait_w[i] > 0.9:
			gait = str(mech.animator._gaits[i]["name"])
	return [slip, gait, lowest]


func _planted_raptor() -> void:
	var raptor := Mech.create_remote("velociraptor", Ruleset.load_id("standard"))
	_world.add_child(raptor)
	raptor.set_physics_process(false)
	raptor.remote_grounded = true
	# The sole of each foot, from its ankle pivot: the foot's bottom under the ankle.
	var feet := {"metatarsus_l": Vector3(0.0, -1.5, -1.7), "metatarsus_r": Vector3(0.0, -1.5, -1.7)}
	for run in [[0.3, "walk", 0.2], [1.0, "run", 0.3], [1.5, "sprint", 0.4]]:
		var result := _drive(raptor, run[0], 420, feet)
		_check(result[1] == run[1], "at %.0f%% speed the raptor %ss (%s)" % [run[0] * 100.0, run[1], result[1]])
		_check(result[0] < run[2], "%s: a planted foot stays put (slides %.2f m)" % [run[1], result[0]])
		_check(result[2] > -0.15, "%s: feet don't sink into the ground (%.2f m)" % [run[1], result[2]])
	raptor.queue_free()


func _weight() -> void:
	var cat := Mech.create_remote("lion", Ruleset.load_id("standard"))
	_world.add_child(cat)
	cat.set_physics_process(false)
	cat.remote_grounded = true
	var base := float(cat.def["base"]["speed"])
	var dt := 1.0 / 60.0
	# Speeding up: nose down. Braking: nose up, sitting back.
	var lowest_pitch := 0.0
	var speed := 0.0
	for k in 60:
		speed = minf(base, speed + 25.0 * dt)
		cat.velocity = Vector3(0, 0, -speed)
		cat.animator.update(dt)
		lowest_pitch = minf(lowest_pitch, cat.animator._lean_pitch.x)
	_check(lowest_pitch < deg_to_rad(-2.0), "speeding up leans the nose down (%.1f deg)" % rad_to_deg(lowest_pitch))
	var highest_pitch := 0.0
	var lowest_posture := 0.0
	for k in 60:
		speed = maxf(0.0, speed - 30.0 * dt)
		cat.velocity = Vector3(0, 0, -speed)
		cat.animator.update(dt)
		highest_pitch = maxf(highest_pitch, cat.animator._lean_pitch.x)
		lowest_posture = minf(lowest_posture, cat.animator.posture_y)
	_check(highest_pitch > deg_to_rad(2.0), "braking lifts the nose (%.1f deg)" % rad_to_deg(highest_pitch))
	_check(lowest_posture < -0.1, "and the body sits back (%.2f m)" % lowest_posture)
	for k in 120:
		cat.velocity = Vector3.ZERO
		cat.animator.update(dt)
	_check(absf(cat.animator._lean_pitch.x) < deg_to_rad(0.3), "then settles level")
	# Turning left at speed: bank left (left side down, a positive roll); the tail swings out right.
	var bank := 0.0
	var tail := 0.0
	for k in 90:
		cat.rotation.y += 1.2 * dt
		var heading := -cat.global_transform.basis.z
		cat.velocity = heading * base
		cat.animator.update(dt)
		bank = maxf(bank, cat.animator._lean_roll.x)
		tail = minf(tail, (cat.animator._follow_yaw["tail"] as MechAnimator.Spring).x)
	_check(bank > deg_to_rad(2.0), "turning left banks into the turn (%.1f deg)" % rad_to_deg(bank))
	_check(tail < deg_to_rad(-3.0), "and the tail swings out of it (%.1f deg)" % rad_to_deg(tail))
	var tail_overshoot := 0.0
	for k in 120:
		var heading := -cat.global_transform.basis.z
		cat.velocity = heading * base
		cat.animator.update(dt)
		tail_overshoot = maxf(tail_overshoot, (cat.animator._follow_yaw["tail"] as MechAnimator.Spring).x)
	_check(tail_overshoot > 0.0, "coming out of the turn, the tail swings past straight before it settles")
	cat.queue_free()


func _jump() -> void:
	var raptor := _spawn("velociraptor", Vector3(0, 1, 80))
	await _frames(40)
	var rest_ankle: float = (raptor.global_transform.affine_inverse() * raptor.pivots["metatarsus_l"].global_position).y
	raptor.controls.jump = true
	await _frames(3)
	raptor.controls.jump = false
	var tucked := 0.0
	var rose := 0.0
	while not raptor.is_on_floor() or rose < 0.5:
		await physics_frame
		rose = maxf(rose, raptor.global_position.y)
		var ankle: float = (raptor.global_transform.affine_inverse() * raptor.pivots["metatarsus_l"].global_position).y
		tucked = maxf(tucked, ankle - rest_ankle)
		if rose > 0.5 and raptor.is_on_floor():
			break
	_check(rose > 2.0, "the raptor jumps (%.1f m)" % rose)
	_check(tucked > 0.6, "and tucks its feet up in the air (%.2f m)" % tucked)
	var dip := 0.0
	var rebound := 0.0
	for i in 90:
		await physics_frame
		dip = minf(dip, raptor.animator.posture_y)
		if dip < -0.1:
			rebound = maxf(rebound, raptor.animator.posture_y)
	_check(dip < -0.2, "landing, the body sinks to absorb it (%.2f m)" % dip)
	_check(rebound > 0.0, "then springs back up past where it stands")
	await _frames(90)
	_check(absf(raptor.animator.posture_y) < 0.03, "and settles")
	raptor.queue_free()
	await _frames(2)


func _strike() -> void:
	var cat := Mech.create_remote("lion", Ruleset.load_id("standard"))
	_world.add_child(cat)
	cat.set_physics_process(false)
	cat.remote_grounded = true
	for k in 30:
		cat.animator.update(1.0 / 60.0)
	var paw: Node3D = cat.get("_part_meshes")["paw_fr"]
	var rest := cat.to_local(paw.global_position)
	cat.animator.start_strike("claw")
	var lunge := 0.0
	var cocked := Vector3.ZERO
	var stab := Vector3.ZERO
	var raked := Vector3.ZERO
	var turned := 0.0
	for k in 60:
		cat.animator.update(1.0 / 60.0)
		lunge = minf(lunge, cat.rig.position.z)
		var t := float(cat.animator._strikes.get("claw", 1.0))
		var at := cat.to_local(paw.global_position)
		if t <= 0.22:
			cocked = at
		elif t <= 0.44:
			stab = at
		elif t <= 0.7:
			raked = at
		turned = maxf(turned, cat.rig.rotation.y)
	# The Lion's claw: the paw cocks up by its chest, stabs straight out in front of its face as
	# the body lunges, then rakes back and across to the left, the body twisting into it.
	_check(cocked.y > rest.y + 2.0 and absf(cocked.z - rest.z) < 0.8, "the lion's paw cocks up by its chest (%s from %s)" % [cocked.snapped(Vector3.ONE * 0.1), rest.snapped(Vector3.ONE * 0.1)])
	_check(stab.z < rest.z - 5.0 and stab.y > 3.0 and absf(stab.x - rest.x) < 0.6, "then stabs straight out ahead at head height (%s)" % stab.snapped(Vector3.ONE * 0.1))
	_check(raked.x < 0.0 and raked.z > stab.z + 3.0, "then claws back and across to the left (%s)" % raked.snapped(Vector3.ONE * 0.1))
	_check(lunge < -1.5, "the lion lunges forward behind the stab (%.2f m)" % lunge)
	_check(turned > deg_to_rad(12.0), "and twists into the rake (%.0f deg)" % rad_to_deg(turned))
	for k in 90:
		cat.animator.update(1.0 / 60.0)
	_check(absf(cat.rig.position.z) < 0.02, "and comes back")
	var pose := MechAnimator.strike_pose({"windup_deg": -30.0, "deg": 70.0}, 0.44)
	_check(pose.x > 70.0, "the strike snaps a little past the hit (%.0f deg)" % pose.x)
	var turn := MechAnimator.strike_rotation({"windup_deg": [10.0, -40.0, 0.0], "deg": [10.0, 60.0, 0.0]}, 0.44)
	_check(turn.y > 60.0 and is_equal_approx(turn.x, 10.0), "a strike can turn on every axis (%s)" % turn)
	var one := MechAnimator.strike_rotation({"axis": "z", "windup_deg": -30.0, "deg": 70.0}, 0.44)
	_check(is_equal_approx(one.z, pose.x) and one.x == 0.0, "a one-axis strike turns as it always did")
	var keys := [{"t": 0.2, "deg": [10.0, 0.0, 0.0]}, {"t": 0.4, "deg": [90.0, 0.0, 0.0], "ease": "snap"}]
	_check(is_equal_approx(MechAnimator.key_vector(keys, 0.2, "deg").x, 10.0) and MechAnimator.key_vector(keys, 0.3, "deg").x > 50.0, "keyed strikes pass through their poses (a snap is past halfway at mid-move)")
	_check(MechAnimator.key_vector(keys, 0.0, "deg") == Vector3.ZERO and MechAnimator.key_vector(keys, 1.0, "deg").is_zero_approx(), "and start and end at rest")
	var cat_leg: Dictionary = {}
	for part in GameData.get_entry("mechs", "lion")["parts"]:
		if part["id"] == "leg_fr":
			cat_leg = part["anim"]
	cat.animator.start_strike("claw")
	cat.animator.update(0.3)
	_check(cat.animator._strike_lift("leg_fr") > 0.9 and bool(cat_leg["strike"]["lift_leg"]), "the striking leg lets go of the ground")
	for k in 60:
		cat.animator.update(1.0 / 60.0)
	_check(cat.animator._strike_lift("leg_fr") == 0.0, "and plants again after")
	cat.queue_free()


func _pterodactyl() -> void:
	var bird := Mech.create_remote("pterodactyl", Ruleset.load_id("standard"))
	_world.add_child(bird)
	bird.set_physics_process(false)
	bird.remote_grounded = true
	bird.landed = true
	var lo := INF
	var hi := -INF
	var walk_speed := float(bird.def["landing"]["walk_speed"])
	for k in 240:
		bird.velocity = Vector3(0, 0, -walk_speed)
		bird.position.z -= walk_speed / 60.0
		bird.animator.update(1.0 / 60.0)
		if k > 120:
			lo = minf(lo, bird.pivots["talon_l"].rotation.x)
			hi = maxf(hi, bird.pivots["talon_l"].rotation.x)
	_check(hi - lo > deg_to_rad(30.0) and hi > 0.0 and lo < 0.0, "landed, the pterodactyl's legs step forward and back (%.0f to %.0f deg)" % [rad_to_deg(lo), rad_to_deg(hi)])
	bird.queue_free()
