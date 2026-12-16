extends SceneTree
## Online loot: the odds, guns that are different rather than stronger, the pilot's own inventory
## (drops, scrap, swapped parts, the shop, mechs and upgrades), and taking it to a hosted match and
## over a real connection. Run with:
##   godot --headless --path . --script tests/loot_test.gd

const DIR := "user://loot_test"
const PORT := 17791

var _checks := 0
var _failures := 0
var _pid := 0


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	create_timer(150.0).timeout.connect(func() -> void:
		printerr("FAIL: loot test timed out")
		if _pid > 0:
			OS.kill(_pid)
		quit(1))
	_run()


func _clear() -> void:
	DirAccess.make_dir_recursive_absolute(DIR + "/server/backups")
	DirAccess.make_dir_recursive_absolute(DIR + "/backups")
	for folder in [DIR, DIR + "/backups", DIR + "/server", DIR + "/server/backups"]:
		var dir := DirAccess.open(folder)
		for name in dir.get_files():
			dir.remove(name)
	PlayerKey.path = DIR + "/key.json"
	PlayerKey.reset()
	LockerStore.use_path(DIR + "/locker.json")
	LoadoutStore.path = DIR + "/loadouts.json"
	LoadoutStore.paint_path = DIR + "/paint.json"
	LoadoutStore.reset()
	StatsStore.path = DIR + "/stats.json"
	StatsStore.reset()


func _run() -> void:
	InputSetup.ensure_actions()
	await process_frame
	_clear()
	_odds()
	_fair()
	_store()
	_loadouts()
	await _hosted()
	await _practice()
	await _screens()
	await _online()
	_hangar()
	await _one_mech()
	print("loot_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _odds() -> void:
	var odds: Dictionary = Guns.table()["online"]["rarity"]
	var total := 0.0
	for id: String in odds:
		total += float(odds[id])
	_check(is_equal_approx(total, 100.0), "the odds add up to 100 (%s)" % total)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var seen := {}
	for i in 20000:
		var got := Guns.roll_rarity("online", rng)
		seen[got] = int(seen.get(got, 0)) + 1
	for id: String in odds:
		_check(absf(int(seen.get(id, 0)) / 200.0 - float(odds[id])) < 1.5, "%s guns come up about %s%% of the time (%.1f%%)" % [id, odds[id], int(seen.get(id, 0)) / 200.0])


func _fair() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var worst := 0.0
	var bad := 0
	var sums := {}
	var counts := {}
	for i in 4000:
		var floors: Array[String] = ["", "rare", "epic", "legendary"]
		var g := Guns.roll("online", rng, floors[i % 4])
		var def := Guns.build(g)
		var ratio := Guns.firepower(def) / Guns.firepower(Guns.build(Guns.plain(g)))
		worst = maxf(worst, ratio)
		sums[g["rarity"]] = float(sums.get(g["rarity"], 0.0)) + ratio
		counts[g["rarity"]] = int(counts.get(g["rarity"], 0)) + 1
		if not Guns.valid(g) or not Guns.valid(JSON.parse_string(JSON.stringify(g))) or int(g["level"]) != 1 or not Guns.is_online(g) or float(def["damage"]) <= 0.0 or Guns.type_of(Guns.online_carrier(g)) != g["type"]:
			bad += 1
	_check(bad == 0, "4,000 loot guns are all sound (%d aren't)" % bad)
	_check(worst <= 1.1001, "none has over 10%% more firepower than a plain gun of its kind (%.3f)" % worst)
	for id: String in sums:
		print("  firepower against a plain gun, %s: %.2f on average" % [id, float(sums[id]) / int(counts[id])])
	var g := Guns.make_fixed("queens_answer", 20, rng)
	var strong := float(Guns.build(g)["damage"])
	g["online"] = true
	_check(float(Guns.build(g)["damage"]) < strong, "a legendary is toned down online, and story mode's is left alone")
	_check(not "Level" in Guns.summary(g), "online guns have no level to show")


func _store() -> void:
	var store := LockerStore.shared()
	var t := LockerStore.table()
	var me := PlayerKey.my_hash()
	_check(store.guns(me).is_empty() and store.scrap(me) == 0, "a new locker is empty")
	_check((store.reward(me, true, true)["guns"] as Array).size() == 2 and store.guns(me).size() == 2, "a win against people finds two guns")
	_check((store.reward(me, false, true)["guns"] as Array).size() == 1, "a loss finds one")
	_check((store.reward(me, true, false)["guns"] as Array).size() == 1 and (store.reward(me, false, false)["guns"] as Array).is_empty(), "against bots alone, one for a win and none for a loss")
	_check(store.scrap(me) == 4 * int(t["match_scrap"]), "every match gives a little scrap (%d)" % store.scrap(me))
	_check(store.reward("", true, true)["guns"].is_empty(), "no key, no loot")
	var g: Dictionary = store.guns(me)[0]
	var uid := str(g["uid"])
	_check(store.act(me, "favourite", uid)["ok"] and not store.act(me, "scrap", uid)["ok"] and store.guns(me).size() == 4, "a favourite can't be scrapped")
	store.act(me, "favourite", uid)
	var before := store.scrap(me)
	_check(store.act(me, "scrap", uid)["ok"] and store.guns(me).size() == 3 and store.scrap(me) == before + LockerStore.scrap_value(g), "scrapping a gun pays its value")
	_check(not store.act(me, "scrap", uid)["ok"] and store.scrap(me) == before + LockerStore.scrap_value(g), "once only")
	_check(not store.act("someone else", "scrap", str(store.guns(me)[0]["uid"]))["ok"] and store.guns(me).size() == 3, "nobody else can scrap it")
	_check(not store.act(me, "explode", str(store.guns(me)[0]["uid"]))["ok"], "unknown actions do nothing")
	# Swapping parts.
	var player: Dictionary = store._data["players"][me]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var rifle := Guns.roll("online", rng, "", ["rifle"])
	rifle["rarity"] = "uncommon"
	rifle["fixed"] = ""
	rifle["parts"]["accessory"] = ""
	player["guns"].append(rifle)
	player["scrap"] = 19
	_check(not store.act(me, "reroll", str(rifle["uid"]), "barrel")["ok"] and store.scrap(me) == 19, "a part costs 20 scrap on an uncommon gun")
	player["scrap"] = 100
	var old_barrel := str(rifle["parts"]["barrel"])
	_check(store.act(me, "reroll", str(rifle["uid"]), "barrel")["ok"] and str(store.gun(me, str(rifle["uid"]))["parts"]["barrel"]) != old_barrel and store.scrap(me) == 80, "a swap always gives a different part")
	_check(not store.act(me, "reroll", str(rifle["uid"]), "accessory")["ok"] and not store.act(me, "reroll", str(rifle["uid"]), "element")["ok"] and store.scrap(me) == 80, "there's no swapping an accessory it doesn't have, or anything that isn't a part")
	_check(LockerStore.reroll_price(Guns.make_fixed("lunch_bell", 1, rng)) == -1, "named guns can't be changed")
	# The shop.
	var stock := store.shop(me)
	_check(stock.size() == 4 and stock.all(func(s: Dictionary) -> bool: return Guns.rarity_rank(s["rarity"]) >= 1), "the shop has four guns, uncommon or better")
	_check(str(store.shop(me)[0]["uid"]) == str(stock[0]["uid"]), "and keeps them all day")
	var price := LockerStore.shop_price(stock[0])
	player["scrap"] = price - 1
	_check(not store.act(me, "buy", str(stock[0]["uid"]))["ok"] and store.shop(me).size() == 4, "no buying without the scrap")
	player["scrap"] = price
	_check(store.act(me, "buy", str(stock[0]["uid"]))["ok"] and store.scrap(me) == 0 and store.shop(me).size() == 3 and not store.gun(me, str(stock[0]["uid"])).is_empty(), "bought guns go in the locker")
	_check(price > LockerStore.scrap_value(stock[0]), "buying and scrapping loses scrap")
	player["shop"]["day"] = "2020-01-01"
	_check(store.shop(me).size() == 4, "a new day, new guns")
	# A full locker.
	while store.guns(me).size() < int(t["locker"]):
		player["guns"].append(Guns.roll("online", rng))
	var full := store.reward(me, true, true)
	_check(full["guns"].is_empty() and (full["melted"] as Array).size() == 2 and int(full["scrap"]) > int(t["match_scrap"]) and store.guns(me).size() == int(t["locker"]), "with a full locker, finds become scrap")
	# Saving.
	_check(store.save() and not FileAccess.file_exists(DIR + "/locker.json.new"), "the lockers save")
	var again := LockerStore.new(DIR + "/locker.json")
	_check(again.guns(me).size() == store.guns(me).size() and again.scrap(me) == store.scrap(me), "and read back")
	_check(not PlayerKey.key() in FileAccess.get_file_as_string(DIR + "/locker.json"), "with hashes, not keys")
	_check(FileAccess.file_exists(DIR + "/backups/locker-%s.json" % Time.get_date_string_from_system()), "and a copy for the day")
	var had := again.guns(me).size()
	_check(again.migrate("new key", [me]) and again.guns("new key").size() == had and again.guns(me).is_empty() and again.retired(me), "a new key takes the locker with it")
	_check(not again.act(me, "mech", "", "lion")["ok"], "and the old one can't spend anything")
	# Loot a server sent: put away once, and only real guns.
	var sent := LockerStore.roll_reward(true, true, rng)
	var kept := again.grant("new key", sent)
	_check((kept["guns"] as Array).size() + (kept["melted"] as Array).size() == 2 and int(kept["scrap"]) >= int(t["match_scrap"]), "loot a server sends goes in the inventory")
	var room := again.grant("roomy key", sent)
	var twice := again.grant("roomy key", sent)
	_check((room["guns"] as Array).size() == 2 and (twice["guns"] as Array).is_empty() and (twice["melted"] as Array).is_empty(), "the same guns twice are kept once")
	_check(again.grant("new key", {"guns": [{"uid": "x"}, "junk"], "scrap": "lots"})["guns"].is_empty(), "nonsense is ignored")
	var torn := FileAccess.open(DIR + "/torn.json", FileAccess.WRITE)
	torn.store_string("{\"players\": {")
	torn.close()
	_check(LockerStore.new(DIR + "/torn.json").player_count() == 0 and FileAccess.file_exists(DIR + "/torn.json.bad"), "an unreadable file is kept to one side")


## More mechs bought with scrap: each has its own name, loadout and paint, and asking by kind
## gives the one picked.
func _hangar() -> void:
	_clear()
	var me := PlayerKey.my_hash()
	var store := LockerStore.shared()
	_check(LoadoutStore.owned() == ["lion", "pterodactyl", "velociraptor"] or LoadoutStore.owned().size() == 3, "one of each mech to start with")
	var poor := store.act(me, "mech", "", "lion")
	_check(not poor["ok"], "a mech costs scrap")
	store._player(me)["scrap"] = LockerStore.mech_price() * 2 + 5
	var bought := store.act(me, "mech", "", "lion")
	_check(bought["ok"] and store.scrap(me) == LockerStore.mech_price() + 5, "buying a mech takes its price: %s" % bought)
	_check(not store.act(me, "mech", "", "dragon")["ok"], "only real mechs can be bought")
	_check(LockerProgress.extra_mechs("lion") == 1, "the hangar counts the mech bought")
	_check(LoadoutStore.owned().has("lion#2"), "the second lion is in the hangar: %s" % [LoadoutStore.owned()])
	_check(LoadoutStore.name_of("lion#2") == "Lion 2", "a bought mech is named after its kind")
	var first := Loadout.complete({})
	var second := Loadout.complete({})
	var options := Loadout.options("primary", "lion")
	second["primary"] = options[options.size() - 1]
	LoadoutStore.save_slot("lion", 0, "Loadout", first)
	LoadoutStore.select("lion#2")
	LoadoutStore.save_slot("lion#2", 0, "Loadout", second)
	LoadoutStore.set_paint("lion#2", "#d8443a,#2b2f33,#f2f2ee")
	_check(LoadoutStore.selected("lion") == "lion#2", "picking the second lion makes it the lion that goes out")
	_check(LoadoutStore.active_loadout("lion")["primary"] == second["primary"], "asking by kind gives the picked lion's loadout")
	_check(second["primary"] != first["primary"], "the two lions were given different guns")
	_check(LoadoutStore.paint_for("lion") != "" and LoadoutStore.paint("lion") == "", "each lion has its own paint")
	_check(str(LoadoutStore.choice_for("lion").get("paint", "")) == LoadoutStore.paint("lion#2"), "the picked mech's paint goes with it to a match")
	LoadoutStore.rename("lion#2", "  Big Red  ")
	_check(LoadoutStore.name_of("lion#2") == "Big Red" and LoadoutStore.named("lion#2"), "mechs can be named")
	LoadoutStore.reset()
	_check(LoadoutStore.name_of("lion#2") == "Big Red" and LoadoutStore.selected("lion") == "lion#2", "names and the mech picked are saved")
	LoadoutStore.select("lion")
	_check(LoadoutStore.active_loadout("lion")["primary"] == first["primary"], "back to the first lion")
	store._player(me)["scrap"] = 99999
	for i in 10:
		store.act(me, "mech", "", "pterodactyl")
	_check(LockerStore.mech_count(store.state(me)["mechs"]) == int(LockerStore.table()["mechs"]["most"]), "the hangar has a limit")
	# Mech upgrades, bought with scrap for one hangar mech.
	store._player(me)["scrap"] = 600
	var price := LockerStore.upgrade_price(0)
	var bought_up := store.act(me, "upgrade", "lion#2", "armour")
	_check(bought_up["ok"] and store.scrap(me) == 600 - price and store.upgrade_levels(me, "lion#2") == {"armour": 1}, "an upgrade is bought for one mech: %s" % bought_up)
	_check(store.upgrade_levels(me, "lion").is_empty(), "the other lion has none")
	_check(not store.act(me, "upgrade", "lion#2", "armour")["ok"], "the next level needs more scrap")
	_check(not store.act(me, "upgrade", "dragon", "armour")["ok"] and not store.act(me, "upgrade", "lion", "wings")["ok"], "only real mechs and upgrades")
	store._player(me)["scrap"] = 999999
	for i in 10:
		store.act(me, "upgrade", "lion#2", "armour")
	_check(int(store.upgrade_levels(me, "lion#2")["armour"]) == PartUpgrades.max_level("armour"), "levels stop at the top")
	var tuning: Dictionary = PartUpgrades.online(store.upgrade_levels(me, "lion#2")).get("tuning", {})
	var story := float(PartUpgrades.track("armour")["per_level"]["armor_mult"]) * PartUpgrades.max_level("armour")
	_check(is_equal_approx(float(tuning.get("armor_mult", 0.0)), story * 0.5), "online they're half as strong (%s)" % [tuning])
	var session := NetSession.new()
	var slot := NetSession.Slot.new()
	slot.mech_id = "lion"
	var choice := LoadoutStore.choice_for("lion#2")
	_check(choice["mech_upgrades"].get("armour", 0) == PartUpgrades.max_level("armour"), "the pilot brings the mech's upgrades")
	session._set_loadout(slot, choice)
	_check(slot.hangar == "lion#2" and slot.upgrades.has("tuning"), "the server gives the hangar mech its upgrades")
	session._set_loadout(slot, {"hangar": "pterodactyl#2"})
	_check(slot.hangar == "lion" and slot.upgrades.is_empty(), "and not another kind's")
	session.mech_upgrades = false
	session._set_loadout(slot, LoadoutStore.choice_for("lion#2"))
	_check(slot.upgrades.is_empty(), "with mech upgrades off, none")
	session.free()


func _loadouts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var g := Guns.roll("online", rng, "epic", ["rifle"])
	var me := PlayerKey.my_hash()
	(LockerStore.shared()._data["players"][me]["guns"] as Array)[0] = g
	var uid := str(g["uid"])
	_check(LockerProgress.fit("lion", g, "primary") == "", "a locker gun can be fitted")
	var load := LoadoutStore.active_loadout("lion")
	_check(load["guns"] == {"primary": uid} and Guns.type_of(load["primary"]) == "rifle", "it rides on the standard gun of its type (%s)" % load)
	LoadoutStore.reset()
	_check(LoadoutStore.active_loadout("lion")["guns"] == {"primary": uid}, "and is saved with the loadout")
	LockerProgress.fit("lion", g, "secondary")
	_check(LoadoutStore.active_loadout("lion")["guns"] == {"secondary": uid}, "one gun can't be in both slots")
	var both := {"primary": load["primary"], "secondary": load["primary"], "guns": {"primary": uid, "secondary": uid}}
	_check(Loadout.complete(both)["guns"].size() == 1, "however it's asked for")
	_check(LoadoutStore.choice_for("lion")["loot"].get("secondary", {}).get("uid", "") == uid, "the gun goes with the loadout to a match")
	_check(LockerStore.clean_loot({"primary": load["primary"]}, {"primary": g}).size() == 1, "the server takes the gun the pilot brings")
	_check(LockerStore.clean_loot({"primary": "hornet_launcher"}, {"primary": g}).is_empty(), "but not on a gun of another type")
	_check(LockerStore.clean_loot({"primary": load["primary"], "secondary": load["primary"]}, {"primary": g, "secondary": g}).size() == 1, "and one gun counts once")
	_check(LockerStore.clean_loot(load, {"primary": {"uid": uid}}).is_empty() and LockerStore.clean_loot(load, "x").is_empty() and Loadout.complete({"guns": "x"}).get("guns", {}).is_empty(), "nonsense is ignored")
	var carrier := str(load["primary"])
	var plain := Guns.online_def(g, carrier)
	_check(plain["id"] == carrier and not plain.has("upgrades"), "it rides on the standard gun of its type")


func _hosted() -> void:
	for i in 2:
		var uid := str(LoadoutStore.active_loadout("lion")["guns"]["secondary"])
		var scene := Node3D.new()
		scene.name = "MatchScene"
		root.add_child(scene)
		var mechs := Node3D.new()
		scene.add_child(mechs)
		var session := NetSession.new()
		session.name = "NetSession"
		session.mechs_root = mechs
		session.hud = Hud.new()
		scene.add_child(session.hud)
		session.controller = PlayerController.new()
		scene.add_child(session)
		var settings := HostSettings.clean({"max_players": 2, "maps": ["crater_town"], "guns": ["loot", "standard"][i], "bot_level": "hard", "lan_visible": false})
		var error := session.start_server(PORT + 1 + i, "", "", 2, {"name": "Ann", "mech": "lion", "loadout": LoadoutStore.choice_for("lion")}, "", settings)
		_check(error == OK, "a hosted match starts (%d)" % error)
		for f in 5:
			await physics_frame
		var me: NetSession.Slot = session._slots[1]
		var store := LockerStore.shared()
		if i == 1:
			_check(not session.loot and me.loot.is_empty() and me.mech.weapons.all(func(w: WeaponState) -> bool: return str(w.def["id"]) == "claw_strike" or not GameData.get_entry("weapons", str(w.def["id"])).is_empty() and w.def["name"] == GameData.get_entry("weapons", str(w.def["id"]))["name"]), "with standard guns, everyone has those")
			var held := store.guns(PlayerKey.my_hash()).size()
			session._fight_clock = 100.0
			me.fought = 100.0
			session._set_phase(NetSession.Phase.FINISHED)
			_check(store.guns(PlayerKey.my_hash()).size() == held and session.loot_found.is_empty(), "and finds nothing")
		else:
			_check(session.loot and str(me.loot["secondary"]["uid"]) == uid, "the host brings their locker gun")
			_check(me.mech.weapons.any(func(w: WeaponState) -> bool: return w.def["name"] == Guns.gun_name(me.loot["secondary"])), "and it's on the mech")
			(store._data["players"][PlayerKey.my_hash()]["guns"] as Array).resize(5)
			var held := store.guns(PlayerKey.my_hash()).size()
			session._fight_clock = 100.0
			me.fought = 40.0
			session._set_phase(NetSession.Phase.FINISHED)
			_check(store.guns(PlayerKey.my_hash()).size() == held, "turning up for less than half the match finds nothing")
			session._fight_clock = 100.0
			me.fought = 60.0
			session.team_wins = [1, 0] if me.team == 1 else [0, 1]
			session._set_phase(NetSession.Phase.FINISHED)
			_check(store.guns(PlayerKey.my_hash()).size() == held + 1 and (session.loot_found["guns"] as Array).size() == 1, "a win over bots finds one gun")
			var panel := ChoicePanel.new()
			panel.session = session
			root.add_child(panel)
			panel.open("lion")
			_check(panel.find_child("Loot", true, false) != null and panel.find_child("OpenLocker", true, false) == null, "which the panel shows, with no Inventory button")
			panel.open_locker()
			await process_frame
			_check(root.get_node_or_null("LockerView") != null, "the locker opens over the match")
			panel.close()
			await process_frame
			_check(root.get_node_or_null("LockerView") == null, "and closes when the next round starts")
			panel.free()
			var scrapped := LockerProgress.act("scrap", str((session.loot_found["guns"] as Array)[0]["uid"]))
			session.send_inventory()
			_check(store.guns(PlayerKey.my_hash()).size() == held and "Scrapped" in str(scrapped["text"]), "the host can scrap from the match (%s)" % scrapped["text"])
			await create_timer(0.2).timeout
			var gift := Guns.roll("online", RandomNumberGenerator.new())
			session.s_loot({"guns": [gift], "scrap": 7})
			_check(not store.gun(PlayerKey.my_hash(), str(gift["uid"])).is_empty() and session.loot_found["scrap"] == 7, "loot a server sends lands in the inventory")
		session.stop()
		session.controller.free()
		scene.free()
		await process_frame


## Practice against bots: the pilot's own inventory guns and upgrades, and no loot.
func _practice() -> void:
	var uid := str(LoadoutStore.active_loadout("lion")["guns"]["secondary"])
	var scene := Node3D.new()
	scene.name = "MatchScene"
	root.add_child(scene)
	var mechs := Node3D.new()
	scene.add_child(mechs)
	var session := NetSession.new()
	session.name = "NetSession"
	session.mechs_root = mechs
	session.hud = Hud.new()
	scene.add_child(session.hud)
	session.controller = PlayerController.new()
	scene.add_child(session)
	var error := session.start_offline("practice_match", {"name": "Ann", "mech": "lion", "loadout": LoadoutStore.choice_for("lion")}, 1, "easy", "crater_town")
	_check(error == OK, "a practice match starts")
	for f in 5:
		await physics_frame
	var me: NetSession.Slot = session._slots[1]
	_check(session.inventory and not session.loot, "practice uses the inventory but gives no loot")
	_check(str(me.loot.get("secondary", {}).get("uid", "")) == uid and me.mech.weapons.any(func(w: WeaponState) -> bool: return w.def["name"] == Guns.gun_name(me.loot["secondary"])), "the inventory gun is on the mech in practice")
	var held := LockerStore.shared().guns(PlayerKey.my_hash()).size()
	var scrap := LockerStore.shared().scrap(PlayerKey.my_hash())
	session._fight_clock = 100.0
	me.fought = 100.0
	session.team_wins = [1, 0] if me.team == 1 else [0, 1]
	session._set_phase(NetSession.Phase.FINISHED)
	_check(LockerStore.shared().guns(PlayerKey.my_hash()).size() == held and LockerStore.shared().scrap(PlayerKey.my_hash()) == scrap and session.loot_found.is_empty(), "and winning it gives nothing")
	session.stop()
	session.controller.free()
	scene.free()
	await process_frame


func _screens() -> void:
	var menu: LoadoutMenu = load("res://scenes/loadout_menu.tscn").instantiate()
	LaunchConfig.mech_id = "lion"
	root.add_child(menu)
	await process_frame
	var uid := str(LoadoutStore.active_loadout("lion")["guns"]["secondary"])
	var page: StoryLoadout = menu.find_child("OnlineLoadout", true, false)
	_check(page != null and str(page.item_in("secondary")["gun"].get("uid", "")) == uid, "the loadout page shows the fitted inventory gun")
	if page != null:
		_check(page.inventory("all").all(func(item: Dictionary) -> bool: return not (item["gun"] as Dictionary).is_empty()), "the inventory offers only what was found, no standard items")
		page.take_off("secondary")
		_check(not LoadoutStore.online_loadout("lion")["guns"].has("secondary") and str(LoadoutStore.online_loadout("lion")["secondary"]) == str(Loadout.DEFAULT["secondary"]), "taking a found gun off puts the standard one back, saved at once")
		var found := page.inventory("weapon").filter(func(item: Dictionary) -> bool: return str(item["gun"].get("uid", "")) == uid)
		_check(found.size() == 1, "the found gun is back in the inventory")
		if found.size() == 1:
			page.fit(found[0], "secondary")
		_check(str(LoadoutStore.active_loadout("lion").get("guns", {}).get("secondary", "")) == uid, "and can be fitted again")
	# A loadout saved with standard items flies the defaults in multiplayer.
	var old := LoadoutStore.active_loadout("velociraptor").duplicate(true)
	old["equipment"] = "flares"
	old["primary"] = "meridian_smg" if Loadout.options("primary", "velociraptor").has("meridian_smg") else old["primary"]
	LoadoutStore.save_slot("velociraptor", 0, "Loadout", old)
	var sent := LoadoutStore.choice_for("velociraptor")
	_check(sent["equipment"] == "none" and sent["primary"] == Loadout.DEFAULT["primary"], "standard items nobody found aren't taken to a match (%s)" % sent)
	var bring := NetSession.new()
	bring.inventory = true
	var pilot := NetSession.Slot.new()
	pilot.mech_id = "velociraptor"
	bring._set_loadout(pilot, old)
	_check(pilot.loadout["equipment"] == "none" and pilot.loadout["primary"] == Loadout.DEFAULT["primary"], "and the server won't fly them either")
	bring.free()
	menu.queue_free()
	var view := LockerView.open(root)
	await process_frame
	_check(view.shown().size() > 0 and view.find_child("LockerSource", true, false) == null, "the inventory shows your guns, with no server to pick")
	view.selected = uid
	view.render()
	_check(view.find_child("Compare", true, false) != null and (view.find_child("Fit_secondary", true, false) as Button).disabled, "with the fitted gun marked")
	var count := LockerStore.shared().guns(PlayerKey.my_hash()).size()
	view._act("scrap", uid)
	await process_frame
	_check(LockerStore.shared().guns(PlayerKey.my_hash()).size() == count - 1, "and scraps")
	_check(LockerProgress.fitted(LoadoutStore.active_loadout("lion")).is_empty() and LockerProgress.gun_label(LoadoutStore.active_loadout("lion"), "secondary") != "", "a loadout with a scrapped gun falls back to the standard one")
	view.shop_open = true
	view.render()
	_check(view.shown().size() == 4 and view.find_child("BuyGun", true, false) != null, "the shop tab sells guns")
	view.close_view()
	await process_frame


func _wait_until(condition: Callable, seconds: float) -> bool:
	var waited := 0.0
	while waited < seconds and not condition.call():
		await create_timer(0.1).timeout
		waited += 0.1
	return condition.call()


## A real server in its own process: the pilot brings their own inventory gun, and the server keeps
## no inventories of its own.
func _online() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var mine := Guns.roll("online", rng, "epic", ["smg"])
	LockerStore.shared()._player(PlayerKey.my_hash())["guns"].append(mine)
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--", "--server", "--port=%d" % PORT, "--max-players=2", "--guns=loot", "--bots=on", "--map=crater_town", "--lan=off", "--data-dir=" + ProjectSettings.globalize_path(DIR + "/server")]
	_pid = OS.create_process(OS.get_executable_path(), PackedStringArray(args))
	await create_timer(4.0).timeout
	var scene := Node3D.new()
	scene.name = "MatchScene"
	root.add_child(scene)
	var mechs := Node3D.new()
	scene.add_child(mechs)
	var session := NetSession.new()
	session.name = "NetSession"
	session.mechs_root = mechs
	session.hud = Hud.new()
	scene.add_child(session.hud)
	session.controller = PlayerController.new()
	scene.add_child(session)
	var asked := {"primary": Guns.online_carrier(mine), "secondary": "machine_gun", "equipment": "none", "perk": "none", "guns": {"primary": str(mine["uid"])}, "loot": {"primary": mine}}
	session.start_client("127.0.0.1", PORT, "Ann", "lion", asked)
	_check(await _wait_until(func() -> bool: return session.local_mech != null, 20.0), "joined a loot server")
	_check(session.loot, "the server plays with loot")
	if session.local_mech != null:
		var names := session.local_mech.weapons.map(func(w: WeaponState) -> String: return str(w.def["name"]))
		_check(names.has(Guns.gun_name(mine)), "our inventory gun is on the mech (%s)" % [names])
	session.send_inventory()
	await create_timer(0.5).timeout
	_check(not FileAccess.file_exists(DIR + "/server/locker.json"), "the server keeps no inventories")
	session.stop()
	OS.kill(_pid)
	session.controller.free()
	scene.free()
	await process_frame


## A found item is on one mech at a time: fitting it to another moves it over.
func _one_mech() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var g := Guns.roll("online", rng)
	while Gear.is_gear(g) or Loadout.is_two_slot(Guns.online_carrier(g)):
		g = Guns.roll("online", rng)
	LockerProgress.take({"guns": [g], "scrap": 0})
	var uid := str(g["uid"])
	_check(not LockerProgress.gun(uid).is_empty(), "a gun to share")
	_check(LockerProgress.fit("lion", g, "primary") == "", "fitted to the lion")
	_check(LoadoutStore.holder_of(uid) == "lion" and LoadoutStore.holder_of(uid, "lion") == "", "the lion has it")
	LaunchConfig.mech_id = "velociraptor"
	var view := LockerView.open(root)
	await process_frame
	_check(not view.shown().any(func(each: Dictionary) -> bool: return str(each["uid"]) == uid), "the raptor's inventory doesn't show the lion's gun")
	view.queue_free()
	var menu: LoadoutMenu = load("res://scenes/loadout_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var page: StoryLoadout = menu.find_child("OnlineLoadout", true, false)
	_check(page != null and not page.inventory("all").any(func(item: Dictionary) -> bool: return str(item["gun"].get("uid", "")) == uid), "nor does its loadout page")
	menu.queue_free()
	LaunchConfig.mech_id = "lion"
	view = LockerView.open(root)
	await process_frame
	_check(view.shown().any(func(each: Dictionary) -> bool: return str(each["uid"]) == uid), "the lion's does")
	view.queue_free()
	await process_frame
	_check(LockerProgress.fit("velociraptor", g, "primary") == "", "then fitted to the raptor")
	_check(str(LoadoutStore.active_loadout("velociraptor").get("guns", {}).get("primary", "")) == uid, "the raptor has it now")
	var lion := LoadoutStore.active_loadout("lion")
	_check(str(lion.get("guns", {}).get("primary", "")) != uid and str(lion["primary"]) == str(Loadout.DEFAULT["primary"]), "and it came off the lion, which has its standard gun back")
	LoadoutStore.reset()
	_check(LoadoutStore.holder_of(uid) == "velociraptor", "saved that way")
	# An older save with the gun on two mechs: it stays on the first.
	var both := LoadoutStore.active_loadout("lion").duplicate(true)
	both["primary"] = Guns.online_carrier(g)
	both["guns"] = {"primary": uid}
	LoadoutStore.save_slot("lion", 0, "Loadout", both)
	LoadoutStore.reset()
	var holders := 0
	for key in LoadoutStore.owned():
		if str(LoadoutStore._stored_loadout(key).get("guns", {}).get("primary", "")) == uid:
			holders += 1
	_check(holders == 1, "a gun saved on two mechs is cleared off one when loaded (%d)" % holders)
