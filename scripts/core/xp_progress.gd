class_name XpProgress
extends RefCounted
## What this device knows about the pilot's weapon XP, and the upgrades they have picked.
##
## Weapon XP belongs to whoever runs the match, so there is one set of XP per server: "This device"
## (offline practice and hosting, kept in XpStore on this machine) and one for each server joined
## (the last numbers that server sent, kept in user://xp_progress.json). The upgrade picks are the
## pilot's own and go with them everywhere; a server only uses the picks for levels reached there.

const THIS_DEVICE := "This device"

static var path: String = SaveDir.file("xp_progress.json")
static var _data: Dictionary = {}
static var _loaded: bool = false


static func reset() -> void:
	_data = {}
	_loaded = false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_data = {"servers": {}, "picks": {}, "last": ""}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			for key in ["servers", "picks"]:
				if parsed.get(key) is Dictionary:
					_data[key] = parsed[key]
			_data["last"] = str(parsed.get("last", ""))
			# XP and picks from before the old standard guns went.
			_data["picks"] = Guns.moved(_data["picks"])
			for server in _data["servers"]:
				var entry: Variant = _data["servers"][server]
				if entry is Dictionary and entry.get("weapons") is Dictionary:
					entry["weapons"] = Guns.moved(entry["weapons"])


static func save() -> void:
	_ensure()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_data, "\t"))


## Remembers the XP a server sent: {weapon_id: xp}.
static func remember(server: String, weapons: Dictionary) -> void:
	_ensure()
	if server == "" or server == THIS_DEVICE:
		return
	var clean := {}
	for id in weapons:
		clean[str(id)] = int(weapons[id])
	_data["servers"][server] = {"weapons": clean, "updated": int(Time.get_unix_time_from_system())}
	_data["last"] = server
	save()


## Where XP has been earned: "This device" and each server joined, the last one played first.
static func sources() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	var last := str(_data["last"])
	if _data["servers"].has(last):
		out.append(last)
	out.append(THIS_DEVICE)
	for name in _data["servers"]:
		if not out.has(str(name)):
			out.append(str(name))
	return out


## The XP for each weapon at a source.
static func weapons(source: String) -> Dictionary:
	_ensure()
	if source == THIS_DEVICE:
		return XpStore.shared().weapons(PlayerKey.my_hash())
	var entry: Variant = _data["servers"].get(source)
	return entry["weapons"] if entry is Dictionary and entry.get("weapons") is Dictionary else {}


static func xp(source: String, weapon_id: String) -> int:
	return int(weapons(source).get(weapon_id, 0))


static func level(source: String, weapon_id: String) -> int:
	return WeaponUpgrades.level_for(xp(source, weapon_id))


## Whether any weapon has reached a level anywhere (for the "back up your key" reminder).
static func any_level() -> bool:
	for source in sources():
		for id in weapons(source):
			if WeaponUpgrades.level_for(int(weapons(source)[id])) > 0:
				return true
	return false


## The pilot's picks for a weapon, one per level (-1: none).
static func picks(weapon_id: String) -> Array:
	_ensure()
	return WeaponUpgrades.clamp_picks(weapon_id, _data["picks"].get(weapon_id, []))


static func set_pick(weapon_id: String, level_index: int, option: int) -> void:
	var list := picks(weapon_id)
	if level_index < 0 or level_index >= list.size():
		return
	list[level_index] = option if option == 0 or option == 1 else -1
	_data["picks"][weapon_id] = list
	save()


## The loadout with the pilot's upgrade picks for every weapon added, ready to send to a server.
static func with_upgrades(loadout: Dictionary) -> Dictionary:
	_ensure()
	var out := loadout.duplicate(true)
	var upgrades := {}
	for id in _data["picks"]:
		if WeaponUpgrades.has_tree(str(id)):
			upgrades[str(id)] = picks(str(id))
	upgrades = WeaponUpgrades.clean(upgrades)
	if upgrades.is_empty():
		out.erase("upgrades")
	else:
		out["upgrades"] = upgrades
	return out
