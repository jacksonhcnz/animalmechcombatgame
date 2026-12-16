class_name LockerStore
extends RefCounted
## Online loot: the pilot's inventory (guns, gear, scrap, extra mechs and their upgrades), kept on
## their own PC in user://locker.json and taken to every server they join (LockerProgress). A server
## rolls the loot at the end of a match and sends it; the pilot's game puts it away (grant). It's
## filed under a hash of the pilot's key (PlayerKey).
##
## {"players": {hash: {"name", "guns": [Guns record, + "fav"], "scrap": 0,
##   "shop": {"day": "2026-01-31", "guns": [...]}, "updated": unix}}, "moved": {old hash: new hash}}
##
## The numbers are under "online" in data/guns.json.

const BACKUP_DAYS := 14
## What a pilot can do in their locker.
const ACTIONS: Array[String] = ["scrap", "favourite", "reroll", "buy", "mech", "upgrade"]

var path: String = ""
var _data: Dictionary = {}
var _rng := RandomNumberGenerator.new()

static var _shared: LockerStore


static func shared() -> LockerStore:
	if _shared == null:
		_shared = LockerStore.new(default_path())
	return _shared


## Where the inventory is kept: the game's own folder.
static func default_path() -> String:
	return SaveDir.file("locker.json")


## Uses another file from now on (tests).
static func use_path(file: String) -> void:
	_shared = LockerStore.new(file)


static func table() -> Dictionary:
	return Guns.table()["online"]


func _init(file: String) -> void:
	path = file
	_rng.randomize()
	_data = {"players": {}, "moved": {}}
	if FileAccess.file_exists(path):
		var json := JSON.new()
		var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
		if parsed is Dictionary:
			for key: String in _data:
				if parsed.get(key) is Dictionary:
					_data[key] = parsed[key]
		else:
			# Unreadable: keep it to one side rather than write an empty one over it.
			push_warning("Could not read gun lockers from %s: it was kept as %s.bad" % [path, path])
			DirAccess.copy_absolute(path, path + ".bad")


## Writes the file (a new one first, then swapped in, so a crash can't leave half of one).
## Returns false if it could not.
func save() -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null:
		push_warning("Could not save gun lockers to %s" % path)
		return false
	file.store_string(JSON.stringify(_data))
	file.close()
	if DirAccess.rename_absolute(path + ".new", path) != OK:
		push_warning("Could not save gun lockers to %s" % path)
		return false
	_daily_backup()
	return true


func _daily_backup() -> void:
	var folder := path.get_base_dir().path_join("backups")
	var copy := folder.path_join("locker-%s.json" % Time.get_date_string_from_system())
	if FileAccess.file_exists(copy):
		return
	DirAccess.make_dir_recursive_absolute(folder)
	DirAccess.copy_absolute(path, copy)
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	var oldest := Time.get_unix_time_from_system() - BACKUP_DAYS * 86400.0
	for name in dir.get_files():
		if name.begins_with("locker-") and name.ends_with(".json"):
			var day := Time.get_unix_time_from_datetime_string(name.trim_prefix("locker-").trim_suffix(".json"))
			if day > 0 and day < oldest:
				dir.remove(name)


func player_count() -> int:
	return _data["players"].size()


## The whole store as text, for the admin page's download.
func export_text() -> String:
	return JSON.stringify(_data, "\t")


## Whether a key's locker was moved to a newer key: its code no longer works here.
func retired(key_hash: String) -> bool:
	return _data["moved"].has(key_hash)


func _player(key_hash: String) -> Dictionary:
	var entry: Variant = _data["players"].get(key_hash)
	if not entry is Dictionary:
		entry = {}
		_data["players"][key_hash] = entry
	if not entry.get("guns") is Array:
		entry["guns"] = []
	if not entry.get("shop") is Dictionary:
		entry["shop"] = {}
	entry["scrap"] = maxi(0, int(entry.get("scrap", 0)))
	entry["mechs"] = clean_mechs(entry.get("mechs"))
	entry["upgrades"] = clean_upgrades(entry.get("upgrades"))
	return entry


## Replaces a pilot's whole inventory with one from a saved file, cleaned (only real guns, gear,
## mechs and upgrades). Call save() afterwards.
func replace(key_hash: String, raw: Dictionary) -> void:
	var guns_in: Array = []
	if raw.get("guns") is Array:
		for g: Variant in raw["guns"]:
			if Guns.valid(g) and g.get("uid") is String and guns_in.size() < int(table()["locker"]):
				guns_in.append((g as Dictionary).duplicate(true))
	var scrap_in: Variant = raw.get("scrap", 0)
	_data["players"][key_hash] = {
		"guns": guns_in,
		"scrap": clampi(int(scrap_in) if scrap_in is int or scrap_in is float else 0, 0, 100000000),
		"shop": {},
		"mechs": clean_mechs(raw.get("mechs")),
		"upgrades": clean_upgrades(raw.get("upgrades")),
		"updated": int(Time.get_unix_time_from_system()),
	}
	_data["moved"].erase(key_hash)


## Whether a hangar key ("lion", "lion#2") could be one of a pilot's mechs.
static func hangar_key_ok(key: String) -> bool:
	var kind := key.get_slice("#", 0)
	if not GameData.ids("mechs").has(kind):
		return false
	if not "#" in key:
		return true
	var n := key.get_slice("#", 1)
	return n.is_valid_int() and int(n) >= 2 and int(n) <= int(table()["mechs"]["most"]) + 1


## Mech upgrade levels bought, {hangar key: {track: level}}, as they should be.
static func clean_upgrades(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for key: Variant in raw:
			if not hangar_key_ok(str(key)) or not raw[key] is Dictionary:
				continue
			var levels := {}
			for track: Variant in raw[key]:
				var level := int(raw[key][track]) if raw[key][track] is int or raw[key][track] is float else 0
				if not PartUpgrades.track(str(track)).is_empty() and level > 0:
					levels[str(track)] = mini(level, PartUpgrades.max_level(str(track)))
			if not levels.is_empty():
				out[str(key)] = levels
	return out


## The scrap price of a mech upgrade's next level (-1 at the top).
static func upgrade_price(level_now: int) -> int:
	var prices: Array = table()["mech_upgrades"]["prices"]
	return int(prices[level_now]) if level_now < prices.size() else -1


## A hangar mech's upgrade levels here ({track: level}).
func upgrade_levels(key_hash: String, hangar_key: String) -> Dictionary:
	if key_hash == "" or not _data["players"].has(key_hash):
		return {}
	return (_player(key_hash)["upgrades"].get(hangar_key, {}) as Dictionary).duplicate()


## Extra mechs bought, {kind: how many}, as they should be whatever was saved or sent.
static func clean_mechs(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for kind: Variant in raw:
			var n := int(raw[kind]) if raw[kind] is int or raw[kind] is float else 0
			if GameData.ids("mechs").has(str(kind)) and n > 0:
				out[str(kind)] = mini(n, int(table()["mechs"]["most"]))
	return out


## A number with commas: "10,000".
static func thousands(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if amount < 0 else "") + digits + out


## The price in scrap of one more mech.
static func mech_price() -> int:
	return int(table()["mechs"]["price"])


static func mech_count(mechs: Dictionary) -> int:
	var total := 0
	for kind: Variant in mechs:
		total += int(mechs[kind])
	return total


func guns(key_hash: String) -> Array:
	if key_hash == "" or not _data["players"].has(key_hash):
		return []
	return (_player(key_hash)["guns"] as Array).filter(func(g: Variant) -> bool: return Guns.valid(g))


func gun(key_hash: String, uid: String) -> Dictionary:
	for g: Dictionary in guns(key_hash):
		if str(g["uid"]) == uid:
			return g
	return {}


func scrap(key_hash: String) -> int:
	return int(_player(key_hash)["scrap"]) if key_hash != "" and _data["players"].has(key_hash) else 0


## Everything a pilot's game shows: their guns, their scrap and today's shop.
func state(key_hash: String) -> Dictionary:
	if key_hash == "":
		return {"guns": [], "scrap": 0, "shop": [], "mechs": {}, "upgrades": {}}
	var mechs: Dictionary = _player(key_hash)["mechs"] if _data["players"].has(key_hash) else {}
	var upgrades: Dictionary = _player(key_hash)["upgrades"] if _data["players"].has(key_hash) else {}
	return {"guns": guns(key_hash).duplicate(true), "scrap": scrap(key_hash), "shop": shop(key_hash).duplicate(true), "mechs": mechs.duplicate(), "upgrades": upgrades.duplicate(true)}


# ------------------------------------------------------------------ loot

## The loot a server rolls for a finished match: {"guns": [...], "scrap": n}. `against_people`: at
## least one person was on the other side.
static func roll_reward(won: bool, against_people: bool, rng: RandomNumberGenerator) -> Dictionary:
	var t := table()
	var count := int(t["drops"][("win" if won else "loss") if against_people else ("bots_win" if won else "bots_loss")])
	var out := {"guns": [], "scrap": int(t["match_scrap"])}
	for i in count:
		out["guns"].append(Gear.roll_find("online", rng))
	return out


## Puts loot a server sent into the inventory. Returns {"guns": [kept], "melted": [no room for them,
## so scrapped], "scrap": scrap gained}. Call save() afterwards.
func grant(key_hash: String, found: Dictionary) -> Dictionary:
	var out := {"guns": [], "melted": [], "scrap": 0}
	if key_hash == "":
		return out
	var entry := _player(key_hash)
	var scrap_found: Variant = found.get("scrap", 0)
	out["scrap"] = clampi(int(scrap_found) if scrap_found is int or scrap_found is float else 0, 0, 100000)
	var list: Variant = found.get("guns", [])
	var limit := mini((list as Array).size(), 20) if list is Array else 0
	for i in limit:
		var g: Variant = list[i]
		if not Guns.valid(g) or not g.get("uid") is String or not gun(key_hash, str(g["uid"])).is_empty():
			continue
		var fresh: Dictionary = (g as Dictionary).duplicate(true)
		fresh.erase("fav")
		if (entry["guns"] as Array).size() >= int(table()["locker"]):
			out["melted"].append(fresh)
			out["scrap"] += scrap_value(fresh)
		else:
			entry["guns"].append(fresh)
			out["guns"].append(fresh)
	entry["scrap"] = int(entry["scrap"]) + int(out["scrap"])
	entry["updated"] = int(Time.get_unix_time_from_system())
	return out


## A match's loot, rolled and put away at once (tests, and games playing on their own).
func reward(key_hash: String, won: bool, against_people: bool) -> Dictionary:
	return grant(key_hash, roll_reward(won, against_people, _rng))


## The inventory guns, equipment and perks a pilot brought to a match ({slot: Guns record}, as
## LockerProgress.fitted makes them): the ones that are real, each once, on a slot carrying a gun of
## its type or its own item.
static func clean_loot(loadout: Dictionary, raw: Variant) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	var used: Array[String] = []
	for slot: String in Loadout.SLOTS:
		var g: Variant = raw.get(slot)
		if not Guns.valid(g) or not g.get("uid") is String:
			continue
		var uid := str(g["uid"]).left(32)
		if used.has(uid) or not Guns.fits_slot(g, slot, loadout):
			continue
		var copy: Dictionary = (g as Dictionary).duplicate(true)
		copy.erase("fav")
		out[slot] = copy
		used.append(uid)
	return out


## The locker guns, equipment and perks a loadout asks for ({slot: uid}) that this pilot really has,
## each used once, on a slot carrying a gun of its type or its own item: {slot: record}.
func fitted(key_hash: String, loadout: Dictionary) -> Dictionary:
	var uids: Dictionary = loadout["guns"] if loadout.get("guns") is Dictionary else {}
	var out := {}
	var used: Array[String] = []
	for slot: String in Loadout.SLOTS:
		var uid := str(uids.get(slot, ""))
		if uid == "" or used.has(uid):
			continue
		var g := gun(key_hash, uid)
		if not g.is_empty() and Guns.fits_slot(g, slot, loadout):
			out[slot] = g.duplicate(true)
			used.append(uid)
	return out


# ------------------------------------------------------------------ scrap

static func scrap_value(g: Dictionary) -> int:
	return int(table()["scrap"][str(g["rarity"])])


static func shop_price(g: Dictionary) -> int:
	return scrap_value(g) * int(table()["shop"]["price_mult"])


## What swapping one part costs, or -1 for a gun that can't be changed (the named ones).
static func reroll_price(g: Dictionary) -> int:
	return -1 if str(g.get("fixed", "")) != "" or Gear.is_gear(g) else int(table()["reroll"].get(str(g["rarity"]), -1))


## Whether a part of a gun can be swapped (a gun without an accessory can't grow one).
static func can_reroll(g: Dictionary, part: String) -> bool:
	return reroll_price(g) >= 0 and Guns.PARTS.has(part) and str(g["parts"].get(part, "")) != ""


## Today's guns for sale to this pilot: new ones each day, less any already bought.
func shop(key_hash: String) -> Array:
	var entry := _player(key_hash)
	var today := Time.get_date_string_from_system(true)
	if str(entry["shop"].get("day", "")) != today or not entry["shop"].get("guns") is Array:
		var stock: Array = []
		for i in int(table()["shop"]["stock"]):
			stock.append(Gear.roll_find("online", _rng, str(table()["shop"]["floor"])))
		entry["shop"] = {"day": today, "guns": stock}
	return (entry["shop"]["guns"] as Array).filter(func(g: Variant) -> bool: return Guns.valid(g))


## Does something in a pilot's locker (ACTIONS). `extra` is the part to swap for "reroll".
## Returns {"ok": whether it was done, "text": what to tell the pilot}. Call save() if it was.
func act(key_hash: String, action: String, uid: String, extra: String = "") -> Dictionary:
	if key_hash == "" or retired(key_hash):
		return {"ok": false, "text": "Your key has no inventory here."}
	var entry := _player(key_hash)
	var list: Array = entry["guns"]
	if action == "mech":
		var kind := extra
		if not GameData.ids("mechs").has(kind):
			return {"ok": false, "text": "There's no such mech."}
		if mech_count(entry["mechs"]) >= int(table()["mechs"]["most"]):
			return {"ok": false, "text": "Your hangar is full: %d extra mechs is the most." % int(table()["mechs"]["most"])}
		if int(entry["scrap"]) < mech_price():
			return {"ok": false, "text": "Not enough scrap: a mech costs %s." % thousands(mech_price())}
		entry["scrap"] = int(entry["scrap"]) - mech_price()
		entry["mechs"][kind] = int(entry["mechs"].get(kind, 0)) + 1
		return {"ok": true, "text": "Bought another %s. Find it in Manage mechs." % str(GameData.get_entry("mechs", kind).get("name", kind))}
	if action == "upgrade":
		# `uid` is the hangar mech, `extra` the track.
		var track := PartUpgrades.track(extra)
		if not hangar_key_ok(uid) or track.is_empty():
			return {"ok": false, "text": "There's no such upgrade."}
		var levels: Dictionary = entry["upgrades"].get(uid, {})
		var now := int(levels.get(extra, 0))
		var price := upgrade_price(now)
		if now >= PartUpgrades.max_level(extra) or price < 0:
			return {"ok": false, "text": "%s is as good as it gets." % track["name"]}
		if int(entry["scrap"]) < price:
			return {"ok": false, "text": "Not enough scrap: the next level costs %s." % thousands(price)}
		entry["scrap"] = int(entry["scrap"]) - price
		levels[extra] = now + 1
		entry["upgrades"][uid] = levels
		return {"ok": true, "text": "%s is now level %d." % [track["name"], now + 1]}
	if action == "buy":
		for g: Dictionary in shop(key_hash):
			if str(g["uid"]) != uid:
				continue
			if int(entry["scrap"]) < shop_price(g):
				return {"ok": false, "text": "Not enough scrap: it costs %d." % shop_price(g)}
			if list.size() >= int(table()["locker"]):
				return {"ok": false, "text": "Your inventory is full. Scrap something first."}
			entry["scrap"] = int(entry["scrap"]) - shop_price(g)
			(entry["shop"]["guns"] as Array).erase(g)
			list.append(g)
			return {"ok": true, "text": "Bought the %s." % Guns.gun_name(g)}
		return {"ok": false, "text": "That gun isn't for sale any more."}
	var g := gun(key_hash, uid)
	if g.is_empty():
		return {"ok": false, "text": "That isn't in your inventory any more."}
	match action:
		"favourite":
			g["fav"] = not bool(g.get("fav", false))
			return {"ok": true, "text": "%s is %s." % [Guns.gun_name(g), "a favourite: it can't be scrapped" if g["fav"] else "no longer a favourite"]}
		"scrap":
			if bool(g.get("fav", false)):
				return {"ok": false, "text": "That's a favourite. Take it off your favourites first."}
			list.erase(g)
			entry["scrap"] = int(entry["scrap"]) + scrap_value(g)
			return {"ok": true, "text": "Scrapped the %s for %d scrap." % [Guns.gun_name(g), scrap_value(g)]}
		"reroll":
			if not can_reroll(g, extra):
				return {"ok": false, "text": "That part can't be swapped."}
			var cost := reroll_price(g)
			if int(entry["scrap"]) < cost:
				return {"ok": false, "text": "Not enough scrap: swapping a part costs %d." % cost}
			var now := str(g["parts"][extra])
			var others := Guns.part_list(extra, str(g["type"])).filter(func(p: Dictionary) -> bool: return str(p["id"]) != now)
			entry["scrap"] = int(entry["scrap"]) - cost
			g["parts"][extra] = str(others[_rng.randi() % others.size()]["id"])
			return {"ok": true, "text": "New part: %s." % Guns.part(g, extra)["name"]}
	return {"ok": false, "text": "Unknown action."}


## Moves the lockers of a pilot's old keys into their current one. Returns true if anything moved.
func migrate(key_hash: String, old_hashes: Array) -> bool:
	var moved := false
	for old in old_hashes:
		var old_hash := str(old)
		if old_hash == key_hash or not _data["players"].has(old_hash):
			continue
		var from := _player(old_hash)
		var to := _player(key_hash)
		(to["guns"] as Array).append_array(from["guns"])
		to["scrap"] = int(to["scrap"]) + int(from["scrap"])
		for kind: String in from["mechs"]:
			to["mechs"][kind] = int(to["mechs"].get(kind, 0)) + int(from["mechs"][kind])
		to["mechs"] = clean_mechs(to["mechs"])
		for key: String in from["upgrades"]:
			var mine: Dictionary = to["upgrades"].get(key, {})
			for track: String in from["upgrades"][key]:
				mine[track] = maxi(int(mine.get(track, 0)), int(from["upgrades"][key][track]))
			to["upgrades"][key] = mine
		if not to.has("name"):
			to["name"] = from.get("name", "")
		_data["players"].erase(old_hash)
		_data["moved"][old_hash] = key_hash
		moved = true
	return moved


## Computer pilots' loot guns, equipment and perks, by their skill: {slot: record}.
static func for_bot(loadout: Dictionary, level: String, rng: RandomNumberGenerator) -> Dictionary:
	var out := Gear.for_bot(loadout, "online", rng, float(table()["bot_chance"].get(level, 0.5)))
	for slot: String in ["primary", "secondary"]:
		var type_id := Guns.type_of(str(loadout.get(slot, "")))
		if type_id != "" and rng.randf() < float(table()["bot_chance"].get(level, 0.5)):
			out[slot] = Guns.roll("online", rng, "", [type_id])
	return out
