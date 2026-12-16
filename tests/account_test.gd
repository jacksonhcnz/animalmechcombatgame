extends SceneTree
## The pilot's key, and Options > Account: saving and loading the inventory file. Run with:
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
	LoadoutStore.path = DIR + "/loadouts.json"
	LoadoutStore.reset()


func _run() -> void:
	_clear()
	_key()
	await _account()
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


func _account() -> void:
	LoadoutStore.paint_path = DIR + "/paint.json"
	LoadoutStore.reset()
	var store := LockerStore.shared()
	var me := PlayerKey.my_hash()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var gun := Guns.roll("online", rng)
	store.grant(me, {"guns": [gun], "scrap": 1234})
	store._player(me)["mechs"] = {"lion": 1}
	store.save()
	LoadoutStore.rename("lion", "Goldie")
	var saved := LockerProgress.export_text()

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
	var summary: Label = panel.find_child("InventorySummary", true, false)
	_check(summary != null and "1 guns" in summary.text and "1,234 scrap" in summary.text and "1 extra" in summary.text, "it shows what's in the inventory: %s" % (summary.text if summary else "none"))
	_check(panel.find_child("SaveInventory", true, false) != null and panel.find_child("LoadInventory", true, false) != null, "with Save and Load buttons")

	# A new computer: nothing here, then the file is loaded.
	store._data = {"players": {}, "moved": {}}
	store.save()
	DirAccess.remove_absolute(DIR + "/loadouts.json")
	LoadoutStore.reset()
	_check(LockerProgress.state()["guns"].is_empty(), "an empty inventory to start with")
	var file_path := DIR + "/saved.json"
	var f := FileAccess.open(file_path, FileAccess.WRITE)
	f.store_string(saved)
	f.close()
	panel.load_file(file_path)
	var confirm: ConfirmationDialog = panel.find_child("AccountConfirm", true, false)
	_check(confirm != null and confirm.visible and "replaces" in confirm.dialog_text, "loading asks first")
	confirm.confirmed.emit()
	var state := LockerProgress.state()
	_check(state["guns"].size() == 1 and state["guns"][0]["uid"] == gun["uid"] and int(state["scrap"]) == 1234 and int(state["mechs"].get("lion", 0)) == 1, "the file brings back the guns, scrap and mechs")
	_check(LoadoutStore.name_of("lion") == "Goldie", "and the mechs' loadouts and names")
	_check("loaded" in panel.status_text(), "and says so: %s" % panel.status_text())

	var junk := DIR + "/junk.json"
	f = FileAccess.open(junk, FileAccess.WRITE)
	f.store_string("{\"hello\": 1}")
	f.close()
	panel.load_file(junk)
	_check("isn't an inventory file" in panel.status_text(), "a file that isn't an inventory is refused")
	_check(LockerProgress.import_text(JSON.stringify({"kind": LockerProgress.FILE_KIND, "inventory": {"guns": [{"uid": "x", "base": "nope"}], "scrap": -50, "mechs": {"dragon": 9}}})) == "" and LockerProgress.state()["guns"].is_empty() and int(LockerProgress.state()["scrap"]) == 0 and LockerProgress.state()["mechs"].is_empty(), "made-up guns, scrap and mechs in a file are dropped")
	var before := int(LockerProgress.state()["scrap"])
	_check(LockerProgress.rob_the_bank("  RobABank ") and int(LockerProgress.state()["scrap"]) == before + 1000000, "naming a mech robabank gives 1,000,000 scrap")
	_check(not LockerProgress.rob_the_bank("Goldie") and int(LockerProgress.state()["scrap"]) == before + 1000000, "other names give nothing")
	options.queue_free()
	await process_frame
