class_name AccountPanel
extends VBoxContainer
## Options > Account: the pilot's recovery code (PlayerKey), which their weapon XP is kept under.
## Show it, copy it, save it to a file, restore a code from another device, or make a new key if
## the code may have got out. These act at once (there is nothing to Apply).

const FILE_NAME := "AnimalMech-key.txt"

var _code_label: Label
var _show_button: Button
var _status: Label
var _backup_label: Label
var _restore_edit: LineEdit
var _shown := false
var _confirm: ConfirmationDialog
var _file_dialog: FileDialog


func _ready() -> void:
	add_theme_constant_override("separation", 0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var code_box := _hb()
	_code_label = UiKit.mono("", UiKit.TEXT, 15)
	_code_label.name = "CodeLabel"
	_code_label.custom_minimum_size = Vector2(330, 0)
	_code_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	code_box.add_child(_code_label)
	_show_button = _button("Show", _toggle_show, "ShowCode")
	code_box.add_child(_show_button)
	_row("Recovery code", "Your weapon XP is kept under this code. Hidden until you show it.", code_box)

	var backup_box := _hb()
	backup_box.add_child(_button("Copy", _copy, "CopyCode"))
	backup_box.add_child(_button("Save key file", _save_file, "SaveKeyFile"))
	_row("Back up", "Copy the code into a password manager, or save it as a file.", backup_box)

	var restore_box := _hb()
	_restore_edit = LineEdit.new()
	_restore_edit.name = "RestoreEdit"
	_restore_edit.placeholder_text = "AMC-XXXX-XXXX-XXXX-XXXX-XXXX"
	UiKit.style_input(_restore_edit)
	_restore_edit.custom_minimum_size = Vector2(330, 40)
	restore_box.add_child(_restore_edit)
	restore_box.add_child(_button("Restore", _ask_restore, "RestoreCode"))
	if not OS.has_feature("web"):
		restore_box.add_child(_button("Load key file", _open_file, "LoadKeyFile"))
	_row("Restore", "Use a code from another computer or browser: its weapon XP comes here.", restore_box)

	_row("Make new key", "If someone else may have your code: your XP moves to a new code and the old one stops working.", _button("Make new key", _ask_new_key, "MakeNewKey"))

	UiKit.rule(self)
	_backup_label = UiKit.label("", 13, UiKit.DIM)
	add_child(_backup_label)
	_status = UiKit.label("", 13, UiKit.LIME)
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
	b.custom_minimum_size = Vector2(maxf(120.0, text.length() * 10.0 + 30.0), 40)
	return b


func _row(title: String, desc: String, control: Control) -> void:
	UiKit.rule(self)
	var row := UiKit.hbox(self, 12)
	row.custom_minimum_size = Vector2(0, 60)
	var text := UiKit.vbox(row, 2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_child(UiKit.label(title, 15))
	var help := UiKit.label(desc, 12, UiKit.DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(help)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)


func _refresh() -> void:
	_code_label.text = PlayerKey.code() if _shown else "AMC-••••-••••-••••-••••-••••"
	_show_button.text = "Hide" if _shown else "Show"
	_backup_label.text = "Backed up." if PlayerKey.backed_up() else "Not backed up yet: copy the code or save the key file so you can't lose your weapon XP."


func _toggle_show() -> void:
	_shown = not _shown
	_refresh()


func _copy() -> void:
	DisplayServer.clipboard_set(PlayerKey.code())
	PlayerKey.mark_backed_up()
	_status.text = "Code copied. Paste it somewhere safe, such as a password manager."
	_refresh()


func _save_file() -> void:
	_status.text = save_key_file()
	_refresh()


## Saves the key file: Documents on a computer, a download in a browser. Returns what happened.
static func save_key_file() -> String:
	var text := PlayerKey.file_text()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), FILE_NAME, "text/plain")
		PlayerKey.mark_backed_up()
		return "Key file downloaded (%s). Keep it somewhere safe." % FILE_NAME
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if folder == "" or not DirAccess.dir_exists_absolute(folder):
		folder = OS.get_user_data_dir()
	var target := folder.path_join(FILE_NAME)
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return "Could not save the key file in %s. Copy the code instead." % folder
	file.store_string(text)
	file.close()
	PlayerKey.mark_backed_up()
	return "Saved to %s" % target


func _ask_restore() -> void:
	if PlayerKey.parse(_restore_edit.text) == "":
		_status.text = "That isn't a valid recovery code. Check it and try again (it starts AMC-)."
		return
	if PlayerKey.parse(_restore_edit.text) == PlayerKey.key():
		_status.text = "That is already this device's code."
		return
	_ask("Restore this recovery code?\n\nThis device will use the restored code's weapon XP from now on. The XP on this device's current code is not moved: if you want to keep it, save the current code first (%s)." % PlayerKey.code(), _restore)


func _restore() -> void:
	if PlayerKey.restore(_restore_edit.text):
		_restore_edit.text = ""
		_shown = false
		_status.text = "Code restored. Its weapon XP shows the next time you join a server (and here for this device)."
	_refresh()


func _ask_new_key() -> void:
	_ask("Make a new key?\n\nYour weapon XP moves to the new code on each server the next time you join it, and the old code stops working there. Back up the new code afterwards.", func() -> void:
		PlayerKey.make_new()
		XpStore.shared().migrate(PlayerKey.my_hash(), [PlayerKey.hash_of(PlayerKey.old_keys()[0])])
		XpStore.shared().save()
		LockerStore.shared().migrate(PlayerKey.my_hash(), [PlayerKey.hash_of(PlayerKey.old_keys()[0])])
		LockerStore.shared().save()
		_shown = true
		_status.text = "New key made. Back it up now."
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
		_file_dialog.filters = PackedStringArray(["*.txt ; Key files"])
		_file_dialog.use_native_dialog = true
		_file_dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		_file_dialog.file_selected.connect(func(chosen: String) -> void:
			var found := PlayerKey.find_code(FileAccess.get_file_as_string(chosen))
			if found == "":
				_status.text = "No recovery code in that file."
				return
			_restore_edit.text = found
			_ask_restore())
		add_child(_file_dialog)
	_file_dialog.popup_centered(Vector2i(800, 500))


## Tests: the code as shown right now.
func shown_text() -> String:
	return _code_label.text


func status_text() -> String:
	return _status.text
