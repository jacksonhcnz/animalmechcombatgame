class_name LoadoutMenu
extends Control
## Manage mechs: pick a mech from the hangar (the card on the left: name, paint, upgrades) and set
## up its loadout with story mode's loadout page (StoryLoadout, online). One loadout a mech, saved by
## LoadoutStore as it changes.

var _mech_pick: OptionButton
var _side: VBoxContainer
var _main: VBoxContainer
var _page: StoryLoadout
var _footer_left: Label
var _footer_right: Label
var _paint: PaintPanel
var _painting: bool = false
var _renaming: bool = false
var _preview: MechPreview
var _card_buttons: Dictionary = {}
## The hangar key picked before, to go back to when "Buy new mech" is chosen in the list.
var _shown_key: String = ""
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
	var locker := UiKit.outline_button("Inventory", func() -> void:
		LaunchConfig.mech_id = _mech_id()
		LockerView.open(get_tree().root).closed.connect(_refresh))
	locker.name = "InventoryButton"
	locker.custom_minimum_size = Vector2(150, 40)
	locker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(locker)
	title_row.add_theme_constant_override("separation", 12)

	var body := UiKit.hbox(column, 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_side(body)
	_main = UiKit.vbox(body, 14)
	_main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main.add_child(UiKit.mono("2. Loadout"))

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
		_page.notice = "Drag a card from the inventory onto a slot, or double-click it."
		_page.refresh())
	change.name = "ChangeLoadout"
	box.add_child(change)
	var row := UiKit.hbox(box, 8)
	var upgrades := UiKit.outline_button("Mech upgrades", func() -> void:
		LaunchConfig.mech_id = _mech_id()
		LockerView.open(get_tree().root, null, false, true).closed.connect(_refresh))
	upgrades.name = "MechUpgradesButton"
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
	var load := LoadoutStore.online_loadout(key)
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
			if LockerProgress.rob_the_bank(edit.text):
				# The cheat pays out and the mech keeps its name.
				_page.notice = "You robbed the bank: 1,000,000 scrap!"
				_page.refresh.call_deferred()
			else:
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
			_preview.show_mech(mech_id, LoadoutStore.online_loadout(key), scheme, {"guns": LockerProgress.fitted(LoadoutStore.online_loadout(key))}))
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
		var levels := LockerProgress.upgrade_levels(key)
		var tuned: Array[String] = []
		for entry: Dictionary in PartUpgrades.tracks():
			if int(levels.get(entry["id"], 0)) > 0:
				tuned.append("%s %d" % [entry["name"], int(levels[entry["id"]])])
		var upgrade_line := UiKit.label("Upgrades: " + (", ".join(tuned) if not tuned.is_empty() else "stock parts"), 13, UiKit.DIM)
		upgrade_line.name = "UpgradeLine"
		upgrade_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		upgrade_line.custom_minimum_size = Vector2(200, 0)
		_side.add_child(upgrade_line)
	# The loadout page, made again for another mech.
	if _page == null or _page.online_key != key:
		if _page != null:
			_main.remove_child(_page)
			_page.queue_free()
		_page = StoryLoadout.new()
		_page.name = "OnlineLoadout"
		_page.online_key = key
		_page.changed.connect(_refresh)
		_main.add_child(_page)
	_footer_left.text = "%s / one loadout, used online and in practice" % LoadoutStore.name_of(key)


## Once there is something in the inventory, asks (once a run) for the key to be backed up until it has been.
func _remind_backup() -> void:
	if _reminded or PlayerKey.backed_up() or not LockerProgress.any_gun():
		return
	_reminded = true
	var ask := ConfirmationDialog.new()
	ask.name = "BackupReminder"
	ask.title = "Save your inventory"
	ask.dialog_text = "Save your inventory to a file so you don't lose it: it's the only way to get it back on a new computer.\n\nYou can also save and load it in Options > Account."
	ask.dialog_autowrap = true
	ask.min_size = Vector2i(520, 0)
	ask.ok_button_text = "Save to file"
	ask.cancel_button_text = "Later"
	ask.confirmed.connect(func() -> void:
		_page.notice = AccountPanel.save_inventory_file()
		_page.refresh())
	add_child(ask)
	ask.popup_centered()
