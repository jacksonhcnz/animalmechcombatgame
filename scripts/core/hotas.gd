class_name Hotas
extends RefCounted
## HOTAS (hands on throttle and stick): flight sticks, throttles and rudder pedals, on their own
## or as a set of separate devices (a stick and a throttle, say).
##
## Which joypads are HOTAS: any the player marks so in Options > HOTAS; otherwise one whose name
## sounds like a flight stick or throttle (Thrustmaster, Logitech X56, VKB, Virpil...), or any
## device SDL does not know as a gamepad. Everything else is a gamepad and keeps the usual gamepad
## bindings; InputSetup keeps those off the HOTAS so a stick's axes don't drive as a gamepad would.
##
## Axes are read directly every frame (PlayerController asks for them), so the throttle can be an
## absolute lever: it stays where you leave it. Buttons are bound to the game's input actions like
## keys (InputSetup puts them in the input map for the right device), so they work everywhere a key
## does. Every axis and button can be rebound in Options > HOTAS by moving or pressing it.

## The axes the game reads, with what they do by default.
const AXES: Array[String] = ["throttle", "stick_x", "stick_y", "twist", "strafe", "climb", "aim_x", "aim_y"]
const AXIS_TITLES := {
	"throttle": "Throttle",
	"stick_x": "Stick left / right",
	"stick_y": "Stick forward / back",
	"twist": "Twist / rudder",
	"strafe": "Strafe axis",
	"climb": "Climb axis",
	"aim_x": "Aim left / right",
	"aim_y": "Aim up / down",
}
const AXIS_HELP := {
	"throttle": "Speed. Stays where you leave it. Flying as a jet it sets the speed from idle to full.",
	"stick_x": "Aims left and right. Flying as a jet it banks.",
	"stick_y": "Aims up and down (pull back to aim up). Flying as a jet it pitches.",
	"twist": "Turns the legs (strafes with Halo handling).",
	"strafe": "Sidesteps. Optional: a mini-stick or rocker on the throttle.",
	"climb": "Climbs and dives when flying. Optional.",
	"aim_x": "A second aim axis (a mini-stick), which also aims while flying as a jet. Optional.",
	"aim_y": "The second aim axis, up and down. Optional.",
}
## Defaults that suit most single-device HOTAS (a T.Flight, an X52): axis 0 and 1 the stick,
## 2 the throttle (forward reads -1, so it is inverted), 3 the twist or rudder rocker.
const DEFAULT_AXES := {
	"throttle": {"axis": 2, "invert": true},
	"stick_x": {"axis": 0, "invert": false},
	"stick_y": {"axis": 1, "invert": false},
	"twist": {"axis": 3, "invert": false},
}
## Buttons, in the order Options lists them, with their default button (0 is the trigger).
const BUTTON_ACTIONS: Array[String] = ["fire_primary", "fire_secondary", "fire_melee", "use_equipment", "jump", "descend", "sprint", "fire_bomb", "move_back", "toggle_view", "center_aim", "free_look", "voice_menu"]
const DEFAULT_BUTTONS := {
	"fire_primary": 0, "fire_secondary": 1, "fire_melee": 2, "use_equipment": 3, "jump": 4,
	"descend": 5, "sprint": 6, "fire_bomb": 7, "toggle_view": 8, "center_aim": 9,
}
## A button bound to "jump" also climbs (as Space does on the keyboard).
const BUTTON_ALSO := {"jump": ["ascend"]}
const BUTTON_TITLES := {
	"fire_primary": "Primary weapon", "fire_secondary": "Secondary weapon", "fire_melee": "Melee",
	"use_equipment": "Use equipment", "jump": "Jump / climb", "descend": "Crouch / descend",
	"sprint": "Sprint", "fire_bomb": "Air Bomb", "move_back": "Reverse", "toggle_view": "Toggle view",
	"center_aim": "Centre aim", "free_look": "Free look", "voice_menu": "Voice menu",
}
const THROTTLE_MODES: Array[String] = ["forward", "centre"]
## Words in a device's name that mark it as a flight stick, throttle or pedals.
const NAME_WORDS: Array[String] = [
	"hotas", "throttle", "flight", "joystick", "stick", "rudder", "pedal", "x52", "x55", "x56", "x65",
	"t.16000", "t16000", "twcs", "warthog", "t.flight", "t-flight", "tflight", "hosas", "gladiator",
	"vkb", "virpil", "vpc", "saitek", "extreme 3d", "cyborg", "winwing", "orion", "sidewinder", "tca",
]

## Tests: stands in for the connected joypads ({"id", "name", "guid", "known"}); empty = the real ones.
static var sim_devices: Array = []


# ------------------------------------------------------------------ devices

## Every connected joypad: {"id", "name", "guid", "known"} (known = SDL maps it as a gamepad).
static func joypads() -> Array:
	if not sim_devices.is_empty():
		return sim_devices
	var found := []
	for id in Input.get_connected_joypads():
		found.append({"id": id, "name": Input.get_joy_name(id), "guid": Input.get_joy_guid(id), "known": Input.is_joy_known(id)})
	return found


## Whether a joypad is a HOTAS device (see the class notes).
static func is_hotas(pad: Dictionary) -> bool:
	var marked: Dictionary = Settings.get_value("hotas_devices")
	var guid := str(pad.get("guid", ""))
	if marked.has(guid):
		return marked[guid] == "hotas"
	return guess_hotas(pad)


## Whether a joypad looks like a HOTAS device by itself (before the player says otherwise).
static func guess_hotas(pad: Dictionary) -> bool:
	var name := str(pad.get("name", "")).to_lower()
	for word in NAME_WORDS:
		if name.contains(word):
			return true
	return not bool(pad.get("known", true))


static func devices() -> Array:
	return joypads().filter(func(pad: Dictionary) -> bool: return is_hotas(pad))


static func gamepads() -> Array:
	return joypads().filter(func(pad: Dictionary) -> bool: return not is_hotas(pad))


static func enabled() -> bool:
	return bool(Settings.get_value("hotas_enabled")) and not devices().is_empty()


## The connected HOTAS device a binding names (by guid), or the first HOTAS device when it names
## none; -1 when there is no such device.
static func device_for(binding: Dictionary) -> int:
	var hotas := devices()
	var guid := str(binding.get("device", ""))
	for pad in hotas:
		if guid == "" or str(pad["guid"]) == guid:
			return int(pad["id"])
	return -1


static func device_name(binding: Dictionary) -> String:
	var guid := str(binding.get("device", ""))
	for pad in joypads():
		if guid == "" or str(pad["guid"]) == guid:
			return str(pad["name"])
	return str(binding.get("name", "")) if guid != "" else ""


# ------------------------------------------------------------------ bindings

## An axis's binding ({"axis", "invert", "device"?, "name"?}), or {} when unbound.
static func axis_binding(function: String, axes: Dictionary = {}) -> Dictionary:
	var source: Dictionary = axes if not axes.is_empty() else Settings.get_value("hotas_axes")
	if source.has(function):
		return source[function]
	return DEFAULT_AXES.get(function, {})


## A button binding ({"button", "device"?, "name"?}), or {} when unbound.
static func button_binding(action: String, buttons: Dictionary = {}) -> Dictionary:
	var source: Dictionary = buttons if not buttons.is_empty() else Settings.get_value("hotas_buttons")
	if source.has(action):
		return source[action]
	if DEFAULT_BUTTONS.has(action):
		return {"button": DEFAULT_BUTTONS[action]}
	return {}


static func axis_text(binding: Dictionary) -> String:
	if binding.is_empty() or int(binding.get("axis", -1)) < 0:
		return "-"
	return "AXIS %d%s" % [int(binding["axis"]) + 1, " (INV)" if binding.get("invert", false) else ""]


static func button_text(binding: Dictionary) -> String:
	if binding.is_empty() or int(binding.get("button", -1)) < 0:
		return "-"
	return "BUTTON %d" % (int(binding["button"]) + 1)


## Keeps only well-formed bindings (an old or hand-edited settings file never breaks the game).
## An "unbound" entry ({"axis": -1} / {"button": -1}) clears a default.
static func clean_axes(raw: Variant) -> Dictionary:
	var clean := {}
	if raw is Dictionary:
		for function in raw:
			var entry: Variant = raw[function]
			if AXES.has(str(function)) and entry is Dictionary and entry.has("axis"):
				clean[str(function)] = {"axis": int(entry["axis"]), "invert": bool(entry.get("invert", false)), "device": str(entry.get("device", "")), "name": str(entry.get("name", ""))}
	return clean


static func clean_buttons(raw: Variant) -> Dictionary:
	var clean := {}
	if raw is Dictionary:
		for action in raw:
			var entry: Variant = raw[action]
			if BUTTON_ACTIONS.has(str(action)) and entry is Dictionary and entry.has("button"):
				clean[str(action)] = {"button": int(entry["button"]), "device": str(entry.get("device", "")), "name": str(entry.get("name", ""))}
	return clean


static func clean_devices(raw: Variant) -> Dictionary:
	var clean := {}
	if raw is Dictionary:
		for guid in raw:
			if ["hotas", "gamepad"].has(raw[guid]):
				clean[str(guid)] = str(raw[guid])
	return clean


## The input-map events for the HOTAS buttons: {action: [InputEventJoypadButton, ...]}, one event
## per bound button, for its own device only.
static func button_events() -> Dictionary:
	var events := {}
	if not bool(Settings.get_value("hotas_enabled")):
		return events
	for action in BUTTON_ACTIONS:
		var binding := button_binding(action)
		var button := int(binding.get("button", -1))
		var device := device_for(binding) if button >= 0 else -1
		if device < 0:
			continue
		for target in [action] + BUTTON_ALSO.get(action, []):
			var event := InputEventJoypadButton.new()
			event.device = device
			event.button_index = button as JoyButton
			if not events.has(target):
				events[target] = []
			events[target].append(event)
	return events


# ------------------------------------------------------------------ reading

## Where a bound axis sits now, -1 to 1 after its invert, with no dead zone (0 when not connected).
## The devices are the HOTAS ones by `is_hotas` unless `hotas_ids` lists the ones to use.
static func raw(binding: Dictionary, hotas_ids: Array = []) -> float:
	var index := int(binding.get("axis", -1))
	if index < 0:
		return 0.0
	var guid := str(binding.get("device", ""))
	for pad in joypads():
		var counts: bool = hotas_ids.has(int(pad["id"])) if not hotas_ids.is_empty() else is_hotas(pad)
		if counts and (guid == "" or str(pad["guid"]) == guid):
			var value := Input.get_joy_axis(int(pad["id"]), index as JoyAxis)
			return -value if binding.get("invert", false) else value
	return 0.0


## One axis, -1 to 1 after its invert and the dead zone (0 when unbound or not connected).
static func axis(function: String) -> float:
	var binding := axis_binding(function)
	var index := int(binding.get("axis", -1))
	if index < 0:
		return 0.0
	var device := device_for(binding)
	if device < 0:
		return 0.0
	var value := Input.get_joy_axis(device, index as JoyAxis)
	if binding.get("invert", false):
		value = -value
	var dead := clampf(float(Settings.get_value("hotas_deadzone")), 0.0, 0.5)
	if absf(value) <= dead:
		return 0.0
	return signf(value) * (absf(value) - dead) / (1.0 - dead)


## Where the throttle lever sits: -1 fully back to 1 fully forward (dead zone only at the ends).
static func lever() -> float:
	var binding := axis_binding("throttle")
	var index := int(binding.get("axis", -1))
	var device := device_for(binding) if index >= 0 else -1
	if device < 0:
		return -1.0 if throttle_mode() == "forward" else 0.0
	var value := Input.get_joy_axis(device, index as JoyAxis)
	if binding.get("invert", false):
		value = -value
	if throttle_mode() == "centre":
		var dead := clampf(float(Settings.get_value("hotas_deadzone")), 0.0, 0.5)
		return 0.0 if absf(value) <= dead else signf(value) * (absf(value) - dead) / (1.0 - dead)
	# Snap the last few percent at each end, so fully back is a dead stop and fully forward is full.
	var ends := 0.04
	return clampf((value + 1.0 - ends) / (2.0 - ends * 2.0), 0.0, 1.0) * 2.0 - 1.0


static func throttle_mode() -> String:
	return str(Settings.get_value("hotas_throttle"))


## The throttle as a drive: "forward" mode, 0 (lever back) to 1 (forward); "centre" mode, -1
## (back, reversing) through 0 (the middle) to 1.
static func drive() -> float:
	var at := lever()
	return (at + 1.0) * 0.5 if throttle_mode() == "forward" else at


## Everything PlayerController needs this frame, or {} when no HOTAS is in use.
static func read() -> Dictionary:
	if not enabled():
		return {}
	var values := {"drive": drive(), "lever": lever()}
	for function in AXES:
		if function != "throttle":
			values[function] = axis(function)
	values["throttle_bound"] = device_for(axis_binding("throttle")) >= 0 and int(axis_binding("throttle").get("axis", -1)) >= 0
	return values
