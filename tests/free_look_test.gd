extends SceneTree
## Free look: holding the free look button lets the mouse turn the view, in the cockpit and in
## third person, without moving the aim. Letting go swings the view back. Run with:
##   godot --headless --path . --script tests/free_look_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: free look test timed out")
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


func _mouse(controller: Node, dx: float, dy: float) -> void:
	controller.mouse_moved(Vector2(dx, dy))


func _run() -> void:
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(30)
	range_scene.start("lion", "practice")
	await _frames(30)
	var lion: Mech = range_scene.player
	var controller: Node = range_scene.controller
	_check(InputMap.has_action("free_look"), "there is a free look button")
	_check(InputSetup.default_binding("free_look") == {"kind": "key", "code": KEY_ALT}, "it is Alt unless rebound")

	for third in [false, true]:
		var view := "third person" if third else "the cockpit"
		if lion.view_third_person != third:
			lion.toggle_view()
		await _frames(5)
		var aim := lion.aim_world_dir()
		var camera := lion.third_person_camera if third else lion.cockpit_camera
		var looking_before := -camera.global_basis.z

		# Holding free look, the mouse turns the view and not the aim.
		Input.action_press("free_look")
		await _frames(2)
		_check(lion.free_look, "holding the button frees the view in %s" % view)
		for i in 10:
			_mouse(controller, -40.0, -12.0)
			await _frames(1)
		await _frames(3)
		_check(lion.aim_world_dir().angle_to(aim) < 0.01, "the aim stays put in %s (moved %.1f°)" % [view, rad_to_deg(lion.aim_world_dir().angle_to(aim))])
		var looking := -camera.global_basis.z
		_check(rad_to_deg(looking.angle_to(looking_before)) > 20.0, "while the view turns (%.0f°)" % rad_to_deg(looking.angle_to(looking_before)))
		_check(lion.look_yaw > 0.3 and lion.look_pitch > 0.05, "left and up (%.2f, %.2f)" % [lion.look_yaw, lion.look_pitch])
		if not third:
			_check(lion.cockpit_interior.pilot_camera().rotation.is_equal_approx(lion.cockpit_camera.rotation), "the pilot looks round inside the cockpit too")
		await process_frame
		var hud: Node = range_scene.hud
		var mark: Vector2 = hud.transform * hud._crosshair.position
		var middle := Vector2(root.get_visible_rect().size) * 0.5
		var spot := lion.aim_point()
		if camera.is_position_behind(spot):
			_check(hud._crosshair.modulate.a == 0.0, "the crosshair hides when the aim is behind the view")
		else:
			_check(mark.distance_to(camera.unproject_position(spot)) < 2.0 and mark.distance_to(middle) > 50.0, "the crosshair stays on the aim, off the middle of the view")

		# Letting go swings the view back to the aim.
		Input.action_release("free_look")
		await _frames(60)
		_check(not lion.free_look and lion.look_yaw == 0.0 and lion.look_pitch == 0.0, "letting go swings the view back in %s" % view)
		_check((-camera.global_basis.z).angle_to(looking_before) < 0.02, "to where it was")
		_check(lion.aim_world_dir().angle_to(aim) < 0.01, "and the aim never moved")
		# Without the button the mouse aims as usual.
		_mouse(controller, -40.0, 0.0)
		await _frames(3)
		_check(lion.aim_world_dir().angle_to(aim) > 0.02 and lion.look_yaw == 0.0, "without it the mouse aims as usual in %s" % view)

	# Looking round has limits, and the scope ends it.
	lion.free_look = true
	lion.add_look(10.0, 10.0)
	_check(is_equal_approx(lion.look_yaw, Mech.LOOK_YAW_LIMIT) and is_equal_approx(lion.look_pitch, Mech.LOOK_PITCH_LIMIT), "the view turns only so far")
	lion.free_look = false

	print("free_look_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
