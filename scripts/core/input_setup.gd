class_name InputSetup
extends RefCounted
## Registers the game's input actions with default bindings for keyboard and mouse
## and for a gamepad. Gameplay code only ever asks about actions, never about keys,
## so bindings can be remapped later (and other devices added) without touching it.
##
## Mouse movement is handled by PlayerController (it is not an action).
##
## Joypad bindings: gamepads get the default gamepad bindings and HOTAS devices get their own button
## bindings (see Hotas). While a HOTAS is plugged in, the gamepad bindings are made for each gamepad
## by its device number, so the stick's axes and buttons don't also drive as a gamepad's would.
## They are rebuilt whenever a joypad is plugged in or out, and when settings are applied.

const DEADZONE := 0.2

static var _watching: bool = false


static func ensure_actions() -> void:
	for action in _defaults():
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, DEADZONE)
		for event in _defaults()[action]:
			if not _is_joypad(event):
				InputMap.action_add_event(action, event)
	if not _watching:
		_watching = true
		Input.joy_connection_changed.connect(_joy_changed)
	Settings.apply_bindings()


static func _joy_changed(_device: int, _connected: bool) -> void:
	refresh_joypads()


static func _is_joypad(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


## Rebuilds every joypad binding for the joypads plugged in now (see the class notes).
static func refresh_joypads() -> void:
	var gamepads := Hotas.gamepads()
	var any_hotas := not Hotas.devices().is_empty()
	var hotas_events := Hotas.button_events()
	for action in _defaults():
		if not InputMap.has_action(action):
			continue
		for event in InputMap.action_get_events(action):
			if _is_joypad(event):
				InputMap.action_erase_event(action, event)
		for event in _defaults()[action]:
			if not _is_joypad(event):
				continue
			if not any_hotas:
				InputMap.action_add_event(action, event)  # every device, as before
				continue
			for pad in gamepads:
				var copy: InputEvent = event.duplicate()
				copy.device = int(pad["id"])
				InputMap.action_add_event(action, copy)
		for event in hotas_events.get(action, []):
			InputMap.action_add_event(action, event)


static func action_names() -> Array:
	return _defaults().keys()


static func has_default(action: String) -> bool:
	return _defaults().has(action)


## The default keyboard or mouse binding of an action as {kind, code}, or {} (stick-only actions).
static func default_binding(action: String) -> Dictionary:
	for event in _defaults().get(action, []):
		if event is InputEventKey:
			return {"kind": "key", "code": int(event.physical_keycode)}
		if event is InputEventMouseButton:
			return {"kind": "mouse", "code": int(event.button_index)}
	return {}


static func event_for(binding: Dictionary) -> InputEvent:
	if binding["kind"] == "key":
		return _key(int(binding["code"]) as Key)
	return _mouse(int(binding["code"]) as MouseButton)


static func _defaults() -> Dictionary:
	return {
		"move_forward": [_key(KEY_W), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"move_back": [_key(KEY_S), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"turn_left": [_key(KEY_A), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"turn_right": [_key(KEY_D), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"strafe_left": [_key(KEY_Q), _button(JOY_BUTTON_LEFT_SHOULDER)],
		"strafe_right": [_key(KEY_E), _button(JOY_BUTTON_RIGHT_SHOULDER)],
		"ascend": [_key(KEY_SPACE), _button(JOY_BUTTON_A)],
		"sprint": [_key(KEY_SHIFT), _button(JOY_BUTTON_LEFT_STICK)],
		"jump": [_key(KEY_SPACE), _button(JOY_BUTTON_A)],
		"descend": [_key(KEY_CTRL), _button(JOY_BUTTON_B)],
		"aim_left": [_axis(JOY_AXIS_RIGHT_X, -1.0)],
		"aim_right": [_axis(JOY_AXIS_RIGHT_X, 1.0)],
		"aim_up": [_axis(JOY_AXIS_RIGHT_Y, -1.0)],
		"aim_down": [_axis(JOY_AXIS_RIGHT_Y, 1.0)],
		"center_aim": [_key(KEY_Z), _button(JOY_BUTTON_RIGHT_STICK)],
		# The primary is drawn on the left of the HUD, so the left trigger (and mouse button) fires it.
		"fire_primary": [_mouse(MOUSE_BUTTON_LEFT), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)],
		"fire_secondary": [_mouse(MOUSE_BUTTON_RIGHT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
		"fire_bomb": [_key(KEY_B), _button(JOY_BUTTON_DPAD_DOWN)],
		"fire_melee": [_key(KEY_G), _button(JOY_BUTTON_DPAD_LEFT)],
		"use_equipment": [_key(KEY_F), _button(JOY_BUTTON_X)],
		"toggle_view": [_key(KEY_C), _button(JOY_BUTTON_Y)],
		"free_look": [_key(KEY_ALT), _button(JOY_BUTTON_DPAD_UP)],
		"voice_menu": [_mouse(MOUSE_BUTTON_MIDDLE), _button(JOY_BUTTON_BACK)],
		"order_follow": [_key(KEY_1)],
		"order_flank": [_key(KEY_2)],
		"order_focus": [_key(KEY_3), _button(JOY_BUTTON_DPAD_RIGHT)],
		"order_hold": [_key(KEY_4)],
	}


static func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	return event


static func _mouse(button: MouseButton) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	return event


static func _button(button: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	return event


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	return event
