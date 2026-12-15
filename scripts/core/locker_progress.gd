class_name LockerProgress
extends RefCounted
## What this device knows about the pilot's online gun lockers: "This device" (games hosted here,
## LockerStore) and the last state each server joined sent, kept in user://locker_progress.json.
## It's only a copy to look at and pick from: a server goes by its own.

const THIS_DEVICE := "This device"

static var path: String = SaveDir.file("locker_progress.json")
static var _data: Dictionary = {}
static var _loaded: bool = false


static func reset() -> void:
	_data = {}
	_loaded = false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_data = {"servers": {}, "last": ""}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			if parsed.get("servers") is Dictionary:
				for server: Variant in parsed["servers"]:
					_data["servers"][str(server)] = clean(parsed["servers"][server])
			_data["last"] = str(parsed.get("last", ""))


## A locker as it should be, whatever was sent or saved.
static func clean(raw: Variant) -> Dictionary:
	var out := {"guns": [], "scrap": 0, "shop": [], "mechs": {}, "upgrades": {}}
	if raw is Dictionary:
		for key: String in ["guns", "shop"]:
			if raw.get(key) is Array:
				out[key] = (raw[key] as Array).filter(func(g: Variant) -> bool: return Guns.valid(g) and g.get("uid") is String)
		if raw.get("scrap") is int or raw.get("scrap") is float:
			out["scrap"] = maxi(0, int(raw["scrap"]))
		out["mechs"] = LockerStore.clean_mechs(raw.get("mechs"))
		out["upgrades"] = LockerStore.clean_upgrades(raw.get("upgrades"))
	return out


## A hangar mech's upgrade levels in one inventory ({track: level}).
static func upgrade_levels(source: String, hangar_key: String) -> Dictionary:
	var upgrades: Variant = state(source).get("upgrades", {})
	return ((upgrades as Dictionary).get(hangar_key, {}) as Dictionary).duplicate() if upgrades is Dictionary else {}


## How many extra mechs of a kind the pilot has bought: the most in any one locker, so a mech
## bought on one server is in the hangar everywhere.
static func extra_mechs(kind: String) -> int:
	var most := 0
	for source in sources():
		var mechs: Variant = state(source).get("mechs", {})
		if mechs is Dictionary:
			most = maxi(most, int(mechs.get(kind, 0)))
	return most


## Remembers the locker a server sent.
static func remember(server: String, state: Dictionary) -> void:
	_ensure()
	if server == "" or server == THIS_DEVICE:
		return
	_data["servers"][server] = clean(state)
	_data["last"] = server
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_data))


## Every locker, the last server played first.
static func sources() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	if _data["servers"].has(_data["last"]):
		out.append(str(_data["last"]))
	out.append(THIS_DEVICE)
	for server: Variant in _data["servers"]:
		if not out.has(str(server)):
			out.append(str(server))
	return out


## The locker to open first: the last server's, or the first with anything in it.
static func best_source() -> String:
	for source in sources():
		if not (state(source)["guns"] as Array).is_empty():
			return source
	return sources()[0]


static func state(source: String) -> Dictionary:
	_ensure()
	if source == THIS_DEVICE:
		return LockerStore.shared().state(PlayerKey.my_hash())
	return _data["servers"].get(source, {"guns": [], "scrap": 0, "shop": [], "mechs": {}, "upgrades": {}})


static func gun(source: String, uid: String) -> Dictionary:
	if uid != "":
		for g: Dictionary in state(source)["guns"]:
			if str(g["uid"]) == uid:
				return g
	return {}


## A gun by its uid, in whichever locker holds it ({} if none does).
static func find(uid: String) -> Dictionary:
	for source in sources():
		var g := gun(source, uid)
		if not g.is_empty():
			return g
	return {}


## The locker guns a loadout carries, from one locker or ("") from any: {slot: record}.
static func fitted(loadout: Dictionary, source: String = "") -> Dictionary:
	var out := {}
	var uids: Dictionary = loadout["guns"] if loadout.get("guns") is Dictionary else {}
	for slot: Variant in uids:
		var g := find(str(uids[slot])) if source == "" else gun(source, str(uids[slot]))
		if not g.is_empty() and Guns.fits_slot(g, str(slot), loadout):
			out[str(slot)] = g
	return out


## What the gun in a loadout's slot is called: the locker gun's name, or the standard gun's.
static func gun_label(loadout: Dictionary, slot: String, source: String = "") -> String:
	var g: Dictionary = fitted(loadout, source).get(slot, {})
	if not g.is_empty():
		return Guns.gun_name(g)
	return str(Loadout.item(slot, str(loadout[slot])).get("name", str(loadout[slot]).capitalize()))


## Puts a locker gun in a slot of the loadout a mech is using, and saves it. Returns what stopped it,
## or "".
static func fit(mech_id: String, g: Dictionary, slot: String) -> String:
	var choice := LoadoutStore.active_loadout(mech_id).duplicate(true)
	if Gear.is_gear(g):
		slot = str(g["type"])
		if not Loadout.options(slot, mech_id).has(str(g["base"])):
			return "Your %s can't use that." % UiKit.mech_name(mech_id)
		choice[slot] = str(g["base"])
		var gear_uids: Dictionary = choice.get("guns", {})
		gear_uids[slot] = str(g["uid"])
		choice["guns"] = gear_uids
		if not Loadout.fits(GameData.get_entry("mechs", mech_id), Loadout.complete(choice, mech_id)):
			return "Too heavy: your %s can't carry that with the rest of its loadout." % UiKit.mech_name(mech_id)
		LoadoutStore.save_slot(mech_id, 0, "Loadout", choice)
		return ""
	var other := "secondary" if slot == "primary" else "primary"
	if Loadout.is_two_slot(str(choice[other])):
		choice[other] = Loadout.DEFAULT[other]
	choice[slot] = Guns.online_carrier(g)
	var uids: Dictionary = choice.get("guns", {})
	if str(uids.get(other, "")) == str(g["uid"]):
		uids.erase(other)  # there's only one of it
	uids[slot] = str(g["uid"])
	choice["guns"] = uids
	var mech_def := GameData.get_entry("mechs", mech_id)
	if not Loadout.fits(mech_def, Loadout.complete(choice, mech_id)):
		return "Too heavy: your %s can't carry that with the rest of its loadout." % UiKit.mech_name(mech_id)
	LoadoutStore.save_slot(mech_id, 0, "Loadout", choice)
	return ""


## Whether there's a gun in any locker (for the "back up your key" reminder).
static func any_gun() -> bool:
	return not (state(best_source())["guns"] as Array).is_empty()
