extends SceneTree
## The pilot's key and account: the recovery code, joining a server with a new key, Options >
## Account, and the admin page's inventory backup. Run with:
##   godot --headless --path . --script tests/account_test.gd

const DIR := "user://account_test"

var _checks := 0
var _failures := 0


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: account test timed out")
		quit(1))
	_run()


func _clear() -> void:
	DirAccess.make_dir_recursive_absolute(DIR + "/backups")
	for folder in [DIR, DIR + "/backups"]:
		var dir := DirAccess.open(folder)
		for name in dir.get_files():
			dir.remove(name)
	PlayerKey.path = DIR + "/key.json"
	PlayerKey.reset()
	LockerStore.use_path(DIR + "/locker.json")
	LockerProgress.path = DIR + "/locker_progress.json"
	LockerProgress.reset()
	LoadoutStore.path = DIR + "/loadouts.json"
	LoadoutStore.reset()


func _run() -> void:
	_clear()
	_key()
	_identify()
	await _account()
	_admin()
	print("account_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _key() -> void:
	var key := PlayerKey.key()
	_check(key.length() == 19 and PlayerKey.normalize(key) == key, "a 19-character key is made: %s" % key)
	_check(FileAccess.file_exists(DIR + "/key.json"), "and saved")
	var code := PlayerKey.code()
	_check(RegEx.create_from_string("^AMC(-[0-9A-Z]{4}){5}$").search(code) != null, "the code looks like AMC-XXXX-XXXX-XXXX-XXXX-XXXX: %s" % code)
	_check(PlayerKey.parse(code) == key, "the code gives the key back")
	_check(PlayerKey.parse(code.to_lower().replace("-", " ")) == key, "typed in lower case with spaces")
	var typo := code.substr(0, 6) + ("1" if code[6] != "1" else "2") + code.substr(7)
	_check(PlayerKey.parse(typo) == "", "a mistyped character is caught")
	_check(PlayerKey.parse("hello") == "", "nonsense is not a code")
	_check(PlayerKey.find_code(PlayerKey.file_text()) == code, "the key file holds the code")
	_check(not PlayerKey.backed_up(), "a new key is not backed up yet")
	PlayerKey.reset()
	_check(PlayerKey.key() == key, "the same key after a restart")
	var other := PlayerKey.format(PlayerKey.generate())
	_check(PlayerKey.restore(other) and PlayerKey.code() == other and PlayerKey.backed_up(), "restoring a code from another device")
	_check(not PlayerKey.restore("AMC-0000"), "an invalid code is refused")
	var before := PlayerKey.key()
	var fresh := PlayerKey.make_new()
	_check(fresh != PlayerKey.format(before) and PlayerKey.old_keys()[0] == before and not PlayerKey.backed_up(), "a new key remembers the old one to move its inventory")
	_check(PlayerKey.hash_of(before) != PlayerKey.my_hash() and PlayerKey.hash_of(before) == PlayerKey.hash_of(before) and PlayerKey.my_hash().length() == 64, "keys are stored as SHA-256 hashes")


func _identify() -> void:
	_check(NetSession.label_for("wss://mech.tpcd.xyz/ws") == "mech.tpcd.xyz", "a server is remembered by its name")
	_check(NetSession.label_for("192.168.1.20:19001") == "192.168.1.20" and NetSession.label_for("ws://10.0.0.5:19002") == "10.0.0.5", "without the port")
	var session := NetSession.new()
	var store := LockerStore.shared()
	var old_key := PlayerKey.generate()
	var new_key := PlayerKey.generate()
	store._player(PlayerKey.hash_of(old_key))["scrap"] = 250
	var slot := NetSession.Slot.new()
	slot.pilot_name = "Pilot"
	session._identify(slot, {"key": new_key, "old_keys": [old_key]})
	_check(slot.key_hash == PlayerKey.hash_of(new_key) and store.scrap(slot.key_hash) == 250, "joining with a new key brings the old key's inventory")
	var thief := NetSession.Slot.new()
	session._identify(thief, {"key": old_key})
	_check(thief.key_hash == "", "the replaced code gets nothing on that server")
	var nobody := NetSession.Slot.new()
	session._identify(nobody, {"key": "not a key"})
	_check(nobody.key_hash == "", "a bad key gets nothing")
	session.free()


func _account() -> void:
	var options: Control = load("res://scenes/options_menu.tscn").instantiate()
	root.add_child(options)
	await process_frame
	options._show_tab("Account")
	await process_frame
	var panel: AccountPanel = options.find_child("AccountPanel", true, false)
	_check(panel != null, "Options has an Account tab")
	if panel == null:
		options.queue_free()
		return
	_check(not PlayerKey.code() in panel.shown_text(), "the code is hidden at first")
	(panel.find_child("ShowCode", true, false) as Button).pressed.emit()
	_check(panel.shown_text() == PlayerKey.code(), "Show shows it")
	(panel.find_child("CopyCode", true, false) as Button).pressed.emit()
	_check(PlayerKey.backed_up(), "Copy counts as backing up")
	var edit: LineEdit = panel.find_child("RestoreEdit", true, false)
	edit.text = "AMC-1234"
	(panel.find_child("RestoreCode", true, false) as Button).pressed.emit()
	_check("isn't a valid" in panel.status_text(), "a bad code is refused: %s" % panel.status_text())
	var other := PlayerKey.format(PlayerKey.generate())
	edit.text = other
	(panel.find_child("RestoreCode", true, false) as Button).pressed.emit()
	var confirm: ConfirmationDialog = panel.find_child("AccountConfirm", true, false)
	_check(confirm != null and confirm.visible and "Restore this recovery code" in confirm.dialog_text, "restoring asks first")
	confirm.confirmed.emit()
	_check(PlayerKey.code() == other, "and then uses the code")
	var hash_before := PlayerKey.my_hash()
	LockerStore.shared()._player(hash_before)["scrap"] = 500
	(panel.find_child("MakeNewKey", true, false) as Button).pressed.emit()
	confirm.confirmed.emit()
	_check(PlayerKey.code() != other and LockerStore.shared().scrap(PlayerKey.my_hash()) == 500, "a new key keeps this device's inventory")
	options.queue_free()
	await process_frame


func _admin() -> void:
	var session := NetSession.new()
	var web := WebAdmin.new()
	web.session = session
	web.password = "secret"
	var request := {"method": "POST", "path": "/api/inventory-backup", "query": {}, "headers": {}, "body": ""}
	var refused := web._answer(request, "1.2.3.4").get_string_from_utf8()
	_check(refused.begins_with("HTTP/1.1 403"), "the inventory backup needs the admin password")
	request["headers"] = {"x-admin-password": "secret"}
	var answer := web._answer(request, "1.2.3.4").get_string_from_utf8()
	_check(answer.begins_with("HTTP/1.1 200") and "attachment; filename=\"animalmech-inventory-" in answer and "\"players\"" in answer, "with it, the admin page downloads the inventory file")
	web.free()
	session.free()
