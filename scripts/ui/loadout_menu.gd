class_name LoadoutMenu
extends Control
## Pick a mech and edit its loadout's four slots: one loadout a mech. Saved by LoadoutStore.

var _mech_pick: OptionButton
var _side: VBoxContainer
var _editor: PanelContainer
var _editor_title: Label
var _editing_index: int = 0
var _footer_left: Label
var _footer_right: Label
var _pickers: Dictionary = {}
var _weight_label: Label
var _weight_bar_holder: VBoxContainer
var _save_button: Button
var _save_note: Label
var _paint: PaintPanel
var _painting: bool = false
var _renaming: bool = false
var _preview: MechPreview
var _card_buttons: Dictionary = {}
## The hangar key picked before, to go back to when "Buy new mech" is chosen in the list.
var _shown_key: String = ""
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
	UiKit.header(column)
	column.add_child(UiKit.link_button(_back_text(), UiKit.DIM, _go_back, true))
	column.add_child(UiKit.mono("01 / Prepare"))
	var title_row := UiKit.hbox(column, 0)
	var title := UiKit.heading("Build your advantage.", 50)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var locker := UiKit.outline_button("Gun locker", func() -> void:
		LaunchConfig.mech_id = _mech_id()
		LockerView.open(get_tree().root).closed.connect(_refresh))
	locker.name = "GunLockerButton"
	locker.custom_minimum_size = Vector2(150, 40)
	locker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(locker)
	title_row.add_theme_constant_override("separation", 12)

	var body := UiKit.hbox(column, 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_side(body)
	var main := UiKit.vbox(body, 14)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(UiKit.mono("2. Loadout"))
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


## The hangar key of the mech being looked at ("lion", or "lion#2" for a second one).
func _key() -> String:
	return str(_mech_pick.get_item_metadata(_mech_pick.selected))


## Its kind ("lion").
func _mech_id() -> String:
	return LoadoutStore.kind_of(_key())


## Your mech, down the left: pick one from the hangar, see it, name it, paint it.
func _build_side(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	panel.name = "MechPanel"
	panel.custom_minimum_size = Vector2(320, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 6)
	box.add_child(UiKit.mono("1. Select mech"))
	_mech_pick = OptionButton.new()
	_mech_pick.name = "MechPick"
	_mech_pick.clip_text = true
	UiKit.style_input(_mech_pick)
	_mech_pick.item_selected.connect(func(i: int) -> void:
		if str(_mech_pick.get_item_metadata(i)) == "":
			# The last line buys another mech: the list goes back to the one shown.
			_fill_mech_pick(_shown_key)
			_open_buy()
			return
		LoadoutStore.select(_key())
		LaunchConfig.mech_id = _mech_id()
		_painting = false
		_renaming = false
		_refresh())
	box.add_child(_mech_pick)
	_fill_mech_pick(LoadoutStore.selected(LaunchConfig.mech_id))
	UiKit.rule(box)
	box.add_child(UiKit.mono("Your mech", UiKit.DIM, 11))
	_side = UiKit.vbox(box, 6)
	_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var change := UiKit.primary_button("Change loadout", func() -> void:
		_painting = false
		_refresh()
		(_pickers["primary"] as OptionButton).grab_focus()
		(_pickers["primary"] as OptionButton).show_popup())
	change.name = "ChangeLoadout"
	box.add_child(change)
	var row := UiKit.hbox(box, 8)
	var upgrades := UiKit.outline_button("Weapon upgrades", func() -> void: _open_upgrades(_chosen()["primary"]))
	upgrades.name = "WeaponUpgradesButton"
	upgrades.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(upgrades)
	var paint := UiKit.outline_button("Paint", func() -> void:
		_painting = not _painting
		_refresh())
	paint.name = "OpenPaint"
	paint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(paint)
	_card_buttons["paint"] = paint


## The gun locker's Mechs tab, where more mechs are bought with scrap.
func _open_buy() -> void:
	LockerView.open(get_tree().root, null, true).closed.connect(func() -> void:
		_fill_mech_pick(_key())
		_refresh())


## Lists the hangar in the mech picker, with `key` picked, and last a line to buy another.
func _fill_mech_pick(key: String) -> void:
	_shown_key = key
	_mech_pick.clear()
	for owned in LoadoutStore.owned():
		var label := LoadoutStore.name_of(owned)
		if LoadoutStore.named(owned):
			label += "  /  " + UiKit.mech_name(LoadoutStore.kind_of(owned))
		_mech_pick.add_item(label)
		_mech_pick.set_item_metadata(_mech_pick.item_count - 1, owned)
		if owned == key:
			_mech_pick.select(_mech_pick.item_count - 1)
	_mech_pick.add_separator()
	_mech_pick.add_item("+ Buy new mech (%s scrap)" % LockerStore.thousands(LockerStore.mech_price()))
	_mech_pick.set_item_metadata(_mech_pick.item_count - 1, "")


func _refresh() -> void:
	var key := _key()
	_shown_key = key
	var mech_id := _mech_id()
	var mech_def := GameData.get_entry("mechs", mech_id)
	var load := LoadoutStore.active_loadout(key)
	for child in _side.get_children():
		_side.remove_child(child)
		child.queue_free()
	# The name, or a box to type a new one in.
	var name_row := UiKit.hbox(_side, 8)
	if _renaming:
		var edit := LineEdit.new()
		edit.name = "MechName"
		edit.text = LoadoutStore.name_of(key)
		edit.max_length = LoadoutStore.NAME_LENGTH
		edit.placeholder_text = UiKit.mech_name(mech_id)
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiKit.style_input(edit)
		var done := func(_text: String = "") -> void:
			if not _renaming:
				return
			_renaming = false
			LoadoutStore.rename(key, edit.text)
			_fill_mech_pick(key)
			_refresh.call_deferred()
		edit.text_submitted.connect(done)
		edit.focus_exited.connect(done)
		name_row.add_child(edit)
		edit.call_deferred("grab_focus")
		edit.call_deferred("select_all")
	else:
		var title := UiKit.heading(LoadoutStore.name_of(key), 26)
		title.name = "MechTitle"
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.clip_text = true
		title.custom_minimum_size = Vector2(80, 0)
		name_row.add_child(title)
		var rename := UiKit.link_button("Rename", UiKit.LIME, func() -> void:
			_renaming = true
			_refresh(), true)
		rename.name = "RenameMech"
		rename.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(rename)
	if LoadoutStore.named(key) or key != mech_id:
		_side.add_child(UiKit.label("%s Mk I" % UiKit.mech_name(mech_id), 13, UiKit.DIM))
	_preview = MechPreview.new()
	_preview.name = "MechPreview"
	_preview.distance = 1.45 if mech_id == "pterodactyl" else 1.1  # the panel is narrow: room for a flyer's wings
	_preview.custom_minimum_size = Vector2(0, 150)
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side.add_child(_preview)
	_preview.show_mech(mech_id, load, LoadoutStore.paint(key), {"guns": LockerProgress.fitted(load)})
	(_card_buttons["paint"] as Button).text = "Done painting" if _painting else "Paint"
	if _painting:
		var note := UiKit.label("Your colours for this mech, everywhere it plays. Teams aren't painted: teammates are marked over their mechs.", 13, UiKit.DIM)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size = Vector2(200, 0)
		_side.add_child(note)
		_paint = PaintPanel.new(key, true)
		_paint.name = "PaintPanel"
		_paint.changed.connect(func(scheme: String) -> void:
			_preview.show_mech(mech_id, LoadoutStore.active_loadout(key), scheme, {"guns": LockerProgress.fitted(LoadoutStore.active_loadout(key))}))
		_side.add_child(_paint)
	else:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 8)
		_side.add_child(grid)
		var fitted := LockerProgress.fitted(load)
		for slot in Loadout.SLOTS:
			grid.add_child(UiKit.mono(slot.capitalize(), UiKit.DIM, 10))
			var g: Dictionary = fitted.get(slot, {})
			var item := UiKit.label(LockerProgress.gun_label(load, slot), 14, Guns.rarity_color(g) if not g.is_empty() else UiKit.TEXT)
			item.name = "Fitted_" + slot
			item.clip_text = true
			item.custom_minimum_size = Vector2(120, 0)
			item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(item)
		for mount: Dictionary in mech_def.get("mounts", []):
			var weapon := GameData.get_entry("weapons", str(mount["weapon"]))
			if str(weapon.get("slot", "")) not in ["primary", "secondary"]:
				_side.add_child(UiKit.label("Built in: %s" % weapon.get("name", mount["weapon"]), 13, UiKit.DIM))
				break
		var weight := UiKit.label("Weight %d of %d" % [roundi(Loadout.weight(mech_def, load)), roundi(Points.carry_capacity(mech_def))], 13, UiKit.DIM)
		weight.name = "WeightLine"
		_side.add_child(weight)
	_load_editor(0)
	_footer_left.text = "%s / one loadout, used online and in practice" % LoadoutStore.name_of(key)


func _build_editor(parent: Control) -> void:
	_editor = UiKit.panel(UiKit.PANEL, UiKit.BORDER, 22)
	parent.add_child(_editor)
	var box := UiKit.vbox(_editor, 12)
	_editor_title = UiKit.mono("")
	box.add_child(_editor_title)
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
			_one_of_each(slot)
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
	var gun_slot := slot == "primary" or slot == "secondary"
	# Then the guns (or equipment or perks) in the pilot's online lockers, in their rarity's colour.
	var listed := {}
	for source in LockerProgress.sources():
		for g: Dictionary in LockerProgress.state(source)["guns"]:
			if listed.has(g["uid"]):
				continue
			if Gear.is_gear(g) != (not gun_slot) or (not gun_slot and (g["type"] != slot or not Loadout.options(slot, _mech_id()).has(str(g["base"])))):
				continue
			if listed.is_empty():
				pick.add_separator("Your locker (online)")
			listed[g["uid"]] = true
			pick.add_icon_item(_swatch(Guns.rarity_color(g)), "%s  (%s)" % [Guns.gun_name(g), Guns.type(str(g["type"]))["name"]])
			pick.set_item_metadata(pick.item_count - 1, {"id": Guns.online_carrier(g), "uid": str(g["uid"])})


static func _swatch(colour: Color) -> Texture2D:
	var image := Image.create_empty(10, 10, false, Image.FORMAT_RGBA8)
	image.fill(colour)
	return ImageTexture.create_from_image(image)


## The weapon or gear id picked in a slot, and the uid of the locker gun ("" for a standard one).
func _picked_id(slot: String) -> String:
	var data: Variant = _pickers[slot].get_item_metadata(_pickers[slot].selected)
	return str(data["id"]) if data is Dictionary else str(data)


func _picked_uid(slot: String) -> String:
	var data: Variant = _pickers[slot].get_item_metadata(_pickers[slot].selected)
	return str(data["uid"]) if data is Dictionary else ""


## There's only one of each locker gun: picking it in a second slot takes it out of the first.
func _one_of_each(changed: String) -> void:
	if changed != "primary" and changed != "secondary":
		return
	var other := "secondary" if changed == "primary" else "primary"
	if _picked_uid(changed) != "" and _picked_uid(changed) == _picked_uid(other):
		_pickers[other].select(maxi(0, Loadout.options(other, _mech_id()).find(_picked_id(other))))


func _load_editor(index: int) -> void:
	_editing_index = index
	for s in Loadout.SLOTS:
		_fill_picker(s)
	var slot: Dictionary = LoadoutStore.slots(_key())[index]
	_editor_title.text = ("%s / Loadout" % LoadoutStore.name_of(_key())).to_upper()
	for s in Loadout.SLOTS:
		var pick: OptionButton = _pickers[s]
		pick.select(maxi(0, Loadout.options(s, _mech_id()).find(slot["loadout"][s])))
		var uid := str((slot["loadout"].get("guns", {}) as Dictionary).get(s, ""))
		for i in (pick.item_count if uid != "" else 0):
			var data: Variant = pick.get_item_metadata(i)
			if data is Dictionary and data["uid"] == uid:
				pick.select(i)
	_update_weight()


## A two-slot weapon (the ion cannon) takes both weapon slots: picking it in one fills the other,
## and picking something else in one slot lets the other go back to its default.
func _sync_two_slot(changed: String) -> void:
	if changed != "primary" and changed != "secondary":
		return
	var other := "secondary" if changed == "primary" else "primary"
	var chosen := _picked_id(changed)
	var other_pick: OptionButton = _pickers[other]
	var other_id := _picked_id(other)
	if Loadout.is_two_slot(chosen):
		other_pick.select(maxi(0, Loadout.options(other, _mech_id()).find(chosen)))
	elif Loadout.is_two_slot(other_id):
		other_pick.select(maxi(0, Loadout.options(other, _mech_id()).find(Loadout.DEFAULT[other])))


func _chosen() -> Dictionary:
	var choice := {}
	var uids := {}
	for s in Loadout.SLOTS:
		choice[s] = _picked_id(s)
		if _picked_uid(s) != "":
			uids[s] = _picked_uid(s)
	if not uids.is_empty():
		choice["guns"] = uids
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
		child.get_parent().remove_child(child)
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
			child.get_parent().remove_child(child)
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
	if _reminded or PlayerKey.backed_up() or not (XpProgress.any_level() or LockerProgress.any_gun()):
		return
	_reminded = true
	var ask := ConfirmationDialog.new()
	ask.name = "BackupReminder"
	ask.title = "Back up your key"
	ask.dialog_text = "Back up your key so you don't lose your weapon XP and the guns in your locker: it is the only way to get them back on a new computer or browser.\n\nYou can also copy the code in Options > Account."
	ask.dialog_autowrap = true
	ask.min_size = Vector2i(520, 0)
	ask.ok_button_text = "Save key file"
	ask.cancel_button_text = "Later"
	ask.confirmed.connect(func() -> void: _save_note.text = AccountPanel.save_key_file())
	add_child(ask)
	ask.popup_centered()


func _on_save() -> void:
	LoadoutStore.save_slot(_key(), 0, "Loadout", _chosen())
	_refresh()
	_save_note.text = "Saved."

