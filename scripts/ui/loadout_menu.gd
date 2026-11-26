class_name LoadoutMenu
extends Control
## Pick a mech, pick one of its four loadouts (you choose which one to fly before each round), and edit a
## loadout's name and four slots. Saved by LoadoutStore.

var _mech_pick: OptionButton
var _side: VBoxContainer
var _cards: HBoxContainer
var _editor: PanelContainer
var _editor_title: Label
var _editing_index: int = 0
var _footer_left: Label
var _footer_right: Label
var _name_edit: LineEdit
var _pickers: Dictionary = {}
var _weight_label: Label
var _weight_bar_holder: VBoxContainer
var _save_button: Button
var _save_note: Label
var _paint_row: HFlowContainer
## Under each weapon picker: the weapon's level and XP, and its Upgrades button.
var _xp_holders: Dictionary = {}
## The "back up your key" reminder is shown once a run.
static var _reminded := false

## Set when the screen is laid over another scene (the test range): the back link then just closes it.
signal back_requested
var embedded: bool = false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var column := UiKit.page(self)
	UiKit.header(column, true)
	column.add_child(UiKit.link_button(_back_text(), UiKit.DIM, _go_back, true))
	column.add_child(UiKit.mono("01 / Prepare"))
	var title_row := UiKit.hbox(column, 0)
	var title := UiKit.heading("Build your advantage.", 50)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var upgrades := UiKit.outline_button("Weapon upgrades", func() -> void: _open_upgrades(_chosen()["primary"]))
	upgrades.name = "WeaponUpgradesButton"
	upgrades.custom_minimum_size = Vector2(190, 40)
	upgrades.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(upgrades)

	var body := UiKit.hbox(column, 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_side(body)
	var main := UiKit.vbox(body, 14)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var heading_row := UiKit.hbox(main, 0)
	var choose := UiKit.mono("2. Choose loadout")
	choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_row.add_child(choose)
	_cards = UiKit.hbox(main, 14)
	_build_editor(main)

	var footer := UiKit.hbox(column, 0)
	_footer_left = UiKit.mono("", UiKit.DIM, 10)
	_footer_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_footer_left)
	_footer_right = UiKit.mono("", UiKit.LIME, 11)
	footer.add_child(_footer_right)
	# A plain way back in the bottom right corner, as well as the small link at the top.
	var back := UiKit.outline_button(_back_text(), _go_back)
	back.name = "BackButton"
	back.custom_minimum_size = Vector2(200, 0)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(16, 0)
	footer.add_child(gap)
	footer.add_child(back)
	_refresh()
	_remind_backup.call_deferred()


func _back_text() -> String:
	return "Back to range" if embedded else "Main menu"


## Leaves the screen: back to the range when laid over it, otherwise to the main menu.
func _go_back() -> void:
	if embedded:
		back_requested.emit()
	else:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _mech_id() -> String:
	return str(_mech_pick.get_item_metadata(_mech_pick.selected))


func _build_side(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 20)
	panel.custom_minimum_size = Vector2(260, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 10)
	box.add_child(UiKit.mono("1. Select mech"))
	_mech_pick = OptionButton.new()
	for id in GameData.ids("mechs"):
		_mech_pick.add_item(UiKit.mech_name(id))
		_mech_pick.set_item_metadata(_mech_pick.item_count - 1, id)
	_mech_pick.select(maxi(0, GameData.ids("mechs").find(LaunchConfig.mech_id)))
	UiKit.style_input(_mech_pick)
	_mech_pick.item_selected.connect(func(_i: int) -> void:
		LaunchConfig.mech_id = _mech_id()
		_refresh())
	box.add_child(_mech_pick)
	UiKit.rule(box)
	_side = UiKit.vbox(box, 6)
	UiKit.rule(box)
	box.add_child(UiKit.mono("Individual colour", UiKit.DIM, 10))
	var note := UiKit.label("Your colour outside team matches (team matches are red vs blue).", 13, UiKit.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	_paint_row = HFlowContainer.new()
	_paint_row.add_theme_constant_override("h_separation", 6)
	_paint_row.add_theme_constant_override("v_separation", 6)
	box.add_child(_paint_row)
	_build_paint_row()


func _build_paint_row() -> void:
	for child in _paint_row.get_children():
		child.queue_free()
	var current := LoadoutStore.paint()
	var choices: Array[String] = ["" ]
	choices.append_array(LoadoutStore.PAINT_CHOICES)
	for hex in choices:
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(34, 34)
		swatch.tooltip_text = "Mech's own colours" if hex == "" else hex
		swatch.text = "A" if hex == "" else ""
		var chosen := Color.html(hex).to_html(false) == Color.html(current).to_html(false) if hex != "" and current != "" else hex == current
		var fill := Color.html(hex) if hex != "" else UiKit.INNER
		for state in ["normal", "hover", "pressed", "focus"]:
			var box := StyleBoxFlat.new()
			box.bg_color = fill.lightened(0.12) if state == "hover" else fill
			box.set_corner_radius_all(4)
			box.set_border_width_all(3 if chosen else 1)
			box.border_color = UiKit.LIME if chosen else UiKit.BORDER
			swatch.add_theme_stylebox_override(state, box)
		swatch.pressed.connect(func() -> void:
			LoadoutStore.set_paint(hex)
			_build_paint_row())
		_paint_row.add_child(swatch)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(34, 34)
	picker.edit_alpha = false
	picker.color = Color.html(current) if current != "" else Color.WHITE
	picker.tooltip_text = "Custom colour"
	picker.color_changed.connect(func(c: Color) -> void: LoadoutStore.set_paint("#" + c.to_html(false)))
	picker.popup_closed.connect(_build_paint_row)
	_paint_row.add_child(picker)


func _refresh() -> void:
	var mech_id := _mech_id()
	var mech_def := GameData.get_entry("mechs", mech_id)
	var active := LoadoutStore.active_index(mech_id)
	var slots := LoadoutStore.slots(mech_id)

	for child in _side.get_children():
		child.queue_free()
	_side.add_child(UiKit.heading(UiKit.mech_name(mech_id), 30))
	_side.add_child(UiKit.mono("Carrying capacity", UiKit.DIM, 10))
	_side.add_child(UiKit.heading("%.0f" % Points.carry_capacity(mech_def), 64))

	for child in _cards.get_children():
		child.queue_free()
	for i in LoadoutStore.SLOT_COUNT:
		_cards.add_child(_card(mech_id, i, slots[i], i == active))
	_load_editor(active)
	_footer_left.text = "%s / %d loadout slots" % [UiKit.mech_name(mech_id), LoadoutStore.SLOT_COUNT]


## A slot with nothing chosen yet: still the starting weapons under the starting name.
func _is_configured(index: int, slot: Dictionary, selected: bool) -> bool:
	return selected or str(slot["name"]) != "Loadout %d" % (index + 1) or slot["loadout"] != Loadout.default_loadout()


func _card(mech_id: String, index: int, slot: Dictionary, selected: bool) -> Control:
	var configured := _is_configured(index, slot, selected)
	var panel := UiKit.panel(UiKit.LIME_SOFT if selected else UiKit.PANEL, UiKit.LIME if selected else UiKit.BORDER, 18)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(150, 0)
	var box := UiKit.vbox(panel, 8)
	box.add_child(UiKit.heading(str(slot["name"]), 26))
	var detail := UiKit.vbox(box, 2)
	detail.custom_minimum_size = Vector2(0, 40)
	if configured:
		for slot_id in ["primary", "secondary"]:
			detail.add_child(UiKit.label(str(Loadout.item(slot_id, slot["loadout"][slot_id]).get("name", "")), 13, UiKit.DIM))
	else:
		detail.add_child(UiKit.label("Not configured", 13, UiKit.DIM))
	# The whole card is the button: picking it makes it the loadout in use and shows it below.
	var pick := Button.new()
	pick.flat = true
	for state in ["normal", "hover", "pressed", "focus"]:
		pick.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	pick.focus_mode = Control.FOCUS_NONE
	pick.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pick.pressed.connect(func() -> void:
		if not selected:
			LoadoutStore.set_active(mech_id, index)
			_refresh())
	panel.add_child(pick)
	return panel


func _build_editor(parent: Control) -> void:
	_editor = UiKit.panel(UiKit.PANEL, UiKit.BORDER, 22)
	parent.add_child(_editor)
	var box := UiKit.vbox(_editor, 12)
	_editor_title = UiKit.mono("")
	box.add_child(_editor_title)
	var name_row := UiKit.hbox(box, 12)
	var name_label := UiKit.mono("Name", UiKit.DIM, 10)
	name_label.custom_minimum_size = Vector2(90, 0)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.max_length = LoadoutStore.NAME_LENGTH
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.style_input(_name_edit)
	name_row.add_child(_name_edit)
	var grid := UiKit.hbox(box, 12)
	var labels := {"primary": "Primary weapon", "secondary": "Secondary weapon", "equipment": "Equipment", "perk": "Perk"}
	for slot in Loadout.SLOTS:
		var col := UiKit.vbox(grid, 6)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UiKit.mono(labels[slot], UiKit.DIM, 10))
		var pick := OptionButton.new()
		UiKit.style_input(pick)
		pick.item_selected.connect(func(_i: int) -> void:
			_sync_two_slot(slot)
			_update_weight())
		col.add_child(pick)
		_pickers[slot] = pick
		_xp_holders[slot] = UiKit.vbox(col, 4)
	_weight_label = UiKit.mono("", UiKit.TEXT, 12)
	box.add_child(_weight_label)
	_weight_bar_holder = UiKit.vbox(box, 0)
	var buttons := UiKit.hbox(box, 12)
	_save_button = UiKit.primary_button("Save", _on_save)
	_save_button.custom_minimum_size = Vector2(200, 44)
	buttons.add_child(_save_button)
	_save_note = UiKit.label("Edits are kept once you press Save.", 14, UiKit.DIM)
	_save_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buttons.add_child(_save_note)


## Fills a picker with what this mech may carry (some weapons and gear are for one mech only).
func _fill_picker(slot: String) -> void:
	var pick: OptionButton = _pickers[slot]
	pick.clear()
	for id in Loadout.options(slot, _mech_id()):
		pick.add_item(str(Loadout.item(slot, id).get("name", id)))
		pick.set_item_metadata(pick.item_count - 1, id)


func _load_editor(index: int) -> void:
	_editing_index = index
	for s in Loadout.SLOTS:
		_fill_picker(s)
	var slot: Dictionary = LoadoutStore.slots(_mech_id())[index]
	_editor_title.text = ("%s / Equipment" % slot["name"]).to_upper()
	_name_edit.text = str(slot["name"])
	for s in Loadout.SLOTS:
		var pick: OptionButton = _pickers[s]
		pick.select(maxi(0, Loadout.options(s, _mech_id()).find(slot["loadout"][s])))
	_update_weight()


## A two-slot weapon (the ion cannon) takes both weapon slots: picking it in one fills the other,
## and picking something else in one slot lets the other go back to its default.
func _sync_two_slot(changed: String) -> void:
	if changed != "primary" and changed != "secondary":
		return
	var other := "secondary" if changed == "primary" else "primary"
	var chosen: String = _pickers[changed].get_item_metadata(_pickers[changed].selected)
	var other_pick: OptionButton = _pickers[other]
	var other_id: String = other_pick.get_item_metadata(other_pick.selected)
	if Loadout.is_two_slot(chosen):
		other_pick.select(maxi(0, Loadout.options(other, _mech_id()).find(chosen)))
	elif Loadout.is_two_slot(other_id):
		other_pick.select(maxi(0, Loadout.options(other, _mech_id()).find(Loadout.DEFAULT[other])))


func _chosen() -> Dictionary:
	var choice := {}
	for s in Loadout.SLOTS:
		var pick: OptionButton = _pickers[s]
		choice[s] = pick.get_item_metadata(pick.selected)
	return choice


## Shows the weight against the mech's carry capacity and blocks saving a loadout it cannot carry.
func _update_weight() -> void:
	var mech_def := GameData.get_entry("mechs", _mech_id())
	var used := Loadout.weight(mech_def, _chosen())
	var capacity := Points.carry_capacity(mech_def)
	var ok := used <= capacity
	_weight_label.text = ("Carrying %.0f / %.0f%s" % [used, capacity, "" if ok else "   -   too heavy for this mech"]).to_upper()
	_weight_label.add_theme_color_override("font_color", UiKit.TEXT if ok else Color("ff7a5c"))
	for child in _weight_bar_holder.get_children():
		child.queue_free()
	_weight_bar_holder.add_child(UiKit.progress(used, capacity))
	_save_button.disabled = not ok
	_save_note.text = "Edits are kept once you press Save."
	_update_xp()


## The weapon in a picker's column that earns XP: the gun itself, or the gun a piece of equipment
## carries (the raptor's sniper rifle). "" for none.
func _xp_weapon(slot: String) -> String:
	var id := str(_chosen()[slot])
	if slot == "equipment":
		id = Loadout.equipment_weapon(id)
	return id if WeaponUpgrades.has_tree(id) else ""


## Shows each weapon's level and XP (where it was earned most recently) with its Upgrades button.
func _update_xp() -> void:
	var source := XpProgress.sources()[0]
	for slot in _xp_holders:
		var holder: VBoxContainer = _xp_holders[slot]
		for child in holder.get_children():
			child.queue_free()
		var weapon := _xp_weapon(slot)
		if weapon == "" or (slot == "secondary" and Loadout.is_two_slot(weapon)):
			continue
		var xp := XpProgress.xp(source, weapon)
		var level := WeaponUpgrades.level_for(xp)
		var next := WeaponUpgrades.next_threshold(xp)
		var line := UiKit.mono(("Lv %d  /  %d%s XP" % [level, xp, " / %d" % next if next > 0 else " (top)"]).to_upper(), UiKit.LIME if level > 0 else UiKit.DIM, 10)
		line.name = "XpLine"
		line.tooltip_text = "Weapon XP on %s" % source
		line.mouse_filter = Control.MOUSE_FILTER_PASS
		holder.add_child(line)
		var floor_xp := WeaponUpgrades.thresholds()[level - 1] if level > 0 else 0
		holder.add_child(UiKit.progress(xp - floor_xp, next - floor_xp) if next > 0 else UiKit.progress(1.0, 1.0))
		var picked := XpProgress.picks(weapon).filter(func(p: int) -> bool: return p >= 0).size()
		var button := UiKit.link_button("Upgrades (%d picked)" % picked if picked > 0 else "Upgrades", UiKit.LIME, func() -> void: _open_upgrades(weapon), true)
		button.name = "UpgradesButton"
		holder.add_child(button)


func _open_upgrades(weapon: String) -> void:
	if not WeaponUpgrades.has_tree(weapon):
		weapon = WeaponUpgrades.weapon_ids()[0]
	var panel := UpgradesPanel.open(get_tree().root, weapon, XpProgress.sources()[0])
	panel.closed.connect(_update_xp)


## Once a weapon has a level, asks (once a run) for the key to be backed up until it has been.
func _remind_backup() -> void:
	if _reminded or PlayerKey.backed_up() or not XpProgress.any_level():
		return
	_reminded = true
	var ask := ConfirmationDialog.new()
	ask.name = "BackupReminder"
	ask.title = "Back up your key"
	ask.dialog_text = "Your guns have earned weapon levels. Back up your key so you don't lose your weapon XP: it is the only way to get it back on a new computer or browser.\n\nYou can also copy the code in Options > Account."
	ask.dialog_autowrap = true
	ask.min_size = Vector2i(520, 0)
	ask.ok_button_text = "Save key file"
	ask.cancel_button_text = "Later"
	ask.confirmed.connect(func() -> void: _save_note.text = AccountPanel.save_key_file())
	add_child(ask)
	ask.popup_centered()


func _on_save() -> void:
	LoadoutStore.save_slot(_mech_id(), _editing_index, _name_edit.text, _chosen())
	_refresh()
	_save_note.text = "Saved."

