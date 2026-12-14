extends SceneTree
## Weapon XP and upgrades, and the pilot's key: the upgrade data, the recovery code, the XP store
## and its backups, XP for kills and assists in a match, the server keeping upgrades to the levels
## earned, and the Manage mechs, Options > Account, data tables and admin page parts. Run with:
##   godot --headless --path . --script tests/weapon_xp_test.gd

const DIR := "user://weapon_xp_test"

var _checks := 0
var _failures := 0


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	OldWeapons.use()
	create_timer(240.0).timeout.connect(func() -> void:
		printerr("FAIL: weapon XP test timed out")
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
	XpProgress.path = DIR + "/progress.json"
	XpProgress.reset()
	XpStore.use_path(DIR + "/xp.json")
	LoadoutStore.path = DIR + "/loadouts.json"
	LoadoutStore.reset()


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	_clear()
	_data()
	_key()
	_store()
	_loadout()
	await _match()
	_identify()
	await _manage_mechs()
	await _account()
	_admin()
	print("weapon_xp_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _data() -> void:
	_check(GameData.validate_all().is_empty(), "the game data is valid: %s" % [GameData.validate_all()])
	_check(WeaponUpgrades.thresholds() == [300, 800, 1600, 2800, 4500], "five levels at 300, 800, 1600, 2800 and 4500 XP")
	_check(WeaponUpgrades.level_for(0) == 0 and WeaponUpgrades.level_for(299) == 0 and WeaponUpgrades.level_for(300) == 1 and WeaponUpgrades.level_for(4500) == 5, "levels from XP")
	_check(WeaponUpgrades.next_threshold(950) == 1600 and WeaponUpgrades.next_threshold(5000) == -1, "the next level's XP")
	for id in GameData.ids("weapons"):
		var w := GameData.get_entry("weapons", id)
		if w.get("kind", "") == "ranged":
			_check(WeaponUpgrades.tree(id).size() == 5, "%s has five upgrade levels" % id)
		else:
			_check(not WeaponUpgrades.has_tree(id), "%s (melee) earns no XP" % id)
	_check(WeaponUpgrades.weapon_ids().size() == 27, "27 guns, the test ones included, have upgrades (%d)" % WeaponUpgrades.weapon_ids().size())
	var base := GameData.get_entry("weapons", "autocannon")
	var up := WeaponUpgrades.apply(base, [0, 0, 0, 0, 1])
	_check(int(up["magazine"]) == 70 and is_equal_approx(float(up["spread_deg"]), 0.3) and is_equal_approx(float(up["projectile"]["speed"]), 312.0) and int(up["ammo"]) == 440 and is_equal_approx(float(up["reload_time"]), 3.0),
		"autocannon upgrades: clip 70, spread 0.3, speed 312, ammo 440, reload 3 (%s)" % [[up["magazine"], up["spread_deg"], up["projectile"]["speed"], up["ammo"], up["reload_time"]]])
	_check(int(base["magazine"]) == 40 and float(base["projectile"]["speed"]) == 260.0, "the weapon's own data is not changed")
	var slugs := WeaponUpgrades.apply(GameData.get_entry("weapons", "shotgun"), [-1, -1, 0])
	_check(int(slugs["pellets"]) == 1 and float(slugs["damage"]) > 50.0, "slugs: one heavy pellet")
	var seeker := WeaponUpgrades.apply(GameData.get_entry("weapons", "lockon_rockets"), [0])
	_check(is_equal_approx(float(seeker["guidance"]["lock_time"]), 0.96), "a fast seeker locks in 0.96 s")
	_check(WeaponUpgrades.clamp_picks("autocannon", [0, 1, 0, 1, 0], 2) == [0, 1, -1, -1, -1], "picks above the level reached are dropped")
	_check(WeaponUpgrades.clamp_picks("autocannon", [7, "x"]) == [-1, -1, -1, -1, -1], "nonsense picks are dropped")
	_check(WeaponUpgrades.describe("autocannon", WeaponUpgrades.tree("autocannon")[0][0]) == "Clip 40 → 50", "an upgrade in words: %s" % WeaponUpgrades.describe("autocannon", WeaponUpgrades.tree("autocannon")[0][0]))
	_check(WeaponUpgrades.describe("autocannon", WeaponUpgrades.tree("autocannon")[0][1]) == "Reload 2.5 s → 2 s", "reload in words")
	var rows := DataTables.upgrade_rows()
	_check(rows.size() == 135 and rows[0].size() == DataTables.UPGRADE_COLUMNS.size(), "the data tables' Upgrades tab: a row for each weapon level (%d)" % rows.size())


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
	_check(fresh != PlayerKey.format(before) and PlayerKey.old_keys()[0] == before and not PlayerKey.backed_up(), "a new key remembers the old one to move its XP")
	_check(PlayerKey.hash_of(before) != PlayerKey.my_hash() and PlayerKey.hash_of(before) == PlayerKey.hash_of(before) and PlayerKey.my_hash().length() == 64, "keys are stored as SHA-256 hashes")


func _store() -> void:
	var store := XpStore.shared()
	var a := PlayerKey.hash_of(PlayerKey.generate())
	var b := PlayerKey.hash_of(PlayerKey.generate())
	var result := store.add(a, "autocannon", 250, "Ann")
	_check(result["xp"] == 250 and result["level"] == 0 and not result["levelled_up"], "250 XP is not a level yet")
	result = store.add(a, "autocannon", 100)
	_check(result["xp"] == 350 and result["level"] == 1 and result["levelled_up"], "350 XP reaches level 1")
	store.add(b, "shotgun", 900)
	_check(store.save(), "the store saves")
	_check(FileAccess.file_exists(DIR + "/backups/xp-%s.json" % Time.get_date_string_from_system()), "with today's backup copy")
	var old_copy := FileAccess.open(DIR + "/backups/xp-2020-01-01.json", FileAccess.WRITE)
	old_copy.store_string("{}")
	old_copy.close()
	DirAccess.remove_absolute(DIR + "/backups/xp-%s.json" % Time.get_date_string_from_system())
	store.save()
	_check(not FileAccess.file_exists(DIR + "/backups/xp-2020-01-01.json"), "backups older than 14 days are deleted")
	var raw := FileAccess.get_file_as_string(DIR + "/xp.json")
	_check(not PlayerKey.key() in raw and a in raw, "the file has hashes, not keys")
	var again := XpStore.new(DIR + "/xp.json")
	_check(again.xp(a, "autocannon") == 350 and again.xp(b, "shotgun") == 900, "the XP is read back")
	_check(again.migrate(b, [a]) and again.xp(b, "autocannon") == 350 and again.xp(b, "shotgun") == 900, "an old key's XP moves to the new key")
	_check(again.retired(a) and again.weapons(a).is_empty(), "and the old key stops working")
	_check(not again.add(a, "autocannon", 100)["levelled_up"] and again.weapons(a).is_empty(), "a replaced key earns nothing")
	_check("players" in store.export_text(), "the store exports as JSON for the admin page")


func _loadout() -> void:
	var mech_def := GameData.get_entry("mechs", "lion")
	var choice := {"primary": "autocannon", "secondary": "rocket_pod", "upgrades": {"autocannon": [0, -1, -1, 0, -1], "claw_strike": [0]}}
	var applied := Loadout.apply(mech_def, choice)
	_check(applied["loadout"].get("upgrades", {}).keys() == ["autocannon"], "the loadout keeps upgrades for guns only")
	var mech := Mech.create("lion", Ruleset.load_id("standard"), choice)
	var cannon: WeaponState = null
	for weapon in mech.weapons:
		if weapon.def.get("id", "") == "autocannon":
			cannon = weapon
	_check(cannon != null and cannon.magazine() == 50 and cannon.loaded == 50, "an upgraded autocannon has a 50-round clip")
	var plain := Mech.create("lion", Ruleset.load_id("standard"), {"primary": "autocannon"})
	var plain_ammo := 0
	for weapon in plain.weapons:
		if weapon.def.get("id", "") == "autocannon":
			plain_ammo = weapon.ammo
	_check(cannon != null and cannon.ammo > plain_ammo, "and the extra clip adds ammo (%d over %d)" % [cannon.ammo if cannon else 0, plain_ammo])
	mech.free()
	plain.free()


## A practice match: XP for a kill and an assist on a computer pilot, the server keeping upgrades to
## the levels reached, and the HUD showing it.
func _match() -> void:
	XpProgress.set_pick("autocannon", 0, 0)
	XpProgress.set_pick("autocannon", 1, 0)
	XpProgress.set_pick("autocannon", 2, 1)
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 1
	LaunchConfig.bot_level = "easy"
	LaunchConfig.mech_id = "lion"
	LaunchConfig.player_name = "Tester"
	LaunchConfig.loadout = {"primary": "autocannon", "secondary": "rocket_pod"}
	LaunchConfig.map = ""
	var scene := MatchScene.new()
	root.add_child(scene)
	await _frames(10)
	var session: NetSession = scene.session
	var me: NetSession.Slot = session._slots[1]
	_check(me.key_hash == PlayerKey.my_hash(), "the player's XP is filed under their key")
	_check(not me.loadout.has("upgrades"), "with no XP yet, no upgrades are used")
	XpStore.shared().add(me.key_hash, "autocannon", 900)
	session.choose("lion", {"primary": "autocannon", "secondary": "rocket_pod"})
	_check(me.loadout.get("upgrades", {}).get("autocannon", []) == [0, 0, -1, -1, -1], "at level 2 the first two picks are used, not the third (%s)" % [me.loadout.get("upgrades", {})])
	session.upgrades_enabled = false
	session.choose("lion", {"primary": "autocannon", "secondary": "rocket_pod"})
	_check(not me.loadout.has("upgrades"), "a server with upgrades off uses none")
	session.upgrades_enabled = true
	session.choose("lion", {"primary": "autocannon", "secondary": "rocket_pod"})
	for i in 30:
		await physics_frame
		if me.mech != null:
			break
	session._set_phase(NetSession.Phase.ACTIVE)
	await _frames(2)
	var bot: NetSession.Slot = null
	for slot: NetSession.Slot in session._slots.values():
		if slot.pilot != null:
			bot = slot
	_check(bot != null and bot.mech != null and me.mech != null, "both mechs are in the match")
	if bot == null or bot.mech == null or me.mech == null:
		scene.queue_free()
		return
	var cannon_xp := XpStore.shared().xp(me.key_hash, "autocannon")
	var pod_xp := XpStore.shared().xp(me.key_hash, "rocket_pod")
	bot.mech.take_hit("torso", 60.0, me.mech, "rocket_pod")
	for i in 40:
		if bot.mech.is_dead():
			break
		bot.mech.take_hit("torso", 25.0, me.mech, "autocannon")
	_check(bot.mech.is_dead(), "the bot is destroyed")
	_check(XpStore.shared().xp(me.key_hash, "autocannon") == cannon_xp + 50, "the killing weapon earns half of 100 XP for a computer pilot (%d)" % (XpStore.shared().xp(me.key_hash, "autocannon") - cannon_xp))
	_check(XpStore.shared().xp(me.key_hash, "rocket_pod") == pod_xp + 20, "the rocket pod, with over a fifth of the damage, earns an assist of 20 (%d)" % (XpStore.shared().xp(me.key_hash, "rocket_pod") - pod_xp))
	_check(session.xp_events.size() == 2, "the player is told about both (%s)" % [session.xp_events])
	var lines: Array[String] = session.hud.xp_lines()
	_check(lines.has("+50 XP  Autocannon") and lines.has("+20 XP  Rocket Pod  (assist)"), "the HUD shows the XP: %s" % [lines])
	_check(XpStore.new(DIR + "/xp.json").xp(me.key_hash, "autocannon") == cannon_xp + 50, "and it is saved")
	_check(XpProgress.xp(XpProgress.THIS_DEVICE, "autocannon") == cannon_xp + 50, "Manage mechs sees this device's XP")
	# A level-up shows the banner (with the backup reminder while the key is not backed up).
	XpStore.shared().add(me.key_hash, "rocket_pod", 260 - XpStore.shared().xp(me.key_hash, "rocket_pod"))
	session._spawn_mech(bot, bot.spawn_index)
	session._set_phase(NetSession.Phase.ACTIVE)
	await _frames(2)
	for i in 60:
		if bot.mech.is_dead():
			break
		bot.mech.take_hit("torso", 25.0, me.mech, "rocket_pod")
	_check(session.hud.level_text().begins_with("Rocket Pod reached level 1") and "Back up your key" in session.hud.level_text(), "a level-up banner: %s" % session.hud.level_text())
	scene.queue_free()
	await _frames(3)


func _identify() -> void:
	_check(NetSession.label_for("wss://mech.tpcd.xyz/ws") == "mech.tpcd.xyz", "a server is remembered by its name")
	_check(NetSession.label_for("192.168.1.20:19001") == "192.168.1.20" and NetSession.label_for("ws://10.0.0.5:19002") == "10.0.0.5", "without the port")
	var session := NetSession.new()
	var store := XpStore.shared()
	var old_key := PlayerKey.generate()
	var new_key := PlayerKey.generate()
	store.add(PlayerKey.hash_of(old_key), "shotgun", 1000, "Old")
	var slot := NetSession.Slot.new()
	slot.pilot_name = "Pilot"
	session._identify(slot, {"key": new_key, "old_keys": [old_key]})
	_check(slot.key_hash == PlayerKey.hash_of(new_key) and store.xp(slot.key_hash, "shotgun") == 1000, "joining with a new key brings the old key's XP")
	var thief := NetSession.Slot.new()
	session._identify(thief, {"key": old_key})
	_check(thief.key_hash == "" and thief.has_meta("retired_key"), "the replaced code earns nothing on that server")
	var nobody := NetSession.Slot.new()
	session._identify(nobody, {"key": "not a key"})
	_check(nobody.key_hash == "", "a bad key earns nothing")
	session.free()


func _manage_mechs() -> void:
	XpProgress.remember("mech.example", {"autocannon": 950})
	_check(XpProgress.sources()[0] == "mech.example" and XpProgress.sources().has(XpProgress.THIS_DEVICE), "the last server played is shown first")
	LaunchConfig.mech_id = "lion"
	LoadoutStore.save_slot("lion", 0, "Main", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "none", "perk": "none"})
	LoadoutStore.set_active("lion", 0)
	var menu: Control = load("res://scenes/loadout_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	_check(menu.find_child("WeaponUpgradesButton", true, false) != null, "Manage mechs has a Weapon upgrades button")
	var lines := menu.find_children("XpLine", "Label", true, false)
	_check(lines.size() >= 2 and (lines[0] as Label).text.begins_with("LV 2  /  950 / 1600 XP"), "each gun shows its level and XP: %s" % [(lines[0] as Label).text if not lines.is_empty() else "none"])
	var reminder: Node = menu.find_child("BackupReminder", true, false)
	_check(reminder != null, "with a weapon level and no backup, the backup reminder comes up")
	var button: Button = menu.find_child("UpgradesButton", true, false)
	_check(button != null, "an Upgrades button under the gun")
	if button == null:
		menu.queue_free()
		return
	button.pressed.emit()
	await process_frame
	var panels := root.find_children("*", "UpgradesPanel", true, false)
	_check(panels.size() == 1, "it opens the upgrades")
	if panels.size() == 1:
		var panel: UpgradesPanel = panels[0]
		_check(panel.weapon_id == "autocannon" and panel.source == "mech.example", "for that gun, with that server's XP")
		var rows := panel.find_child("Rows", true, false)
		_check(rows != null and rows.get_child_count() == 5, "five levels")
		var level3: Node = rows.get_child(2) if rows != null else null
		var locked: Button = level3.find_child("Option0", true, false) if level3 != null else null
		_check(locked != null and locked.disabled, "level 3 is locked at level 2")
		var level2_b: Button = rows.get_child(1).find_child("Option1", true, false)
		level2_b.pressed.emit()
		await process_frame
		_check(XpProgress.picks("autocannon")[1] == 1, "picking an upgrade saves it")
		(panel.find_child("CloseButton", true, false) as Button).pressed.emit()
		await process_frame
	menu.queue_free()
	await process_frame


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
	XpStore.shared().add(hash_before, "machine_gun", 500)
	(panel.find_child("MakeNewKey", true, false) as Button).pressed.emit()
	confirm.confirmed.emit()
	_check(PlayerKey.code() != other and XpStore.shared().xp(PlayerKey.my_hash(), "machine_gun") == 500, "a new key keeps this device's XP")
	options.queue_free()
	await process_frame


func _admin() -> void:
	var session := NetSession.new()
	var web := WebAdmin.new()
	web.session = session
	web.password = "secret"
	var request := {"method": "POST", "path": "/api/xp-backup", "query": {}, "headers": {}, "body": ""}
	var refused := web._answer(request, "1.2.3.4").get_string_from_utf8()
	_check(refused.begins_with("HTTP/1.1 403"), "the XP backup needs the admin password")
	request["headers"] = {"x-admin-password": "secret"}
	var answer := web._answer(request, "1.2.3.4").get_string_from_utf8()
	_check(answer.begins_with("HTTP/1.1 200") and "attachment; filename=\"animalmech-xp-" in answer and "\"players\"" in answer, "with it, the admin page downloads the XP file")
	web.free()
	session.free()
