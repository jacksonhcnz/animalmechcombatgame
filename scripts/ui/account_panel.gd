class_name AccountPanel
extends VBoxContainer
## Options > Account: the pilot's multiplayer inventory, kept on this PC. Save it to a file to keep
## it safe or take it to another computer, and load one back. These act at once (there is nothing to
## Apply).

const FILE_PREFIX := "AnimalMech-inventory"

var _status: Label
var _backup_label: Label
var _summary: Label
var _confirm: ConfirmationDialog
var _file_dialog: FileDialog


func _ready() -> void:
	add_theme_constant_override("separation", 0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_summary = UiKit.label("", UiKit.BODY_SIZE)
	_summary.name = "InventorySummary"
	_row("Your inventory", "Kept on this PC, and taken to every server you join.", _summary)

	_row("Save inventory", "Saves your guns, scrap, mechs, upgrades, loadouts and paint to a file. Keep it safe, or take it to another computer.", _button("Save to file", _save_file, "SaveInventory"))

	if OS.has_feature("web"):
		_row("Load inventory", "Loading a file isn't possible in a web browser yet. Use the game on a computer.", UiKit.label("", UiKit.SMALL_SIZE))
	else:
		_row("Load inventory", "Replaces the inventory on this PC with one from a file.", _button("Load from file", _open_file, "LoadInventory"))

	UiKit.rule(self)
	_backup_label = UiKit.label("", UiKit.SMALL_SIZE, UiKit.DIM)
	add_child(_backup_label)
	_status = UiKit.label("", UiKit.SMALL_SIZE, UiKit.LIME)
	_status.name = "AccountStatus"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)

	_confirm = ConfirmationDialog.new()
	_confirm.name = "AccountConfirm"
	_confirm.dialog_autowrap = true
	_confirm.min_size = Vector2i(520, 0)
	add_child(_confirm)
	_refresh()


func _hb() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	return h


func _button(text: String, action: Callable, node_name: String) -> Button:
	var b := UiKit.outline_button(text, action)
	b.name = node_name
	b.custom_minimum_size = Vector2(190, UiKit.CONTROL_HEIGHT)
	return b


func _row(title: String, desc: String, control: Control) -> void:
	UiKit.rule(self)
	var row := UiKit.hbox(self, 12)
	row.custom_minimum_size = Vector2(0, 60)
	var text := UiKit.vbox(row, 2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_child(UiKit.label(title, UiKit.BODY_SIZE))
	var help := UiKit.label(desc, UiKit.SMALL_SIZE, UiKit.DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(240, 0)
	text.add_child(help)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)


func _refresh() -> void:
	var state := LockerProgress.state()
	var mechs := 0
	for kind: Variant in state["mechs"]:
		mechs += int(state["mechs"][kind])
	_summary.text = "%d guns and items, %s scrap, %d extra mechs" % [(state["guns"] as Array).size(), LockerStore.thousands(int(state["scrap"])), mechs]
	_backup_label.text = "Saved to a file." if PlayerKey.backed_up() else "Not saved to a file yet: save it so you can't lose your inventory."


func _save_file() -> void:
	_status.text = save_inventory_file()
	_refresh()


## Saves the inventory file: Documents on a computer, a download in a browser. Returns what happened.
static func save_inventory_file() -> String:
	var text := LockerProgress.export_text()
	var file_name := "%s-%s.json" % [FILE_PREFIX, Time.get_date_string_from_system()]
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), file_name, "application/json")
		PlayerKey.mark_backed_up()
		return "Inventory downloaded (%s). Keep it somewhere safe." % file_name
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if folder == "" or not DirAccess.dir_exists_absolute(folder):
		folder = OS.get_user_data_dir()
	var target := folder.path_join(file_name)
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return "Couldn't save the file in %s." % folder
	file.store_string(text)
	file.close()
	PlayerKey.mark_backed_up()
	return "Saved to %s" % target


## Loads an inventory file, after asking: it replaces the one here.
func load_file(chosen: String) -> void:
	var text := FileAccess.get_file_as_string(chosen)
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary or str(parsed.get("kind", "")) != LockerProgress.FILE_KIND:
		_status.text = "That isn't an inventory file."
		return
	var saved := str(parsed.get("saved", "an unknown day"))
	_ask("Load the inventory saved on %s?\n\nIt replaces the inventory, loadouts and paint on this PC. Save the current one first if you want to keep it." % saved, func() -> void:
		var problem := LockerProgress.import_text(text)
		_status.text = problem if problem != "" else "Inventory loaded."
		_refresh())


func _ask(text: String, action: Callable) -> void:
	_confirm.dialog_text = text
	for c in _confirm.confirmed.get_connections():
		_confirm.confirmed.disconnect(c["callable"])
	_confirm.confirmed.connect(action, CONNECT_ONE_SHOT)
	_confirm.popup_centered()


func _open_file() -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.filters = PackedStringArray(["*.json ; Inventory files"])
		_file_dialog.use_native_dialog = true
		_file_dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		_file_dialog.file_selected.connect(load_file)
		add_child(_file_dialog)
	_file_dialog.popup_centered(Vector2i(800, 500))


func status_text() -> String:
	return _status.text
