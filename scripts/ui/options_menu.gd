class_name OptionsMenu
extends Control
## The Options screen: Visuals, Controls, Audio and Gameplay tabs. Changes are held in a draft until
## "Apply settings" saves and applies them; Cancel throws the draft away. Display changes ask for
## confirmation and go back on their own if nobody confirms in time.

const TABS: Array[String] = ["Visuals", "Controls", "HOTAS", "Audio", "Gameplay", "VR", "Account"]
const TAB_KEYS := {
	"Visuals": ["display_mode", "resolution", "quality", "fps_limit", "vsync", "motion_blur", "show_fps", "show_minimap", "hud_plain_text"],
	"Controls": ["mouse_sens", "invert_y", "bindings"],
	"Audio": ["master_volume", "music_volume", "effects_volume", "voice_volume", "output_device", "mute_unfocused"],
	"Gameplay": ["hud_scale", "subtitles", "camera_shake", "damage_numbers", "color_vision", "sprint_mode", "ground_handling", "flight_handling"],
	"HOTAS": ["hotas_enabled", "hotas_throttle", "hotas_deadzone", "hotas_aim_speed", "hotas_axes", "hotas_buttons", "hotas_devices"],
	"VR": ["vr_controls", "vr_aim", "vr_vignette"],
	"Account": [],
}
const DISPLAY_KEYS: Array[String] = ["display_mode", "resolution", "vsync", "fps_limit", "quality"]
const CONFIRM_SECONDS := 10

## The remappable actions: title, description and the input actions one key cap sets.
const BINDING_ROWS := [
	{"title": "Movement", "desc": "Forward, left, backward, right.", "caps": [["move_forward"], ["turn_left"], ["move_back"], ["turn_right"]]},
	{"title": "Strafe", "desc": "Sidestep left and right.", "caps": [["strafe_left"], ["strafe_right"]]},
	{"title": "Jump / climb", "desc": "Jump, climb and boost.", "caps": [["jump", "ascend"]]},
	{"title": "Sprint", "desc": "Run faster, or throttle up when flying.", "caps": [["sprint"]]},
	{"title": "Crouch / descend", "desc": "Hold to crouch on the ground (lower, slower, steadier aim). Descend, or slow down, when flying.", "caps": [["descend"]]},
	{"title": "Primary weapon", "desc": "Fire your primary weapon.", "caps": [["fire_primary"]]},
	{"title": "Secondary weapon", "desc": "Fire your secondary weapon.", "caps": [["fire_secondary"]]},
	{"title": "Melee", "desc": "Bite, claw or strike.", "caps": [["fire_melee"]]},
	{"title": "Use equipment", "desc": "Drop the Air Bomb, fire flares or a smoke screen, or fire the Thruster.", "caps": [["use_equipment"]]},
	{"title": "Toggle view", "desc": "Cockpit or third person.", "caps": [["toggle_view"]]},
	{"title": "Centre aim", "desc": "Point the weapons straight ahead.", "caps": [["center_aim"]]},
	{"title": "Free look", "desc": "Hold to look around without moving your aim.", "caps": [["free_look"]]},
	{"title": "Voice menu", "desc": "Hold, move toward a call and let go to send it over the radio. Computer teammates answer and act on it.", "caps": [["voice_menu"]]},
	{"title": "Order: follow me", "desc": "Story mode: your teammates form up on you.", "caps": [["order_follow"]]},
	{"title": "Order: flank", "desc": "Story mode: your teammates swing wide round the enemy you're aiming at, then attack it.", "caps": [["order_flank"]]},
	{"title": "Order: attack my target", "desc": "Story mode: your teammates go after the enemy you're aiming at. With nobody in your sights, they fight as they like again.", "caps": [["order_focus"]]},
	{"title": "Order: hold", "desc": "Story mode: your teammates hold where you are now.", "caps": [["order_hold"]]},
]

var _draft: Dictionary = {}
var _tab: String = "Visuals"
var _tab_buttons: Dictionary = {}
var _left: PanelContainer
var _right: PanelContainer
var _status: Label
var _apply_button: Button
var _overlay: Control
var _listening: Array = []
var _listening_button: Button
var _binding_note: String = ""
var _confirm_left: int = 0
var _confirm_timer: Timer
var _before_apply: Dictionary = {}
## HOTAS binding waiting for an axis to move or a button to press: {"kind": "axis"|"button",
## "name": axis function or action, "rest": {device id: [axis values]}}, or {}.
var _hotas_listen: Dictionary = {}
var _hotas_note: String = ""
## Live meters on the HOTAS tab: [[ProgressBar, axis function], ...].
var _hotas_meters: Array = []
## The prompt for each axis: the way to move it that should read as positive.
const HOTAS_PROMPTS := {
	"throttle": "Push the throttle forward.", "stick_x": "Push the stick right.", "stick_y": "Pull the stick back.",
	"twist": "Twist the stick right (or press the right pedal).", "strafe": "Push it right.",
	"climb": "Push it to climb.", "aim_x": "Push it right.", "aim_y": "Push it up.",
}


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	InputSetup.ensure_actions()
	_draft = Settings.snapshot()
	var column := UiKit.page(self, UiKit.WIDE_SIDE)
	var reset := UiKit.outline_button("", _reset_tab)
	reset.text = "Reset tab to defaults"
	reset.name = "ResetTab"
	for child in reset.get_children():
		child.queue_free()
	reset.custom_minimum_size = Vector2(210, 44)
	var cancel := UiKit.outline_button("", _cancel)
	cancel.text = "Cancel"
	cancel.name = "Cancel"
	for child in cancel.get_children():
		child.queue_free()
	cancel.alignment = HORIZONTAL_ALIGNMENT_CENTER
	cancel.custom_minimum_size = Vector2(140, 44)
	_apply_button = UiKit.primary_button("Apply settings", _apply)
	_apply_button.custom_minimum_size = Vector2(140, 44)
	UiKit.header(column, [reset, cancel, _apply_button])
	UiKit.page_title(column, "Operations / Options", "Options", "Make the battlefield feel like home.", true)

	var tabs := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 0)
	column.add_child(tabs)
	var tab_row := UiKit.hbox(tabs, 0)
	for name in TABS:
		var b := Button.new()
		b.text = name.to_upper()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 44)
		b.add_theme_font_override("font", UiKit.mono_font())
		b.add_theme_font_size_override("font_size", UiKit.SMALL_SIZE)
		b.pressed.connect(func() -> void: _show_tab(name))
		tab_row.add_child(b)
		_tab_buttons[name] = b

	var body := UiKit.hbox(column, 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left = UiKit.panel(UiKit.PANEL, UiKit.BORDER, 22)
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.size_flags_stretch_ratio = 2.2
	_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_left)
	_right = UiKit.panel(UiKit.PANEL, UiKit.BORDER, 22)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.size_flags_stretch_ratio = 1.0
	body.add_child(_right)

	# Whether everything is applied, under the panels (the buttons are in the top bar).
	_status = UiKit.mono("", UiKit.DIM, UiKit.CAPTION_SIZE)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(_status)
	_changed()

	_confirm_timer = Timer.new()
	_confirm_timer.wait_time = 1.0
	_confirm_timer.timeout.connect(_confirm_tick)
	add_child(_confirm_timer)
	_show_tab("Visuals")


func _unhandled_key_input(event: InputEvent) -> void:
	_listen(event)


func _input(event: InputEvent) -> void:
	if not _listening.is_empty() and event is InputEventMouseButton:
		_listen(event)
	if not _hotas_listen.is_empty():
		_hotas_input(event)


func _process(_delta: float) -> void:
	if _tab != "HOTAS":
		return
	var ids := _hotas_ids()
	for meter in _hotas_meters:
		var bar: ProgressBar = meter[0]
		if is_instance_valid(bar):
			bar.value = Hotas.raw(_hotas_axis(meter[1]), ids)
	if _hotas_listen.get("kind", "") == "axis":
		_hotas_detect_axis(ids)


## While a key cap is waiting, the next key or mouse button becomes its binding (Esc cancels).
func _listen(event: InputEvent) -> void:
	if _listening.is_empty():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_stop_listening()
		get_viewport().set_input_as_handled()
		return
	var binding := Settings.binding_from_event(event)
	if binding.is_empty():
		return
	get_viewport().set_input_as_handled()
	var actions := _listening.duplicate()
	var clash := _clash(actions, binding)
	var bindings: Dictionary = _draft["bindings"]
	for action in actions:
		bindings[action] = binding
	_binding_note = "" if clash == "" else "Warning: %s is already used for %s." % [Settings.binding_text(binding), clash]
	_stop_listening()
	_changed()
	_show_tab("Controls")


func _stop_listening() -> void:
	_listening = []
	_listening_button = null
	_hotas_listen = {}


# ------------------------------------------------------------ HOTAS binding

## The ids of the joypads the draft treats as HOTAS.
func _hotas_ids() -> Array:
	var ids := []
	for pad in Hotas.joypads():
		if _draft_hotas(pad):
			ids.append(int(pad["id"]))
	return ids


func _draft_hotas(pad: Dictionary) -> bool:
	var marked: Dictionary = _draft["hotas_devices"]
	if marked.has(str(pad["guid"])):
		return marked[str(pad["guid"])] == "hotas"
	return Hotas.guess_hotas(pad)


func _hotas_axis(function: String) -> Dictionary:
	return Hotas.axis_binding(function, _draft["hotas_axes"]) if _draft["hotas_axes"].has(function) else Hotas.DEFAULT_AXES.get(function, {})


func _hotas_button(action: String) -> Dictionary:
	if _draft["hotas_buttons"].has(action):
		return _draft["hotas_buttons"][action]
	return {"button": Hotas.DEFAULT_BUTTONS[action]} if Hotas.DEFAULT_BUTTONS.has(action) else {}


func _pad_by_id(id: int) -> Dictionary:
	for pad in Hotas.joypads():
		if int(pad["id"]) == id:
			return pad
	return {}


## Starts waiting for a HOTAS axis to move (or a button to be pressed).
func _hotas_wait(kind: String, name: String) -> void:
	_stop_listening()
	var rest := {}
	for id in _hotas_ids():
		var values := []
		for axis in JOY_AXIS_MAX:
			values.append(Input.get_joy_axis(id, axis as JoyAxis))
		rest[id] = values
	_hotas_listen = {"kind": kind, "name": name, "rest": rest}
	if _hotas_ids().is_empty():
		_hotas_note = "No HOTAS plugged in. Plug it in, or mark the device as HOTAS above."
		_hotas_listen = {}
	elif kind == "axis":
		_hotas_note = HOTAS_PROMPTS[name] + " Esc cancels."
	else:
		_hotas_note = "Press a button on the HOTAS for %s. Esc cancels." % Hotas.BUTTON_TITLES[name]
	_show_tab("HOTAS", true)


## While waiting for an axis: the axis that has moved furthest from where it was gets the binding;
## moved the negative way, it is inverted, so the way the prompt asked for reads as positive.
func _hotas_detect_axis(ids: Array) -> void:
	var rest: Dictionary = _hotas_listen["rest"]
	var best := 0.45
	var found := {}
	for id in ids:
		if not rest.has(id):
			continue
		for axis in JOY_AXIS_MAX:
			var moved := Input.get_joy_axis(id, axis as JoyAxis) - float(rest[id][axis])
			if absf(moved) > best:
				best = absf(moved)
				var pad := _pad_by_id(id)
				found = {"axis": axis, "invert": moved < 0.0, "device": str(pad.get("guid", "")), "name": str(pad.get("name", ""))}
	if found.is_empty():
		return
	var function: String = _hotas_listen["name"]
	_draft["hotas_axes"][function] = found
	_hotas_note = "%s: axis %d on %s%s." % [Hotas.AXIS_TITLES[function], int(found["axis"]) + 1, found["name"], ", inverted" if found["invert"] else ""]
	_stop_listening()
	_changed()
	_show_tab("HOTAS", true)


func _hotas_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_hotas_note = ""
		_stop_listening()
		get_viewport().set_input_as_handled()
		_show_tab("HOTAS", true)
		return
	if _hotas_listen.get("kind", "") != "button" or not (event is InputEventJoypadButton and event.pressed):
		return
	get_viewport().set_input_as_handled()
	var pad := _pad_by_id(event.device)
	if pad.is_empty() or not _draft_hotas(pad):
		_hotas_note = "That was a gamepad. Mark the device as HOTAS above to use its buttons."
		_show_tab("HOTAS", true)
		return
	var action: String = _hotas_listen["name"]
	var binding := {"button": int(event.button_index), "device": str(pad["guid"]), "name": str(pad["name"])}
	var clash := ""
	for other in Hotas.BUTTON_ACTIONS:
		var theirs := _hotas_button(other)
		if other != action and int(theirs.get("button", -1)) == binding["button"] and str(theirs.get("device", "")) in ["", binding["device"]]:
			clash = Hotas.BUTTON_TITLES[other]
	_draft["hotas_buttons"][action] = binding
	_hotas_note = "%s: button %d.%s" % [Hotas.BUTTON_TITLES[action], binding["button"] + 1, "" if clash == "" else " Warning: also used for %s." % clash]
	_stop_listening()
	_changed()
	_show_tab("HOTAS", true)


## The title of another row that already uses this binding, or "".
func _clash(actions: Array, binding: Dictionary) -> String:
	for row in BINDING_ROWS:
		for cap in row["caps"]:
			if cap == actions or cap.has(actions[0]):
				continue
			if Settings.binding_for(cap[0], _draft["bindings"]) == binding:
				return str(row["title"])
	return ""


func _dirty() -> bool:
	return _draft != Settings.snapshot()


func _changed() -> void:
	var dirty := _dirty()
	_status.text = "Changes not yet applied" if dirty else "All changes applied"
	_status.add_theme_color_override("font_color", UiKit.LIME if dirty else UiKit.DIM)
	_status.text = _status.text.to_upper()
	# Nothing to apply: the button takes you back to the main menu instead.
	if _apply_button != null:
		_apply_button.text = "Apply settings" if dirty else "Main menu"


func _cancel() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _reset_tab() -> void:
	for key in TAB_KEYS[_tab]:
		_draft[key] = Settings.DEFAULTS[key].duplicate(true) if Settings.DEFAULTS[key] is Dictionary else Settings.DEFAULTS[key]
	_binding_note = ""
	_changed()
	_show_tab(_tab)


func _apply() -> void:
	if not _dirty():
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return
	_before_apply = Settings.snapshot()
	var display_changed := false
	for key in DISPLAY_KEYS:
		if _draft[key] != _before_apply[key]:
			display_changed = true
	Settings.replace_all(_draft)
	Settings.save()
	Settings.apply_all()
	_changed()
	if display_changed and DisplayServer.get_name() != "headless":
		_ask_keep()


## "Keep these display settings?" with a countdown; doing nothing puts the old settings back.
func _ask_keep() -> void:
	_confirm_left = CONFIRM_SECONDS
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(centre)
	var panel := UiKit.panel(UiKit.PANEL, UiKit.LIME, 24)
	centre.add_child(panel)
	var box := UiKit.vbox(panel, 12)
	box.add_child(UiKit.mono("Display changed"))
	box.add_child(UiKit.heading("Keep these settings?", UiKit.PANEL_TITLE_SIZE))
	var countdown := UiKit.label("", UiKit.BODY_SIZE, UiKit.DIM)
	countdown.name = "Countdown"
	box.add_child(countdown)
	var row := UiKit.hbox(box, 12)
	var keep := UiKit.primary_button("Keep", _keep_display)
	keep.custom_minimum_size = Vector2(160, 44)
	row.add_child(keep)
	var revert := UiKit.outline_button("Revert", _revert_display)
	revert.custom_minimum_size = Vector2(160, 44)
	row.add_child(revert)
	add_child(_overlay)
	_update_countdown()
	_confirm_timer.start()


func _update_countdown() -> void:
	var label := _overlay.find_child("Countdown", true, false) as Label
	if label != null:
		label.text = "Going back to the old display settings in %d seconds." % _confirm_left


func _confirm_tick() -> void:
	_confirm_left -= 1
	if _confirm_left <= 0:
		_revert_display()
	elif _overlay != null:
		_update_countdown()


func _close_overlay() -> void:
	_confirm_timer.stop()
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


func _keep_display() -> void:
	_close_overlay()


func _revert_display() -> void:
	_close_overlay()
	for key in DISPLAY_KEYS:
		Settings.values[key] = _before_apply[key]
		_draft[key] = _before_apply[key]
	Settings.save()
	Settings.apply_all()
	_changed()
	_show_tab(_tab)


# ------------------------------------------------------------------ tab pages

func _show_tab(tab: String, keep_listening: bool = false) -> void:
	_tab = tab
	if not keep_listening:
		_stop_listening()
		if tab != "HOTAS":
			_hotas_note = ""
	_hotas_meters = []
	for name in _tab_buttons:
		var b: Button = _tab_buttons[name]
		var on: bool = name == tab
		var fill := UiKit.LIME_SOFT if on else UiKit.PANEL
		for key in ["normal", "hover", "pressed", "focus"]:
			var style := UiKit.box(fill, fill, 0, 0, 0)
			style.border_width_bottom = 2 if on else 0
			style.border_color = UiKit.LIME
			b.add_theme_stylebox_override(key, style)
		b.add_theme_color_override("font_color", UiKit.LIME if on else UiKit.TEXT)
		b.add_theme_color_override("font_hover_color", UiKit.LIME if on else UiKit.TEXT)
		b.add_theme_color_override("font_pressed_color", UiKit.LIME)
		b.add_theme_color_override("font_focus_color", UiKit.LIME if on else UiKit.TEXT)
	for child in _left.get_children():
		child.queue_free()
	for child in _right.get_children():
		child.queue_free()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_left.add_child(scroll)
	var box := UiKit.vbox(scroll, 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var head := UiKit.hbox(box, 0)
	var captions := {"Visuals": ["Display & performance", "Current value"], "Controls": ["Keyboard & mouse", "Binding / value"], "Audio": ["Volume & output", "Level / value"], "Gameplay": ["HUD & play preferences", "Current value"], "HOTAS": ["Flight stick & throttle", "Binding / value"], "VR": ["Virtual reality", "Current value"], "Account": ["Your inventory", "Acts at once"]}
	var caption := UiKit.mono(captions[tab][0])
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(caption)
	head.add_child(UiKit.mono(captions[tab][1], UiKit.DIM, UiKit.CAPTION_SIZE))
	UiKit.spacer(box, 8)
	match tab:
		"Visuals":
			_build_visuals(box)
		"Controls":
			_build_controls(box)
		"Audio":
			_build_audio(box)
		"HOTAS":
			_build_hotas(box)
		"VR":
			_build_vr(box)
		"Account":
			var account := AccountPanel.new()
			account.name = "AccountPanel"
			box.add_child(account)
		_:
			_build_gameplay(box)
	_build_side()
	_changed()


## One setting: a title and a line of help on the left, its control on the right, a rule beneath.
func _row(parent: Control, title: String, desc: String, control: Control) -> void:
	UiKit.rule(parent)
	var row := UiKit.hbox(parent, 12)
	row.custom_minimum_size = Vector2(0, 52)
	var text := UiKit.vbox(row, 2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_child(UiKit.label(title, UiKit.BODY_SIZE))
	# Long help wraps onto more lines rather than pushing the page wider than the screen.
	var help := UiKit.label(desc, UiKit.SMALL_SIZE, UiKit.DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(120, 0)
	text.add_child(help)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)


func _dropdown(key: String, labels: Array, values: Array) -> OptionButton:
	var pick := OptionButton.new()
	pick.custom_minimum_size = Vector2(210, UiKit.CONTROL_HEIGHT)
	UiKit.style_input(pick)
	pick.custom_minimum_size = Vector2(210, UiKit.CONTROL_HEIGHT)
	for i in labels.size():
		pick.add_item(str(labels[i]))
		pick.set_item_metadata(i, values[i])
	pick.select(maxi(0, values.find(_draft[key])))
	pick.item_selected.connect(func(i: int) -> void:
		_draft[key] = pick.get_item_metadata(i)
		_changed()
		if _tab == "Visuals":
			_build_side_only())
	return pick


func _switch(key: String) -> UiKit.Toggle:
	var t := UiKit.Toggle.new(bool(_draft[key]))
	t.toggled.connect(func(on: bool) -> void:
		_draft[key] = on
		_changed())
	return t


func _slider_row(key: String, low: float, high: float, step: float, as_percent: bool) -> Control:
	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", 14)
	var s := UiKit.slider(float(_draft[key]) * (100.0 if as_percent else 1.0), low, high, step)
	holder.add_child(s)
	var value := UiKit.mono("", UiKit.TEXT, UiKit.CAPTION_SIZE)
	value.custom_minimum_size = Vector2(52, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(value)
	var show := func(v: float) -> void:
		value.text = ("%d%%" % roundi(v)) if as_percent else ("%.2f" % v)
	show.call(s.value)
	s.value_changed.connect(func(v: float) -> void:
		_draft[key] = v / 100.0 if as_percent else v
		show.call(v)
		_changed())
	return holder


func _build_visuals(box: Control) -> void:
	_row(box, "Display mode", "Choose how the game fills your screen.", _dropdown("display_mode", ["Windowed", "Borderless", "Full screen"], Settings.DISPLAY_MODES))
	var res_labels := []
	for r in Settings.RESOLUTIONS:
		res_labels.append(r.replace("x", " × "))
	_row(box, "Resolution", "Window size when playing windowed.", _dropdown("resolution", res_labels, Settings.RESOLUTIONS))
	_row(box, "Graphics quality", "Low: no shadows. Medium: lighter shadows. High: full.", _dropdown("quality", ["Low", "Medium", "High"], Settings.QUALITIES))
	var fps_labels := []
	for f in Settings.FPS_LIMITS:
		fps_labels.append("Unlimited" if f == 0 else "%d FPS" % f)
	_row(box, "Frame rate limit", "Set the maximum number of frames per second.", _dropdown("fps_limit", fps_labels, Settings.FPS_LIMITS))
	_row(box, "V-sync", "Reduce screen tearing.", _switch("vsync"))
	_row(box, "Motion blur", "Blur the view during movement.", _switch("motion_blur"))
	_row(box, "FPS counter", "Show frames per second in the corner.", _switch("show_fps"))
	_row(box, "Sound minimap", "Show a radar of the sounds around you in the top-right corner.", _switch("show_minimap"))
	_row(box, "HUD as plain text", "Show health and weapons as lists of text instead of the mech and weapon pictures.", _switch("hud_plain_text"))


func _build_controls(box: Control) -> void:
	for row in BINDING_ROWS:
		var caps := HBoxContainer.new()
		caps.add_theme_constant_override("separation", 8)
		for cap in row["caps"]:
			caps.add_child(_key_cap(cap))
		_row(box, row["title"], row["desc"], caps)
	_row(box, "Mouse sensitivity", "Adjust aiming speed.", _slider_row("mouse_sens", 0.2, 3.0, 0.05, false))
	_row(box, "Invert mouse Y-axis", "Reverse vertical aiming direction.", _switch("invert_y"))


func _key_cap(actions: Array) -> Button:
	var b := Button.new()
	var binding := Settings.binding_for(actions[0], _draft["bindings"])
	var waiting := _listening == actions
	b.text = "..." if waiting else Settings.binding_text(binding)
	b.custom_minimum_size = Vector2(52, UiKit.CONTROL_HEIGHT)
	b.add_theme_font_override("font", UiKit.mono_font())
	b.add_theme_font_size_override("font_size", UiKit.CAPTION_SIZE)
	for key in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(key, UiKit.box(UiKit.INNER, UiKit.LIME if waiting else UiKit.BORDER.lightened(0.2), 8))
	b.add_theme_color_override("font_color", UiKit.LIME if waiting else UiKit.TEXT)
	b.add_theme_color_override("font_hover_color", UiKit.LIME)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func() -> void:
		_listening = actions.duplicate()
		_binding_note = "Press a key or mouse button for this action. Esc cancels."
		_show_tab("Controls"))
	return b


func _build_audio(box: Control) -> void:
	_row(box, "Master volume", "Overall volume for all game audio.", _slider_row("master_volume", 0.0, 100.0, 1.0, true))
	_row(box, "Music volume", "Menu and in-match music.", _slider_row("music_volume", 0.0, 100.0, 1.0, true))
	_row(box, "Effects volume", "Weapons, impacts and environmental sounds.", _slider_row("effects_volume", 0.0, 100.0, 1.0, true))
	_row(box, "Voice volume", "Pilot callouts and voice lines.", _slider_row("voice_volume", 0.0, 100.0, 1.0, true))
	var devices: Array = Array(AudioServer.get_output_device_list())
	if not devices.has("Default"):
		devices.push_front("Default")
	var labels: Array = devices.map(func(d: String) -> String: return "System default" if d == "Default" else d)
	if not devices.has(_draft["output_device"]):
		_draft["output_device"] = "Default"
	_row(box, "Output device", "Choose where game audio is played.", _dropdown("output_device", labels, devices))
	_row(box, "Mute when unfocused", "Silence audio while the game is in the background.", _switch("mute_unfocused"))


func _build_gameplay(box: Control) -> void:
	_row(box, "HUD scale", "Adjust the size of in-game information.", _dropdown("hud_scale", ["75%", "100%", "125%", "150%"], Settings.HUD_SCALES))
	_row(box, "Subtitles", "Display captions for spoken dialogue.", _switch("subtitles"))
	_row(box, "Camera shake", "Control camera movement from impacts.", _dropdown("camera_shake", ["Off", "Reduced", "Full"], Settings.SHAKE_LEVELS))
	_row(box, "Damage numbers", "Show damage dealt to enemy mechs.", _switch("damage_numbers"))
	_row(box, "Color vision mode", "Adjust gameplay indicators for visibility.", _dropdown("color_vision", ["Off", "Protanopia", "Deuteranopia", "Tritanopia"], Settings.COLOR_MODES))
	_row(box, "Sprint behavior", "Hold or toggle the sprint input.", _dropdown("sprint_mode", ["Hold", "Toggle"], Settings.SPRINT_MODES))
	_row(box, "Ground mech handling", "Halo: drive like the Ghost; the mech turns to where you look and A and D strafe. Tank: A and D turn the legs and the mouse turns the head.", _dropdown("ground_handling", ["Halo", "Tank"], Settings.GROUND_HANDLINGS))
	_row(box, "Flying mech handling", "Halo: fly like the Banshee; the nose follows your aim and it hovers. VTOL: hover on jets, then speed up to fly like a jet (Battlefield style).", _dropdown("flight_handling", ["Halo", "VTOL"], Settings.FLIGHT_HANDLINGS))


func _build_hotas(box: Control) -> void:
	var pads := Hotas.joypads()
	if pads.is_empty():
		_row(box, "No controllers plugged in", "Plug in your flight stick, throttle or pedals; they show up here.", UiKit.mono("-", UiKit.DIM, UiKit.CAPTION_SIZE))
	for pad in pads:
		var guid := str(pad["guid"])
		var pick := OptionButton.new()
		UiKit.style_input(pick)
		pick.custom_minimum_size = Vector2(210, UiKit.CONTROL_HEIGHT)
		pick.add_item("HOTAS")
		pick.add_item("Gamepad")
		pick.select(0 if _draft_hotas(pad) else 1)
		pick.item_selected.connect(func(i: int) -> void:
			_draft["hotas_devices"][guid] = "hotas" if i == 0 else "gamepad"
			_changed()
			_show_tab("HOTAS"))
		_row(box, str(pad["name"]), "Use as a HOTAS device or as a gamepad.%s" % (" Recognised as HOTAS." if Hotas.guess_hotas(pad) else ""), pick)
	_row(box, "Use HOTAS", "Fly and drive with your flight stick and throttle.", _switch("hotas_enabled"))
	_row(box, "Throttle", "Forward only: lever back stops, forward is full speed (reverse on a button). Centre stop: the middle stops, back reverses.", _dropdown("hotas_throttle", ["Forward only", "Centre stop"], Hotas.THROTTLE_MODES))
	_row(box, "Dead zone", "How far an axis moves before it counts.", _slider_row("hotas_deadzone", 0.0, 30.0, 1.0, true))
	_row(box, "Aim speed", "How fast the stick swings the guns.", _slider_row("hotas_aim_speed", 0.2, 3.0, 0.05, false))
	for function in Hotas.AXES:
		var holder := HBoxContainer.new()
		holder.add_theme_constant_override("separation", 8)
		var bar := ProgressBar.new()
		bar.min_value = -1.0
		bar.max_value = 1.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(70, 8)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		holder.add_child(bar)
		_hotas_meters.append([bar, function])
		var binding := _hotas_axis(function)
		var waiting: bool = _hotas_listen.get("name", "") == function
		holder.add_child(_hotas_cap("MOVE IT" if waiting else Hotas.axis_text(binding), waiting, func() -> void: _hotas_wait("axis", function)))
		holder.add_child(_hotas_clear(func() -> void: _draft["hotas_axes"][function] = {"axis": -1, "invert": false, "device": "", "name": ""}))
		var where := Hotas.device_name(binding) if int(binding.get("axis", -1)) >= 0 else ""
		_row(box, Hotas.AXIS_TITLES[function], Hotas.AXIS_HELP[function] + ("" if where == "" else " (%s)" % where), holder)
	for action in Hotas.BUTTON_ACTIONS:
		var holder := HBoxContainer.new()
		holder.add_theme_constant_override("separation", 8)
		var waiting: bool = _hotas_listen.get("name", "") == action
		holder.add_child(_hotas_cap("PRESS IT" if waiting else Hotas.button_text(_hotas_button(action)), waiting, func() -> void: _hotas_wait("button", action)))
		holder.add_child(_hotas_clear(func() -> void: _draft["hotas_buttons"][action] = {"button": -1, "device": "", "name": ""}))
		_row(box, Hotas.BUTTON_TITLES[action], "Button for this action.", holder)


func _hotas_cap(text: String, waiting: bool, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(110, UiKit.CONTROL_HEIGHT)
	b.add_theme_font_override("font", UiKit.mono_font())
	b.add_theme_font_size_override("font_size", UiKit.CAPTION_SIZE)
	for key in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(key, UiKit.box(UiKit.INNER, UiKit.LIME if waiting else UiKit.BORDER.lightened(0.2), 8))
	b.add_theme_color_override("font_color", UiKit.LIME if waiting else UiKit.TEXT)
	b.add_theme_color_override("font_hover_color", UiKit.LIME)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(on_press)
	return b


func _hotas_clear(clear: Callable) -> Button:
	var b := Button.new()
	b.text = "×"
	b.tooltip_text = "Unbind"
	b.custom_minimum_size = Vector2(32, UiKit.CONTROL_HEIGHT)
	b.flat = true
	b.add_theme_color_override("font_color", UiKit.DIM)
	b.pressed.connect(func() -> void:
		clear.call()
		_changed()
		_show_tab("HOTAS"))
	return b


func _build_vr(box: Control) -> void:
	var in_vr := Vr.active()
	var start := UiKit.primary_button("Leave VR" if in_vr else "Restart in VR", func() -> void:
		if _dirty():
			Settings.replace_all(_draft)
			Settings.save()
		Vr.restart(not in_vr))
	start.custom_minimum_size = Vector2(210, UiKit.CONTROL_HEIGHT)
	_row(box, "Play in VR" if not in_vr else "Playing in VR", "Start SteamVR or the Quest Link app first. The game restarts in your headset (the \"(VR)\" shortcut starts it that way too)." if not in_vr else "The game restarts on the monitor.", start)
	_row(box, "VR controls", "Motion controllers: sticks drive, triggers fire. Usual: keyboard, gamepad or HOTAS. Cockpit levers: grab a throttle and joystick.", _dropdown("vr_controls", ["Motion controllers", "Usual controls", "Cockpit levers"], Settings.VR_CONTROLS))
	_row(box, "VR aiming", "The guns follow your head, or your right controller.", _dropdown("vr_aim", ["Where you look", "Where your hand points"], Settings.VR_AIMS))
	_row(box, "Comfort vignette", "Darkens the edges during fast turns and speed-ups, against motion sickness.", _switch("vr_vignette"))


# ------------------------------------------------------------ side panel

func _build_side_only() -> void:
	for child in _right.get_children():
		child.queue_free()
	_build_side()


func _build_side() -> void:
	var box := UiKit.vbox(_right, 10)
	match _tab:
		"Visuals":
			var parts := str(_draft["resolution"]).split("x")
			var w := int(parts[0])
			var h := int(parts[1])
			var mode_names := {"windowed": "Windowed", "borderless": "Borderless", "fullscreen": "Full screen"}
			box.add_child(UiKit.mono("Display profile"))
			box.add_child(UiKit.heading("%d × %d" % [w, h], UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("%s  /  %s" % [mode_names[_draft["display_mode"]], _aspect(w, h)], UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "Clarity first", "Keep your target in focus.", "Turn off motion blur for a cleaner view during fast turns and close-range combat.", "Display changes require confirmation before they are kept.")
		"Controls":
			box.add_child(UiKit.mono("Input profile"))
			box.add_child(UiKit.heading("Keyboard + mouse", UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("Precision starts with a familiar setup.", UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "Make it yours", "Every action within reach.", "Select a binding to assign another key or mouse button. A warning appears if that input is already in use.", _binding_note if _binding_note != "" else "LMB: left mouse button\nRMB: right mouse button")
		"Audio":
			box.add_child(UiKit.mono("Output profile"))
			var device := str(_draft["output_device"])
			box.add_child(UiKit.heading("System default" if device == "Default" else device, UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("Use the audio device selected by your system.", UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "Hear the battlefield", "Let the important sounds through.", "Keep effects above music to make incoming fire and nearby combat easier to hear.", "Master volume affects every audio channel.")
		"HOTAS":
			var hotas := _hotas_ids().size()
			box.add_child(UiKit.mono("Flight stick & throttle"))
			box.add_child(UiKit.heading("%d device%s" % [hotas, "" if hotas == 1 else "s"] if hotas > 0 else "None plugged in", UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("Stick and throttle can be separate devices.", UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "How it flies", "Throttle drives, stick aims, twist turns.", "The throttle stays where you leave it. The stick swings the guns; the twist or rudder pedals turn the legs. Flying as a jet, the stick banks and pitches and the throttle sets the speed. Select an axis or button, then move or press it on the HOTAS.", _hotas_note if _hotas_note != "" else "The bars show where each axis sits now, so you can check the bindings before applying.")
		"VR":
			box.add_child(UiKit.mono("Headset"))
			box.add_child(UiKit.heading("In VR" if Vr.active() else "On the monitor", UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("You sit in the mech's cockpit, life size.", UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "Motion controllers", "Left stick drives, right stick turns.", "Left trigger: primary. Right trigger: secondary. Right grip: melee. Left grip: sprint. A: jump. B: equipment. X: bomb. Y: re-centre the view. Menu: pause. In menus, point and pull the trigger to click; the stick scrolls.", "Cockpit levers: squeeze the grip on a handle to hold it. The throttle stays where you leave it; the joystick springs back.")
		"Account":
			box.add_child(UiKit.mono("Your inventory"))
			box.add_child(UiKit.heading("Yours, on every server.", UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("Your guns, scrap, mechs and upgrades are kept on this PC, and come with you to every server you join.", UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "Keep it safe", "Save it to a file now and then.", "On a new computer, load the file here to carry on where you left off.", "Story mode keeps its own careers, apart from this.")
		_:
			box.add_child(UiKit.mono("Pilot preferences"))
			box.add_child(UiKit.heading("Your comfort. Your call.", UiKit.PANEL_TITLE_SIZE))
			box.add_child(UiKit.label("Tune how information looks and feels.", UiKit.SMALL_SIZE, UiKit.DIM))
			_side_tip(box, "Built around you", "Stay focused on the fight.", "Use a comfortable HUD size and reduce camera shake to keep combat information easy to follow.", "Match rules are set separately by the host.")


func _side_tip(box: VBoxContainer, caption: String, headline: String, text: String, note: String) -> void:
	UiKit.rule(box)
	box.add_child(UiKit.mono(caption))
	box.add_child(UiKit.label(headline, UiKit.SUBHEADING_SIZE))
	var body := UiKit.label(text, UiKit.SMALL_SIZE, UiKit.DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(body)
	UiKit.spacer(box)
	var holder := UiKit.panel(UiKit.INNER, UiKit.BORDER, 12)
	box.add_child(holder)
	var n := UiKit.label(note, UiKit.SMALL_SIZE, UiKit.DIM)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	holder.add_child(n)


func _aspect(w: int, h: int) -> String:
	var divisor := _gcd(w, h)
	return "%d:%d" % [w / divisor, h / divisor]


func _gcd(a: int, b: int) -> int:
	return a if b == 0 else _gcd(b, a % b)
