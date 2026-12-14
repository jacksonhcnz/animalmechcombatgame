extends SceneTree
## Checks two aiming details: the third-person crosshair sits where shots will land (the camera sits
## above and behind the cockpit), and a scoped sniper settles and then holds perfectly still until
## the pilot moves. Run with:
##   godot --headless --path . --script tests/aim_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	OldWeapons.use()
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: aim test timed out")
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
	LoadoutStore.path = "user://aim_test_loadouts.json"
	DirAccess.remove_absolute(LoadoutStore.path)
	LoadoutStore.reset()
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(30)

	# Third person: the crosshair is on the spot the shots will hit, below the middle of the screen.
	range_scene.start("lion", "practice")
	await _frames(30)
	range_scene.controller.set_physics_process(false)
	var lion: Mech = range_scene.player
	lion.toggle_view()
	lion.controls.aim_pitch_delta = -0.12
	await _frames(10)
	await process_frame
	var camera := root.get_camera_3d()
	var hud: Node = range_scene.hud
	var cross: Control = hud._crosshair
	var on_screen: Vector2 = hud.transform * cross.position
	var target := camera.unproject_position(lion.aim_point())
	_check(on_screen.distance_to(target) < 1.5, "the third-person crosshair is on the aim point (%s vs %s)" % [on_screen, target])
	_check(on_screen.y > Vector2(root.get_visible_rect().size).y * 0.5, "it sits below the middle, where the shots land")
	lion.toggle_view()
	await _frames(2)
	await process_frame
	on_screen = hud.transform * cross.position
	_check(on_screen.distance_to(Vector2(root.get_visible_rect().size) * 0.5) < 1.0, "in the cockpit it is back in the middle")

	# Scoped and standing still, the sniper settles and then holds still.
	LoadoutStore.save_slot("velociraptor", 0, "Sniper", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "sniper_rifle", "perk": "none"})
	LoadoutStore.set_active("velociraptor", 0)
	range_scene.start("velociraptor", "practice")
	await _frames(30)
	range_scene.controller.set_physics_process(false)
	var raptor: Mech = range_scene.player
	raptor.controls.steer_to_aim = true
	raptor.controls.use_equipment = true
	await _frames(2)
	raptor.controls.use_equipment = false
	await _frames(120)
	_check(raptor.sniping and raptor.sniper_aligned(), "the raptor scopes in and turns tail first")
	var heading := raptor.rotation.y
	var eye := raptor.scope_eye()
	await _frames(120)
	_check(raptor.rotation.y == heading, "once lined up the body stops turning")
	_check(raptor.scope_eye().distance_to(eye) < 0.001, "and the scope holds still (moved %.4f m)" % raptor.scope_eye().distance_to(eye))

	# Ground mechs can aim and shoot straight up (at a flyer overhead), with either handling.
	for mech_id in ["lion", "velociraptor"]:
		for halo in [true, false]:
			range_scene.start(mech_id, "practice")
			await _frames(30)
			range_scene.controller.set_physics_process(false)
			var mech: Mech = range_scene.player
			mech.controls.clear()
			mech.controls.steer_to_aim = halo
			var how := "%s (%s)" % [mech_id, "Halo" if halo else "tank"]
			for i in 10:
				mech.controls.aim_pitch_delta = 0.4
				await _frames(1)
			await _frames(40)
			_check(mech.aim_world_dir().y > 0.995, "%s aims straight up (%.1f°)" % [how, rad_to_deg(asin(mech.aim_world_dir().y))])
			var shots: Array[Vector3] = []
			mech.projectile_launched.connect(func(info: Dictionary) -> void: shots.append(info["vel"]))
			mech.controls.fire_primary = true
			await _frames(6)
			mech.controls.fire_primary = false
			_check(not shots.is_empty() and shots[0].normalized().y > 0.97, "%s fires straight up (%s)" % [how, shots[0].normalized() if not shots.is_empty() else "no shot"])
			var head_tilt := 0.0
			for id: Variant in mech.animator._look_pitch:
				head_tilt = maxf(head_tilt, absf(float(mech.animator._look_pitch[id])))
			_check(head_tilt <= deg_to_rad(40.5), "%s's head tips up only so far (%.0f°)" % [how, rad_to_deg(head_tilt)])
			if mech_id == "lion" and halo:
				mech.toggle_view()
				await _frames(3)
				await process_frame
				var cam := mech.third_person_camera
				_check(cam.global_position.y > mech.global_position.y + 2.0, "looking up, the third-person camera stays above the ground (%.1f m up)" % (cam.global_position.y - mech.global_position.y))
				_check(-cam.global_basis.z.y > 0.95, "and looks up too")
				var mark: Vector2 = range_scene.hud.transform * range_scene.hud._crosshair.position
				_check(mark.distance_to(cam.unproject_position(mech.aim_point())) < 2.0, "the crosshair stays on the aim point")
				mech.toggle_view()

	DirAccess.remove_absolute(LoadoutStore.path)
	print("aim_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
