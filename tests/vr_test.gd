extends SceneTree
## VR, with a simulated headset (everything but the headset itself; the test plays the controllers):
## the screen and laser pointer in the menus, sitting in the cockpit, aiming by head and by hand,
## the three control styles (motion controllers, usual controls, cockpit levers), the pause and
## re-centre buttons and the comfort vignette. Run with:
##   godot --headless --path . --script tests/vr_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: VR test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _frames(count: int) -> void:
	for i in count:
		await process_frame
		await physics_frame


## A hand pose in the rig's origin space, at `at`, pointing at `target`.
static func _pose(at: Vector3, target: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at((target - at).normalized(), Vector3.UP), at)


func _run() -> void:
	InputSetup.ensure_actions()
	Settings.values = Settings.DEFAULTS.duplicate(true)
	_check(Settings.get_value("vr_controls") == "motion" and Settings.get_value("vr_aim") == "head" and Settings.get_value("vr_vignette") == true, "VR defaults: motion controllers, aim where you look, vignette on")
	_check(not Vr.active(), "no headset: VR is off")
	_check(Vr.VR_ARGS.has("--xr-mode") and Vr.VR_ARGS.has("vulkan"), "VR starts with the OpenXR flag and the Vulkan renderer")
	await _menus()
	await _cockpit()
	Vr.stop()
	await _frames(2)
	_check(not Vr.active(), "VR stops")
	print("vr_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


## In the menus: a big screen in a room, worked with the laser pointer.
func _menus() -> void:
	var page := Control.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(page)
	var button := Button.new()
	button.text = "Press me"
	button.position = Vector2(300, 200)
	button.size = Vector2(240, 80)
	page.add_child(button)
	var clicks := [0]
	button.pressed.connect(func() -> void: clicks[0] += 1)
	var rig := Vr.start_simulated(self)
	await _frames(3)
	_check(Vr.active() and rig.is_inside_tree(), "a simulated headset starts")
	_check(rig.panel_mode() == "room" and rig.view.world_3d != root.find_world_3d(), "in the menus you stand in a room of your own, facing the screen")
	_check(rig.panel.material_override.albedo_texture == root.get_texture(), "the screen shows the game's window")
	# Point the right hand at the middle of the button.
	var size := Vector2(root.get_visible_rect().size)
	var target_px := button.get_global_rect().get_center()
	var quad := (rig.panel.mesh as QuadMesh).size
	var on_panel := rig.panel.transform * Vector3((target_px.x / size.x - 0.5) * quad.x, (0.5 - target_px.y / size.y) * quad.y, 0.0)
	var hand_at := Vector3(0.2, -0.3, -0.3)
	rig.sim_hands = {"right": {"pose": _pose(hand_at, on_panel), "trigger": 0.0}}
	await _frames(3)
	_check(rig.pointer_at.distance_to(target_px) < 3.0, "the pointer lands where the hand points (%s, wanted %s)" % [rig.pointer_at, target_px])
	_check(rig.beam.visible and rig.dot.visible, "a laser and a dot show where it points")
	rig.sim_hands["right"]["trigger"] = 1.0
	await _frames(3)
	rig.sim_hands["right"]["trigger"] = 0.0
	await _frames(3)
	_check(clicks[0] == 1, "pulling the trigger clicks the button (%d clicks)" % clicks[0])
	rig.sim_hands["right"]["pose"] = _pose(hand_at, hand_at + Vector3(0.0, 0.0, 1.0))
	await _frames(2)
	_check(rig.pointer_at.x < 0.0 and not rig.dot.visible, "pointing away from the screen points at nothing")
	page.queue_free()
	rig.sim_hands = {}


## In a match: the cockpit, aiming, the three control styles and the buttons.
func _cockpit() -> void:
	var rig := Vr.rig
	var arena: Node = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(arena)
	await _frames(30)
	var mech: Mech = arena.player
	for dummy in arena.targets:
		dummy.global_position.y -= 500.0
	rig.force_pointing = 0
	await _frames(5)
	_check(rig.mech == mech and rig.piloting(), "piloting, the headset sits in the cockpit")
	_check(rig.view.world_3d == root.find_world_3d(), "and sees the match's world")
	_check(rig.origin.global_position.distance_to(mech.aim_origin()) < 0.01, "at the pilot's eyes")
	_check(absf(wrapf(rig.origin.global_rotation.y - mech.global_rotation.y, -PI, PI)) < 0.01, "turning with the mech")
	var pod := rig.origin.get_node_or_null("Cockpit") as Node3D
	_check(pod != null and pod.visible, "the cockpit is built round you, life size")
	_check(mech.cockpit_interior == null or not mech.cockpit_interior.visible, "the flat cockpit picture is hidden")
	_check(rig.panel_mode() == "hud", "the HUD floats in front, below eye level")
	_check(not arena.hud.crosshair_visible(), "the flat crosshair is hidden; the headset has its own ring")
	_check(rig.reticle.visible, "a ring marks where the shots land")

	# Aiming where you look.
	rig.camera.transform = Transform3D(Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, 0.15), Vector3.ZERO)
	await _frames(90)
	_check(absf(mech.aim_yaw - 0.5) < 0.06 and absf(mech.aim_pitch - 0.15) < 0.06, "the guns follow your gaze (yaw %.2f, pitch %.2f)" % [mech.aim_yaw, mech.aim_pitch])
	# Aiming where your hand points.
	Settings.values["vr_aim"] = "hand"
	rig.sim_hands = {"right": {"pose": Transform3D(Basis(Vector3.UP, -0.4) * Basis(Vector3.RIGHT, -0.2), Vector3(0.2, -0.3, -0.3))}}
	await _frames(90)
	_check(absf(mech.aim_yaw + 0.4) < 0.06 and absf(mech.aim_pitch + 0.2) < 0.06, "with hand aiming they follow the right hand (yaw %.2f, pitch %.2f)" % [mech.aim_yaw, mech.aim_pitch])
	Settings.values["vr_aim"] = "head"
	rig.camera.transform = Transform3D.IDENTITY

	# Motion controllers: the left stick drives, the right trigger fires.
	var start := mech.global_position
	rig.sim_hands = {"left": {"pose": Transform3D.IDENTITY, "stick": Vector2(0.0, 1.0)}, "right": {"pose": Transform3D.IDENTITY}}
	await _frames(60)
	_check(Input.get_action_strength("move_forward") > 0.9, "the left stick pushes forward")
	_check((mech.global_position - start).length() > 3.0, "and the mech walks (%.1f m)" % (mech.global_position - start).length())
	rig.sim_hands["left"]["stick"] = Vector2.ZERO
	await _frames(2)
	_check(not Input.is_action_pressed("move_forward"), "letting go of the stick lets go of the action")
	rig.sim_hands["right"]["trigger"] = 1.0
	await _frames(3)
	_check(Input.is_action_pressed("fire_primary") and mech.controls.fire_primary, "the right trigger fires the primary weapon")
	rig.sim_hands["right"]["trigger"] = 0.0
	rig.sim_hands["left"]["trigger"] = 1.0
	await _frames(3)
	_check(mech.controls.fire_secondary and not mech.controls.fire_primary, "the left trigger fires the secondary")
	rig.sim_hands["left"]["trigger"] = 0.0
	await _frames(2)
	rig.sim_hands["right"]["ax"] = true
	await _frames(2)
	_check(Input.is_action_pressed("jump"), "A jumps")
	rig.sim_hands["right"]["ax"] = false
	rig.sim_hands["left"]["stick"] = Vector2(0.0, 0.0)
	rig.sim_hands["right"]["stick"] = Vector2(1.0, 0.0)
	await _frames(3)
	_check(Input.is_action_pressed("turn_right"), "the right stick turns")
	rig.sim_hands["right"]["stick"] = Vector2.ZERO
	await _frames(3)

	# Usual controls: the controllers drive nothing.
	Settings.values["vr_controls"] = "usual"
	rig.sim_hands["left"]["stick"] = Vector2(0.0, 1.0)
	await _frames(3)
	_check(not Input.is_action_pressed("move_forward"), "with usual controls the sticks do not drive")
	rig.sim_hands["left"]["stick"] = Vector2.ZERO

	# Cockpit levers: grab the throttle and push it forward; grab the joystick and push it right.
	Settings.values["vr_controls"] = "levers"
	await _frames(2)
	_check(rig.levers.visible, "the levers appear in the cockpit")
	var throttle_at := rig.levers.throttle_handle()
	rig.sim_hands = {"left": {"pose": Transform3D(Basis.IDENTITY, throttle_at), "grip": 1.0}, "right": {"pose": Transform3D(Basis.IDENTITY, Vector3(0.6, 0.0, 0.0))}}
	await _frames(2)
	_check(rig.levers.holding("left"), "squeezing the grip on the throttle takes hold of it")
	_check(not Input.is_action_pressed("sprint"), "and the grip holding a lever is not the sprint button")
	rig.sim_hands["left"]["pose"] = Transform3D(Basis.IDENTITY, throttle_at + Vector3(0.0, 0.0, -VrLevers.THROTTLE_TRAVEL))
	await _frames(3)
	_check(rig.levers.throttle > 0.95 and Input.get_action_strength("move_forward") > 0.9, "pushing it forward drives ahead (%.2f)" % rig.levers.throttle)
	rig.sim_hands["left"]["grip"] = 0.0
	await _frames(3)
	_check(not rig.levers.holding("left") and rig.levers.throttle > 0.95, "let go, the throttle stays where it is")
	var stick_at := rig.levers.stick_handle()
	rig.sim_hands["right"] = {"pose": Transform3D(Basis.IDENTITY, stick_at), "grip": 1.0}
	await _frames(2)
	rig.sim_hands["right"]["pose"] = Transform3D(Basis.IDENTITY, stick_at + Vector3(0.1, 0.0, 0.0))
	await _frames(3)
	_check(rig.levers.stick.x > 0.7 and Input.is_action_pressed("turn_right"), "pushing the joystick right turns right (%.2f)" % rig.levers.stick.x)
	rig.sim_hands["right"]["grip"] = 0.0
	await _frames(3)
	_check(rig.levers.stick == Vector2.ZERO and not Input.is_action_pressed("turn_right"), "let go, the joystick springs back")
	# Throttle back to stop.
	rig.sim_hands["left"] = {"pose": Transform3D(Basis.IDENTITY, rig.levers.throttle_handle()), "grip": 1.0}
	await _frames(2)
	rig.sim_hands["left"]["pose"] = Transform3D(Basis.IDENTITY, VrLevers.THROTTLE_REST)
	await _frames(2)
	_check(rig.levers.throttle == 0.0, "back in the middle notch, the throttle stops")
	rig.sim_hands = {}
	Settings.values["vr_controls"] = "motion"
	await _frames(2)

	# Comfort: the edges darken while the mech swings round.
	for i in 30:
		mech.rotation.y += 0.06
		await process_frame
	_check(rig.vignette_strength > 0.2 and rig.vignette.visible, "the vignette darkens the edges while turning fast (%.2f)" % rig.vignette_strength)
	Settings.values["vr_vignette"] = false
	for i in 60:
		mech.rotation.y += 0.06
		await process_frame
	_check(rig.vignette_strength < 0.05, "and it can be switched off")
	Settings.values["vr_vignette"] = true

	# The left controller's buttons: Y re-centres the view, the menu button pauses.
	var before := rig.recentres
	rig.sim_hands = {"left": {"pose": Transform3D.IDENTITY, "by": true}}
	await process_frame
	await process_frame
	_check(rig.recentres == before + 1, "Y re-centres the view")
	rig.sim_hands = {"left": {"pose": Transform3D.IDENTITY, "menu": true}}
	await process_frame
	await process_frame
	_check(arena._pause.is_open(), "the menu button brings up the pause menu")
	rig.force_pointing = 1
	await _frames(2)
	_check(rig.panel_mode() == "pause", "and the screen comes up close in front, to point at")
	rig.sim_hands = {}
	arena.queue_free()
	await _frames(3)
	_check(not rig.piloting() and rig.view.world_3d != root.find_world_3d(), "leaving the match, you are back in the room")
