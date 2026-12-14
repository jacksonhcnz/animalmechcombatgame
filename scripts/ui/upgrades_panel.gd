class_name UpgradesPanel
extends Control
## A weapon's upgrades, opened from the Manage mechs page: its XP and level where it was earned, and
## for each level a choice of two upgrades. Picks are saved at once and used from the next spawn;
## a server only uses the picks for levels the weapon has reached there.

signal closed

const DESIGN_SIZE := Vector2(1180, 820)

var weapon_id: String = ""
var source: String = ""

var _frame: PanelContainer
var _weapon_pick: OptionButton
var _source_pick: OptionButton
var _xp_label: Label
var _bar_holder: VBoxContainer
var _rows: VBoxContainer


## Opens the upgrades for a weapon over `over` (the window, or a page).
static func open(over: Node, weapon: String, from_source: String = "") -> UpgradesPanel:
	var panel := UpgradesPanel.new()
	panel.weapon_id = weapon
	panel.source = from_source
	over.add_child(panel)
	return panel


func _ready() -> void:
	if not WeaponUpgrades.has_tree(weapon_id):
		weapon_id = WeaponUpgrades.weapon_ids()[0]
	var sources := XpProgress.sources()
	if not sources.has(source):
		source = sources[0]
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_frame = UiKit.panel(UiKit.PANEL, UiKit.BORDER, 22)
	add_child(_frame)
	resized.connect(_fit)
	# Wrapped text is measured at no width at first, which can stretch the frame: fit it again.
	_frame.minimum_size_changed.connect(func() -> void: _fit.call_deferred())
	_fit.call_deferred()
	var column := UiKit.vbox(_frame, 12)
	var top := UiKit.hbox(column, 12)
	var titles := UiKit.vbox(top, 2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.mono("Weapon XP / Upgrades"))
	titles.add_child(UiKit.heading("Upgrades", 30))
	var close := UiKit.outline_button("Close", _close)
	close.name = "CloseButton"
	close.custom_minimum_size = Vector2(120, 40)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(close)

	var picks_row := UiKit.hbox(column, 12)
	picks_row.add_child(_caption("Weapon"))
	_weapon_pick = OptionButton.new()
	_weapon_pick.name = "WeaponPick"
	UiKit.style_input(_weapon_pick)
	_weapon_pick.custom_minimum_size = Vector2(260, 40)
	for id in WeaponUpgrades.weapon_ids():
		_weapon_pick.add_item(str(GameData.get_entry("weapons", id)["name"]))
		_weapon_pick.set_item_metadata(_weapon_pick.item_count - 1, id)
		if id == weapon_id:
			_weapon_pick.select(_weapon_pick.item_count - 1)
	_weapon_pick.item_selected.connect(func(i: int) -> void:
		weapon_id = str(_weapon_pick.get_item_metadata(i))
		_refresh())
	picks_row.add_child(_weapon_pick)
	UiKit.spacer(picks_row, 0).custom_minimum_size = Vector2(20, 0)
	picks_row.add_child(_caption("Progress on"))
	_source_pick = OptionButton.new()
	_source_pick.name = "SourcePick"
	UiKit.style_input(_source_pick)
	_source_pick.custom_minimum_size = Vector2(260, 40)
	for name in sources:
		_source_pick.add_item(name)
		if name == source:
			_source_pick.select(_source_pick.item_count - 1)
	_source_pick.item_selected.connect(func(i: int) -> void:
		source = _source_pick.get_item_text(i)
		_refresh())
	picks_row.add_child(_source_pick)

	_xp_label = UiKit.mono("", UiKit.TEXT, 13)
	_xp_label.name = "XpLabel"
	column.add_child(_xp_label)
	_bar_holder = UiKit.vbox(column, 0)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	column.add_child(scroll)
	_rows = UiKit.vbox(scroll, 10)
	_rows.name = "Rows"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var note := UiKit.label("Pick one upgrade at each level; you can change your picks at any time. They are used from your next spawn. Each server keeps its own XP, so a server only uses the upgrades your gun has reached there (offline practice and games you host use this device's XP).", 12, UiKit.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	_refresh()


func _caption(text: String) -> Label:
	var label := UiKit.mono(text, UiKit.DIM, 10)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _fit() -> void:
	if not is_inside_tree():
		return
	var room := size - Vector2(48, 48)
	var factor := minf(1.0, minf(room.x / DESIGN_SIZE.x, room.y / DESIGN_SIZE.y))
	_frame.scale = Vector2(factor, factor)
	_frame.size = (room / factor).min(DESIGN_SIZE)
	_frame.position = (size - _frame.size * factor) * 0.5


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
	queue_free()


func _refresh() -> void:
	var xp := XpProgress.xp(source, weapon_id)
	var level := WeaponUpgrades.level_for(xp)
	var next := WeaponUpgrades.next_threshold(xp)
	var name := str(GameData.get_entry("weapons", weapon_id)["name"])
	if next < 0:
		_xp_label.text = ("%s / level %d (top level) / %d XP" % [name, level, xp]).to_upper()
	else:
		_xp_label.text = ("%s / level %d / %d of %d XP for level %d" % [name, level, xp, next, level + 1]).to_upper()
	for child in _bar_holder.get_children():
		child.queue_free()
	var floor_xp := WeaponUpgrades.thresholds()[level - 1] if level > 0 else 0
	if next > 0:
		_bar_holder.add_child(UiKit.progress(xp - floor_xp, next - floor_xp))
	else:
		_bar_holder.add_child(UiKit.progress(1.0, 1.0))
	for child in _rows.get_children():
		child.queue_free()
	var picks := XpProgress.picks(weapon_id)
	var needs := WeaponUpgrades.thresholds()
	var levels := WeaponUpgrades.tree(weapon_id)
	for i in levels.size():
		var open_level := i < level
		var row := UiKit.panel(UiKit.INNER if open_level else UiKit.PANEL, UiKit.BORDER, 12)
		row.name = "Level%d" % (i + 1)
		_rows.add_child(row)
		var line := UiKit.hbox(row, 12)
		var head := UiKit.vbox(line, 2)
		head.custom_minimum_size = Vector2(150, 0)
		head.add_child(UiKit.heading("Level %d" % (i + 1), 20, UiKit.TEXT if open_level else UiKit.DIM))
		head.add_child(UiKit.mono("%d XP%s" % [needs[i], "" if open_level else " / locked"], UiKit.LIME if open_level else UiKit.DIM, 10))
		for option_index in 2:
			line.add_child(_option_button(i, option_index, levels[i][option_index], open_level, int(picks[i]) == option_index))
	_fit.call_deferred()


func _option_button(level_index: int, option_index: int, option: Dictionary, open_level: bool, picked: bool) -> Button:
	var b := Button.new()
	b.name = "Option%d" % option_index
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(380, 64)
	b.toggle_mode = true
	b.button_pressed = picked
	b.disabled = not open_level
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "%s%s\n%s" % ["✓ " if picked else "", option["name"], WeaponUpgrades.describe(weapon_id, option)]
	b.tooltip_text = "Reach level %d to pick this" % (level_index + 1) if not open_level else ("Picked: press again to take it off" if picked else "Pick this upgrade")
	var fill := UiKit.LIME_SOFT if picked else UiKit.PANEL
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := UiKit.box(fill.lightened(0.06) if state == "hover" else fill, UiKit.LIME if picked else UiKit.BORDER, 12, 4, 2 if picked else 1)
		b.add_theme_stylebox_override(state, box)
	b.add_theme_color_override("font_color", UiKit.LIME if picked else UiKit.TEXT)
	b.add_theme_color_override("font_pressed_color", UiKit.LIME)
	b.add_theme_color_override("font_hover_color", UiKit.TEXT)
	b.add_theme_color_override("font_disabled_color", UiKit.DIM)
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(func() -> void:
		XpProgress.set_pick(weapon_id, level_index, -1 if picked else option_index)
		_refresh.call_deferred())
	return b
