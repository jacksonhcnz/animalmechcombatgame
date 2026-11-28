extends SceneTree
## HOTAS, with simulated devices (a flight stick, a separate throttle and an Xbox pad): telling
## HOTAS from gamepads, keeping the gamepad bindings off the HOTAS, the buttons, the throttle as a
## lever in both modes, the dead zone, driving and aiming a mech, flying, saved settings and binding
## by moving an axis or pressing a button in Options. Run with:
##   godot --headless --path . --script tests/hotas_test.gd

const STICK := 0
const THROTTLE := 1
const PAD := 2

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: HOTAS test timed out")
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


func _axis(device: int, axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = axis as JoyAxis
	event.axis_value = value
	Input.parse_input_event(event)


func _button(device: int, button: int, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button as JoyButton
	event.pressed = down
	Input.parse_input_event(event)


func _centre_all() -> void:
	for device in [STICK, THROTTLE, PAD]:
		for axis in 6:
			_axis(device, axis, 0.0)


func _run() -> void:
	Settings.path = "user://settings_hotas_test.json"
	if FileAccess.file_exists(Settings.path):
		DirAccess.remove_absolute(Settings.path)
	Settings.values = Settings.DEFAULTS.duplicate(true)
	Hotas.sim_devices = [
		{"id": STICK, "name": "T.16000M", "guid": "stick-guid", "known": false},
		{"id": THROTTLE, "name": "TWCS Throttle", "guid": "throttle-guid", "known": false},
		{"id": PAD, "name": "Xbox Series Controller", "guid": "pad-guid", "known": true},
	]
	_devices()
	InputSetup.ensure_actions()
	# The throttle is its own device: bind its lever (axis 2, forward reads -1).
	Settings.values["hotas_axes"] = {"throttle": {"axis": 2, "invert": true, "device": "throttle-guid", "name": "TWCS Throttle"}}
	Settings.values["ground_handling"] = "tank"
	Settings.apply_bindings()
	await _bindings()
	await _lever()
	await _driving()
	_flying()
	_saved()
	await _options()
	DirAccess.remove_absolute(Settings.path)
	print("hotas_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _devices() -> void:
	_check(Hotas.is_hotas(Hotas.sim_devices[STICK]) and Hotas.is_hotas(Hotas.sim_devices[THROTTLE]), "a flight stick and a throttle are HOTAS devices")
	_check(not Hotas.is_hotas(Hotas.sim_devices[PAD]), "an Xbox pad is a gamepad")
	_check(Hotas.guess_hotas({"name": "Generic USB Joystick", "known": true}), "a name like a joystick counts")
	_check(Hotas.guess_hotas({"name": "Some Device", "known": false}), "so does anything SDL doesn't know as a gamepad")
	Settings.values["hotas_devices"] = {"pad-guid": "hotas", "stick-guid": "gamepad"}
	_check(Hotas.is_hotas(Hotas.sim_devices[PAD]) and not Hotas.is_hotas(Hotas.sim_devices[STICK]), "the player can say otherwise in Options")
	Settings.values["hotas_devices"] = {}
	_check(Hotas.devices().size() == 2 and Hotas.gamepads().size() == 1 and Hotas.enabled(), "two HOTAS devices and one gamepad")


func _bindings() -> void:
	_centre_all()
	await _frames(1)
	# Stick pulled back: a gamepad's left stick down would walk backwards; a HOTAS's must not.
	_axis(STICK, JOY_AXIS_LEFT_Y, 1.0)
	await _frames(1)
	_check(not Input.is_action_pressed("move_back"), "the stick's axes don't drive as a gamepad's would")
	_axis(STICK, JOY_AXIS_LEFT_Y, 0.0)
	_axis(PAD, JOY_AXIS_LEFT_Y, -1.0)
	await _frames(1)
	_check(Input.is_action_pressed("move_forward"), "the gamepad still drives with its left stick")
	_axis(PAD, JOY_AXIS_LEFT_Y, 0.0)
	_button(STICK, 0, true)
	await _frames(1)
	_check(Input.is_action_pressed("fire_primary") and not Input.is_action_pressed("jump"), "the stick's trigger fires the primary (and isn't the gamepad's A)")
	_button(STICK, 0, false)
	_button(PAD, JOY_BUTTON_A, true)
	await _frames(1)
	_check(Input.is_action_pressed("jump") and not Input.is_action_pressed("fire_primary"), "the gamepad's A still jumps")
	_button(PAD, JOY_BUTTON_A, false)
	_button(STICK, 4, true)
	await _frames(1)
	_check(Input.is_action_pressed("jump") and Input.is_action_pressed("ascend"), "button 5 jumps and climbs")
	_button(STICK, 4, false)
	# A button bound on the throttle works only on the throttle.
	Settings.values["hotas_buttons"] = {"fire_bomb": {"button": 2, "device": "throttle-guid", "name": "TWCS Throttle"}}
	Settings.apply_bindings()
	_button(THROTTLE, 2, true)
	await _frames(1)
	_check(Input.is_action_pressed("fire_bomb") and not Input.is_action_pressed("fire_melee"), "a button bound on the throttle drops the bomb")
	_button(THROTTLE, 2, false)
	_button(STICK, 2, true)
	await _frames(1)
	_check(Input.is_action_pressed("fire_melee") and not Input.is_action_pressed("fire_bomb"), "the same button on the stick keeps its own job")
	_button(STICK, 2, false)
	Settings.values["hotas_enabled"] = false
	Settings.apply_bindings()
	_button(STICK, 0, true)
	await _frames(1)
	_check(not Input.is_action_pressed("fire_primary") and Hotas.read().is_empty(), "with HOTAS switched off, nothing on it does anything")
	_button(STICK, 0, false)
	Settings.values["hotas_enabled"] = true
	Settings.values["hotas_buttons"] = {}
	Settings.apply_bindings()
	await _frames(1)


func _lever() -> void:
	_axis(THROTTLE, 2, 1.0)
	await _frames(1)
	_check(Hotas.drive() == 0.0, "forward only: lever fully back is a stop (%.2f)" % Hotas.drive())
	_axis(THROTTLE, 2, -1.0)
	await _frames(1)
	_check(Hotas.drive() == 1.0, "fully forward is full speed")
	_axis(THROTTLE, 2, 0.0)
	await _frames(1)
	_check(absf(Hotas.drive() - 0.5) < 0.01, "halfway is half speed (%.2f)" % Hotas.drive())
	Settings.values["hotas_throttle"] = "centre"
	_check(Hotas.drive() == 0.0, "centre stop: the middle stops")
	_axis(THROTTLE, 2, 0.8)
	await _frames(1)
	_check(Hotas.drive() < -0.7, "and pulled back it reverses (%.2f)" % Hotas.drive())
	Settings.values["hotas_throttle"] = "forward"
	_axis(THROTTLE, 2, 1.0)
	_axis(STICK, JOY_AXIS_LEFT_X, 0.03)
	await _frames(1)
	_check(Hotas.axis("stick_x") == 0.0, "a stick that barely moves is in the dead zone")
	_axis(STICK, JOY_AXIS_LEFT_X, 1.0)
	await _frames(1)
	_check(Hotas.axis("stick_x") == 1.0, "pushed all the way it reads full")
	_axis(STICK, JOY_AXIS_LEFT_X, 0.0)
	await _frames(1)


func _driving() -> void:
	var arena: Node = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(arena)
	await _frames(30)
	var mech: Mech = arena.player
	for dummy in arena.targets:
		dummy.global_position.y -= 500.0
	await _frames(60)
	var start := mech.global_position
	_axis(THROTTLE, 2, -1.0)
	await _frames(60)
	_check(mech.controls.throttle > 0.95, "throttle forward: full ahead (%.2f)" % mech.controls.throttle)
	_check((mech.global_position - start).length() > 4.0, "and the mech walks (%.1f m)" % (mech.global_position - start).length())
	_check(not Input.is_action_pressed("move_forward"), "with no key held down")
	_axis(THROTTLE, 2, 1.0)
	await _frames(3)
	_check(mech.controls.throttle == 0.0, "throttle back: stop")
	_axis(STICK, 3, 1.0)
	await _frames(3)
	_check(mech.controls.turn > 0.9, "twisting the stick turns the legs (%.2f)" % mech.controls.turn)
	_axis(STICK, 3, 0.0)
	var yaw := mech.aim_yaw
	_axis(STICK, JOY_AXIS_LEFT_X, 1.0)
	await _frames(20)
	_check(mech.aim_yaw < yaw - 0.2, "the stick pushed right aims right (%.2f to %.2f)" % [yaw, mech.aim_yaw])
	_axis(STICK, JOY_AXIS_LEFT_X, 0.0)
	var pitch := mech.aim_pitch
	_axis(STICK, JOY_AXIS_LEFT_Y, 1.0)
	await _frames(10)
	_check(mech.aim_pitch > pitch + 0.1, "pulled back it aims up (%.2f to %.2f)" % [pitch, mech.aim_pitch])
	_axis(STICK, JOY_AXIS_LEFT_Y, 0.0)
	await _frames(2)
	# The throttle can be bound on the stick's own device too, with no device named.
	Settings.values["hotas_axes"] = {}
	_check(Hotas.axis_binding("throttle")["axis"] == 2 and Hotas.device_for(Hotas.axis_binding("throttle")) == STICK, "by default the throttle is axis 3 of the first HOTAS device")
	Settings.values["hotas_axes"] = {"throttle": {"axis": 2, "invert": true, "device": "throttle-guid", "name": "TWCS Throttle"}}
	arena.queue_free()
	await _frames(3)


func _flying() -> void:
	var controller := PlayerController.new()
	var c := MechControls.new()
	_axis(THROTTLE, 2, 1.0)
	_axis(STICK, JOY_AXIS_LEFT_Y, 1.0)
	_axis(STICK, JOY_AXIS_LEFT_X, -1.0)
	_axis(STICK, 3, 0.0)
	Input.flush_buffered_events()
	var aim := controller._apply_hotas(c, "jet", false)
	_check(c.throttle < -0.95, "flying as a jet, the lever fully back is idle (%.2f)" % c.throttle)
	_check(c.vertical > 0.95 and c.turn < -0.95, "and the stick pitches and banks (%.2f, %.2f)" % [c.vertical, c.turn])
	_check(aim == Vector2.ZERO, "and does not aim")
	c = MechControls.new()
	_axis(STICK, 3, 1.0)
	Input.flush_buffered_events()
	controller._apply_hotas(c, "banshee", false)
	_check(c.strafe > 0.95 and c.turn == 0.0, "flying the Banshee, the twist strafes")
	c = MechControls.new()
	_axis(STICK, 3, 0.0)
	_axis(STICK, JOY_AXIS_LEFT_X, 1.0)
	Input.flush_buffered_events()
	aim = controller._apply_hotas(c, "walk", true)
	_check(aim == Vector2.ZERO and c.turn > 0.9, "in VR the headset aims, so the stick turns")
	_centre_all()
	Input.flush_buffered_events()
	controller.free()


func _saved() -> void:
	var file := FileAccess.open(Settings.path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"hotas_throttle": "sideways", "hotas_deadzone": 2.0, "hotas_aim_speed": 0.0,
		"hotas_axes": {"throttle": {"axis": 4, "invert": true, "device": "throttle-guid"}, "warp": {"axis": 1}, "twist": "x"},
		"hotas_buttons": {"fire_primary": {"button": 3}, "self_destruct": {"button": 1}},
		"hotas_devices": {"pad-guid": "hotas", "stick-guid": "toaster"},
	}))
	file.close()
	# (Settings.reload() from here would reach the script's own reload(); emptying the values
	# makes the next read load the file.)
	Settings.values = {}
	_check(Settings.get_value("hotas_throttle") == "forward" and Settings.get_value("hotas_deadzone") == 0.3 and Settings.get_value("hotas_aim_speed") == 0.2, "bad HOTAS settings fall back or are clamped")
	var axes: Dictionary = Settings.get_value("hotas_axes")
	_check(axes.keys() == ["throttle"] and axes["throttle"]["axis"] == 4, "only real axis bindings are kept")
	var buttons: Dictionary = Settings.get_value("hotas_buttons")
	_check(buttons.keys() == ["fire_primary"], "only real button bindings are kept")
	_check(Settings.get_value("hotas_devices") == {"pad-guid": "hotas"}, "and only real device choices")
	Settings.values = Settings.DEFAULTS.duplicate(true)
	Settings.values["hotas_axes"] = {"throttle": {"axis": 2, "invert": true, "device": "throttle-guid", "name": "TWCS Throttle"}}
	Settings.apply_bindings()


func _options() -> void:
	_centre_all()
	_axis(THROTTLE, 4, 0.0)
	await _frames(1)
	var menu: Node = load("res://scenes/options_menu.tscn").instantiate()
	root.add_child(menu)
	await _frames(2)
	menu._show_tab("HOTAS")
	await _frames(2)
	_check(menu._hotas_meters.size() == Hotas.AXES.size(), "the HOTAS tab shows every axis with a live bar")
	# Bind the throttle by pushing a lever on the throttle forward (axis 5 reads -1 forward).
	menu._hotas_wait("axis", "throttle")
	await _frames(2)
	_axis(THROTTLE, 4, -0.9)
	await _frames(3)
	var bound: Dictionary = menu._draft["hotas_axes"].get("throttle", {})
	_check(bound.get("axis", -1) == 4 and bound.get("invert", false) and bound.get("device", "") == "throttle-guid", "pushing the throttle forward binds it, inverted, on the throttle (%s)" % bound)
	_check(menu._hotas_listen.is_empty(), "and stops waiting")
	var meter: ProgressBar = menu._hotas_meters[0][0]
	await _frames(2)
	_check(meter.value > 0.8, "its bar shows the lever forward (%.2f)" % meter.value)
	# Bind a button by pressing it.
	menu._hotas_wait("button", "fire_bomb")
	_button(STICK, 6, true)
	await _frames(2)
	_button(STICK, 6, false)
	var button: Dictionary = menu._draft["hotas_buttons"].get("fire_bomb", {})
	_check(button.get("button", -1) == 6 and button.get("device", "") == "stick-guid", "pressing a button binds it (%s)" % button)
	_check(menu._hotas_note.contains("Warning") and menu._hotas_note.contains("Sprint"), "and warns it also sprints (%s)" % menu._hotas_note)
	menu._hotas_wait("button", "sprint")
	_button(PAD, JOY_BUTTON_X, true)
	await _frames(2)
	_button(PAD, JOY_BUTTON_X, false)
	_check(not menu._draft["hotas_buttons"].has("sprint") and menu._hotas_note.contains("gamepad"), "a gamepad button isn't taken")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	await _frames(2)
	_check(menu._hotas_listen.is_empty(), "Esc stops waiting")
	menu._apply()
	await _frames(1)
	_check(Hotas.axis_binding("throttle")["axis"] == 4 and Hotas.button_binding("fire_bomb")["button"] == 6, "applying saves the new bindings")
	menu.queue_free()
	await _frames(2)
