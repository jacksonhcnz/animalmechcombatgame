class_name Settings
extends RefCounted
## The player's options: display, controls, audio and gameplay comfort. Saved to user://settings.json
## and applied at start-up and whenever the Options screen applies them. Missing or invalid values
## fall back to the defaults, so an old or hand-edited file never breaks the game.

static var path: String = SaveDir.file("settings.json")

const RESOLUTIONS: Array[String] = ["1152x648", "1280x720", "1600x900", "1920x1080", "2560x1440", "3840x2160"]
const FPS_LIMITS: Array[int] = [30, 60, 120, 144, 240, 0]
const HUD_SCALES: Array[int] = [75, 100, 125, 150]
const DISPLAY_MODES: Array[String] = ["windowed", "borderless", "fullscreen"]
const QUALITIES: Array[String] = ["low", "medium", "high"]
const SHAKE_LEVELS: Array[String] = ["off", "reduced", "full"]
const COLOR_MODES: Array[String] = ["off", "protanopia", "deuteranopia", "tritanopia"]
const SPRINT_MODES: Array[String] = ["hold", "toggle"]
## Walkers. "halo": drive like the Ghost; the mech turns toward where you look and A/D strafe.
## "tank": A/D turn the legs and the mouse turns only the head.
const GROUND_HANDLINGS: Array[String] = ["halo", "tank"]
## The flyer. "halo": fly like the Banshee. "vtol": fly like a Battlefield VTOL jet.
const FLIGHT_HANDLINGS: Array[String] = ["halo", "vtol"]
## VR controls. "motion": the controllers work as a gamepad. "usual": keyboard, mouse, gamepad or
## HOTAS as on a monitor. "levers": grab a throttle and joystick in the cockpit.
const VR_CONTROLS: Array[String] = ["motion", "usual", "levers"]
## VR aiming: where the pilot looks, or where their hand points.
const VR_AIMS: Array[String] = ["head", "hand"]
const AUDIO_BUSES := {"master_volume": "Master", "music_volume": "Music", "effects_volume": "Effects", "voice_volume": "Voice"}

const DEFAULTS := {
	"display_mode": "windowed", "resolution": "1920x1080", "quality": "medium", "fps_limit": 144,
	"vsync": false, "motion_blur": false, "show_fps": false, "show_minimap": true, "hud_plain_text": false,
	"mouse_sens": 1.0, "invert_y": false, "bindings": {},
	"master_volume": 0.8, "music_volume": 0.4, "effects_volume": 0.9, "voice_volume": 0.75,
	"output_device": "Default", "mute_unfocused": true,
	"hud_scale": 100, "subtitles": true, "camera_shake": "reduced", "damage_numbers": true,
	"color_vision": "off", "sprint_mode": "hold", "ground_handling": "halo", "flight_handling": "halo",
	"vr_controls": "motion", "vr_aim": "head", "vr_vignette": true,
	"hotas_enabled": true, "hotas_throttle": "forward", "hotas_deadzone": 0.05, "hotas_aim_speed": 1.0,
	"hotas_axes": {}, "hotas_buttons": {}, "hotas_devices": {},
}

static var values: Dictionary = {}
static var _focus_node: Node


static func get_value(key: String) -> Variant:
	_ensure()
	return values.get(key, DEFAULTS[key])


static func _ensure() -> void:
	if values.is_empty():
		reload()


## Reads the file again (or the defaults when there is none).
static func reload() -> void:
	values = DEFAULTS.duplicate(true)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return
	for key in DEFAULTS:
		if not parsed.has(key):
			continue
		var wanted: Variant = parsed[key]
		var fallback: Variant = DEFAULTS[key]
		if typeof(wanted) == typeof(fallback) or (fallback is float and wanted is int) or (fallback is int and wanted is float):
			values[key] = int(wanted) if fallback is int else wanted
	values["bindings"] = _clean_bindings(values["bindings"])
	values["hotas_axes"] = Hotas.clean_axes(values["hotas_axes"])
	values["hotas_buttons"] = Hotas.clean_buttons(values["hotas_buttons"])
	values["hotas_devices"] = Hotas.clean_devices(values["hotas_devices"])
	if not Hotas.THROTTLE_MODES.has(values["hotas_throttle"]):
		values["hotas_throttle"] = DEFAULTS["hotas_throttle"]
	values["hotas_deadzone"] = clampf(float(values["hotas_deadzone"]), 0.0, 0.3)
	values["hotas_aim_speed"] = clampf(float(values["hotas_aim_speed"]), 0.2, 3.0)
	for key in ["display_mode", "quality", "camera_shake", "color_vision", "sprint_mode", "ground_handling", "flight_handling", "vr_controls", "vr_aim"]:
		var list: Array = {"display_mode": DISPLAY_MODES, "quality": QUALITIES, "camera_shake": SHAKE_LEVELS, "color_vision": COLOR_MODES, "sprint_mode": SPRINT_MODES, "ground_handling": GROUND_HANDLINGS, "flight_handling": FLIGHT_HANDLINGS, "vr_controls": VR_CONTROLS, "vr_aim": VR_AIMS}[key]
		if not list.has(values[key]):
			values[key] = DEFAULTS[key]
	if not RESOLUTIONS.has(values["resolution"]):
		values["resolution"] = DEFAULTS["resolution"]
	if not FPS_LIMITS.has(values["fps_limit"]):
		values["fps_limit"] = DEFAULTS["fps_limit"]
	if not HUD_SCALES.has(values["hud_scale"]):
		values["hud_scale"] = DEFAULTS["hud_scale"]
	values["mouse_sens"] = clampf(float(values["mouse_sens"]), 0.2, 3.0)
	for key in AUDIO_BUSES:
		values[key] = clampf(float(values[key]), 0.0, 1.0)


static func save() -> void:
	_ensure()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(values, "\t"))


## A copy of the current values to edit without changing anything yet.
static func snapshot() -> Dictionary:
	_ensure()
	return values.duplicate(true)


static func replace_all(new_values: Dictionary) -> void:
	values = new_values.duplicate(true)


static func mouse_sens() -> float:
	return float(get_value("mouse_sens"))


static func hud_scale() -> float:
	return float(int(get_value("hud_scale"))) / 100.0


# ---------------------------------------------------------------- key bindings

static func _clean_bindings(raw: Variant) -> Dictionary:
	var clean := {}
	if raw is Dictionary:
		for action in raw:
			var entry: Variant = raw[action]
			if entry is Dictionary and ["key", "mouse"].has(entry.get("kind", "")) and entry.has("code") and InputSetup.has_default(str(action)):
				clean[str(action)] = {"kind": str(entry["kind"]), "code": int(entry["code"])}
	return clean


static func binding_for(action: String, bindings: Dictionary) -> Dictionary:
	if bindings.has(action):
		return bindings[action]
	return InputSetup.default_binding(action)


static func binding_text(binding: Dictionary) -> String:
	if binding.is_empty():
		return "-"
	if binding["kind"] == "key":
		var event := InputEventKey.new()
		event.physical_keycode = binding["code"] as Key
		return event.as_text_physical_keycode().to_upper()
	match int(binding["code"]):
		MOUSE_BUTTON_LEFT:
			return "LMB"
		MOUSE_BUTTON_RIGHT:
			return "RMB"
		MOUSE_BUTTON_MIDDLE:
			return "MMB"
		MOUSE_BUTTON_WHEEL_UP:
			return "WHEEL UP"
		MOUSE_BUTTON_WHEEL_DOWN:
			return "WHEEL DOWN"
	return "MOUSE %d" % int(binding["code"])


## The binding for a key or mouse press, or an empty dictionary for any other event.
static func binding_from_event(event: InputEvent) -> Dictionary:
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		return {"kind": "key", "code": code}
	if event is InputEventMouseButton and event.pressed:
		return {"kind": "mouse", "code": int(event.button_index)}
	return {}


## Puts the saved key and mouse bindings into the input map (gamepad bindings are left alone).
static func apply_bindings(bindings: Dictionary = {}) -> void:
	_ensure()
	var source: Dictionary = bindings if not bindings.is_empty() else values["bindings"]
	for action in InputSetup.action_names():
		if not InputMap.has_action(action):
			continue
		var binding := binding_for(action, source)
		if binding.is_empty():
			continue
		for event in InputMap.action_get_events(action):
			if event is InputEventKey or event is InputEventMouseButton:
				InputMap.action_erase_event(action, event)
		InputMap.action_add_event(action, InputSetup.event_for(binding))
	InputSetup.refresh_joypads()


# ----------------------------------------------------------------- applying

static func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func apply_all() -> void:
	_ensure()
	# A headset, if the game was started in VR (every scene calls this as it starts).
	Vr.ensure(Engine.get_main_loop() as SceneTree)
	apply_display()
	apply_quality()
	apply_audio()
	apply_bindings()
	apply_fps_counter()


## Shows or hides the FPS counter (one node on the tree root, made the first time it is needed).
static func apply_fps_counter() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _headless():
		return
	var on := bool(get_value("show_fps"))
	var existing := tree.root.get_node_or_null("FpsCounter")
	if existing == null and on:
		existing = FpsCounter.new()
		existing.name = "FpsCounter"
		tree.root.add_child.call_deferred(existing)
	if existing != null:
		existing.visible = on
		existing.set_process(on)


## Shadow detail from the graphics quality: off on Low, two cascades on Medium, four on High.
static func apply_light(sun: DirectionalLight3D) -> void:
	match str(get_value("quality")):
		"low":
			sun.shadow_enabled = false
		"medium":
			sun.shadow_enabled = true
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 80.0
		_:
			sun.shadow_enabled = true
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 100.0


static func apply_display() -> void:
	if _headless():
		return
	var mode: String = get_value("display_mode")
	if OS.has_feature("web"):
		# In a browser the game always fills the page; full screen is the browser's (a browser
		# only allows it straight after a click or key press, so the menu has a button for it).
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if get_value("vsync") else DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = int(get_value("fps_limit"))
		return
	var size_parts := str(get_value("resolution")).split("x")
	var wanted := Vector2i(int(size_parts[0]), int(size_parts[1]))
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, mode == "borderless")
	match mode:
		"fullscreen":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var screen := DisplayServer.window_get_current_screen()
			DisplayServer.window_set_position(DisplayServer.screen_get_position(screen))
			DisplayServer.window_set_size(DisplayServer.screen_get_size(screen))
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(wanted)
			var screen := DisplayServer.window_get_current_screen()
			var area := DisplayServer.screen_get_usable_rect(screen)
			DisplayServer.window_set_position(area.position + (area.size - wanted) / 2)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if get_value("vsync") else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(get_value("fps_limit"))


static func apply_quality() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var root := tree.root
	match str(get_value("quality")):
		"low":
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.scaling_3d_scale = 0.75
		"medium":
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.scaling_3d_scale = 1.0
		_:
			root.msaa_3d = Viewport.MSAA_2X
			root.scaling_3d_scale = 1.0


## The buses come from res://default_bus_layout.tres. Adding them while the game runs is only a
## fallback: in a web browser that rewires the master bus away from the speakers (Godot's web
## sound), and the game is silent.
static func ensure_buses() -> void:
	for bus_name in ["Music", "Effects", "Voice"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, "Master")


static func apply_audio() -> void:
	ensure_buses()
	for key in AUDIO_BUSES:
		var index := AudioServer.get_bus_index(AUDIO_BUSES[key])
		var level := float(get_value(key))
		AudioServer.set_bus_volume_db(index, linear_to_db(level) if level > 0.0 else -80.0)
		AudioServer.set_bus_mute(index, level <= 0.0)
	var device := str(get_value("output_device"))
	if AudioServer.get_output_device_list().has(device):
		AudioServer.output_device = device
	if OS.has_feature("web"):
		# A note in the browser console (F12), to help when there is no sound.
		var levels := PackedStringArray()
		for bus in AudioServer.bus_count:
			levels.append("%s %.0f dB%s" % [AudioServer.get_bus_name(bus), AudioServer.get_bus_volume_db(bus), " (muted)" if AudioServer.is_bus_mute(bus) else ""])
		print("[sound] driver %s, output %s; %s" % [AudioServer.get_driver_name(), AudioServer.output_device, ", ".join(levels)])
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and (_focus_node == null or not is_instance_valid(_focus_node)):
		_focus_node = FocusMute.new()
		tree.root.add_child.call_deferred(_focus_node)


## Mutes the game while its window is in the background, if that option is on. Not in a web
## browser: there "focus" is the game's canvas, which a click on the address bar or a browser
## message takes away, and a muted web game did not come back. Browsers handle background tabs.
class FocusMute:
	extends Node

	func _notification(what: int) -> void:
		if OS.has_feature("web"):
			return
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT and bool(Settings.get_value("mute_unfocused")):
			AudioServer.set_bus_mute(0, true)
		elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
			AudioServer.set_bus_mute(0, float(Settings.get_value("master_volume")) <= 0.0)
