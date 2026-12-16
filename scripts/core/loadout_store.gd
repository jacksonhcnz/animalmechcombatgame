class_name LoadoutStore
extends RefCounted
## The player's saved loadouts, kept in user://loadouts.json. Every mech has one loadout (older
## versions had four boxes a mech: the one in use was kept). Nothing here is a game rule: the server still
## checks whatever loadout is sent against the mech's carry capacity.
##
## The hangar: one mech of each kind to start with, keyed by its kind ("lion"), and any more bought
## with scrap (LockerStore), keyed "lion#2", "lion#3"... Each has its own name, loadout and paint.
## Asked for by kind ("lion"), the store answers for the one picked last of that kind.

const SLOT_COUNT := 1
const NAME_LENGTH := 20

## Swatches offered in the paint pickers.
const PAINT_CHOICES: Array[String] = ["#e8962a", "#3fae6a", "#8e5bd6", "#e0c43a", "#2ec4c4", "#e0749b", "#9aa3ad", "#f2f2ee", "#d8443a", "#3a7be0", "#2b2f33", "#7a4a26"]

static var path: String = SaveDir.file("loadouts.json")
## Each mech's paint scheme (PaintScheme), kept in user://paint.json as {mech id: scheme}. The
## single colour older versions kept in user://paint.txt is every mech's body colour until it's
## repainted.
static var paint_path: String = SaveDir.file("paint.json")
static var old_paint_path: String = SaveDir.file("paint.txt")
static var _paints: Dictionary = {}
static var _paints_loaded: bool = false
static var _data: Dictionary = {}
static var _loaded: bool = false
## {kind: key of the mech of that kind in use}, and {key: name given}.
static var _picked: Dictionary = {}
static var _names: Dictionary = {}


## Forgets what was read, so the next call reads the file again (used by tests).
static func reset() -> void:
	_paints = {}
	_paints_loaded = false
	_data = {}
	_loaded = false
	_picked = {}
	_names = {}


static func _load_paints() -> void:
	if _paints_loaded:
		return
	_paints_loaded = true
	_paints = {}
	if FileAccess.file_exists(paint_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(paint_path))
		if parsed is Dictionary:
			for mech_id in parsed:
				var scheme := PaintScheme.clean(str(parsed[mech_id]))
				if scheme != "":
					_paints[str(mech_id)] = scheme
	elif FileAccess.file_exists(old_paint_path):
		var old := PaintScheme.clean(FileAccess.get_file_as_string(old_paint_path).strip_edges())
		if old != "":
			for mech_id in GameData.ids("mechs"):
				_paints[mech_id] = old


## A mech's paint scheme ("" until it's painted: the mech's own colours), by hangar key. Story
## mode asks by kind, which is the first mech of that kind.
static func paint(mech_id: String) -> String:
	_load_paints()
	return str(_paints.get(mech_id, ""))


## The paint of the mech of a kind that goes out (the one picked last).
static func paint_for(kind: String) -> String:
	return paint(resolve(kind))


## Each kind's scheme ({mech id: scheme}) for the mechs picked, sent when joining a server so a
## change of mech mid-match keeps its paint.
static func paints() -> Dictionary:
	_load_paints()
	var out := {}
	for kind in GameData.ids("mechs"):
		var scheme := paint_for(kind)
		if scheme != "":
			out[kind] = scheme
	return out


static func set_paint(mech_id: String, scheme: String) -> void:
	_load_paints()
	scheme = PaintScheme.clean(scheme)
	if scheme == "":
		_paints.erase(mech_id)
	else:
		_paints[mech_id] = scheme
	var file := FileAccess.open(paint_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_paints, "\t"))


## The loadouts, names and paint, for an inventory file: {"loadouts": ..., "paint": ...}.
static func export_all() -> Dictionary:
	var out := {"loadouts": {}, "paint": {}}
	for pair: Array in [["loadouts", path], ["paint", paint_path]]:
		if FileAccess.file_exists(str(pair[1])):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(pair[1])))
			if parsed is Dictionary:
				out[pair[0]] = parsed
	return out


## Puts back loadouts, names and paint from an inventory file (each is cleaned as it's read).
static func import_all(saved: Dictionary) -> void:
	for pair: Array in [["loadouts", path], ["paint", paint_path]]:
		if saved.get(pair[0]) is Dictionary:
			var file := FileAccess.open(str(pair[1]), FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(saved[pair[0]], "\t"))
				file.close()
	reset()


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_data = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			var hangar: Variant = parsed.get("_hangar")
			if hangar is Dictionary:
				if hangar.get("picked") is Dictionary:
					for kind: Variant in hangar["picked"]:
						_picked[str(kind)] = str(hangar["picked"][kind])
				if hangar.get("names") is Dictionary:
					for key: Variant in hangar["names"]:
						var given := clean_name(str(hangar["names"][key]))
						if given != "":
							_names[str(key)] = given
			for mech_id in parsed:
				if str(mech_id).begins_with("_"):
					continue
				# The pterodactyl's id used to be "hawk": carry its saved loadouts over.
				var id := "pterodactyl" if mech_id == "hawk" and not parsed.has("pterodactyl") else str(mech_id)
				_data[id] = _normalize(parsed[mech_id])
	# Older saves could have one found item on several mechs: it stays on the first.
	var seen := {}
	for key in owned():
		for uid: String in _uids_on(key):
			if seen.has(uid):
				_take_off(key, uid)
			seen[uid] = true


## The loadout a hangar key ("lion", "lion#2") is using as stored, or {} (no resolving: "lion" is
## the first lion).
static func _stored_loadout(key: String) -> Dictionary:
	_ensure()
	var entry: Variant = _data.get(key)
	if not entry is Dictionary:
		return {}
	return entry["slots"][int(entry["active"])]["loadout"]


## The found items (uids) on a hangar mech.
static func _uids_on(key: String) -> Array[String]:
	var out: Array[String] = []
	var load := _stored_loadout(key)
	if load.get("guns") is Dictionary:
		for slot: Variant in load["guns"]:
			var uid := str(load["guns"][slot])
			if not out.has(uid):
				out.append(uid)
	return out


## Takes a found item off a hangar mech: a gun slot gets its standard gun back (both slots for a
## two-slot gun), equipment and perk slots are left empty. Doesn't save.
static func _take_off(key: String, uid: String) -> void:
	var load := _stored_loadout(key)
	if not load.get("guns") is Dictionary:
		return
	var uids: Dictionary = load["guns"]
	for slot: String in uids.keys():
		if str(uids[slot]) != uid:
			continue
		uids.erase(slot)
		if slot == "primary" or slot == "secondary":
			var other := "secondary" if slot == "primary" else "primary"
			if Loadout.is_two_slot(str(load.get(slot, ""))) and str(load.get(other, "")) == str(load[slot]):
				load[other] = Loadout.DEFAULT[other]
				uids.erase(other)
			load[slot] = Loadout.DEFAULT[slot]
		else:
			load[slot] = "none"
	if uids.is_empty():
		load.erase("guns")


## Which hangar mech has a found item on it, other than `except_key`, or "".
static func holder_of(uid: String, except_key: String = "") -> String:
	_ensure()
	for key in owned():
		if key != except_key and _uids_on(key).has(uid):
			return key
	return ""


## A found item can be on one mech at a time: takes the ones `key` now has off every other mech,
## and saves. Returns the names of the mechs they came off.
static func take_from_others(key: String) -> Array[String]:
	_ensure()
	var from: Array[String] = []
	for uid: String in _uids_on(key):
		for other in owned():
			if other != key and _uids_on(other).has(uid):
				_take_off(other, uid)
				if not from.has(name_of(other)):
					from.append(name_of(other))
	if not from.is_empty():
		save()
	return from


## Turns stored (or missing) data into exactly four boxes of {name, loadout} and an active index.
static func _normalize(entry: Variant) -> Dictionary:
	var stored: Variant = entry.get("slots") if entry is Dictionary else null
	# Older saves had four boxes: the one that was in use is the mech's loadout now.
	var was := int(entry.get("active", 0)) if entry is Dictionary else 0
	if stored is Array and was > 0 and was < (stored as Array).size():
		stored = [stored[was]]
	var slots: Array = []
	for i in SLOT_COUNT:
		var slot: Variant = stored[i] if stored is Array and i < stored.size() else null
		var name := "Loadout"
		if slot is Dictionary:
			var given := str(slot.get("name", "")).strip_edges().left(NAME_LENGTH)
			if given != "":
				name = given
		slots.append({"name": name, "loadout": Loadout.complete(slot)})
	return {"active": 0, "slots": slots}


## ---------------------------------------------------------------- the hangar

## The kind of mech a hangar key is ("lion#2" is a lion).
static func kind_of(key: String) -> String:
	return key.get_slice("#", 0)


## Every mech in the hangar, by kind: the three to start with and any bought (LockerProgress
## counts the ones bought in each locker).
static func owned() -> Array[String]:
	var out: Array[String] = []
	for kind in GameData.ids("mechs"):
		out.append(kind)
		for n in LockerProgress.extra_mechs(kind):
			out.append("%s#%d" % [kind, n + 2])
	return out


## The mech a kind or key stands for: a key as it is, a kind as the one of it picked last.
static func resolve(id: String) -> String:
	_ensure()
	if "#" in id:
		return id
	var picked := str(_picked.get(id, id))
	return picked if picked != id and owned().has(picked) else id


static func selected(kind: String) -> String:
	return resolve(kind_of(kind))


## Makes this the mech of its kind that goes out: online, on the test range and in the menus.
static func select(key: String) -> void:
	_ensure()
	if key == kind_of(key):
		_picked.erase(key)
	else:
		_picked[kind_of(key)] = key
	save()


static func clean_name(text: String) -> String:
	return text.strip_edges().replace("\n", " ").left(NAME_LENGTH)


## A mech's name: the one given, or its kind ("Lion", then "Lion 2", "Lion 3"...).
static func name_of(key: String) -> String:
	_ensure()
	if _names.has(key):
		return str(_names[key])
	var kind := kind_of(key)
	var base := str(GameData.get_entry("mechs", kind).get("name", kind.capitalize()))
	return base if key == kind else "%s %s" % [base, key.get_slice("#", 1)]


## True when the name was given rather than made up from the kind.
static func named(key: String) -> bool:
	_ensure()
	return _names.has(key)


static func rename(key: String, text: String) -> void:
	_ensure()
	var given := clean_name(text)
	if given == "":
		_names.erase(key)
	else:
		_names[key] = given
	save()


static func _mech(mech_id: String) -> Dictionary:
	_ensure()
	mech_id = resolve(mech_id)
	if not _data.has(mech_id):
		_data[mech_id] = _normalize(null)
	return _data[mech_id]


## A mech's loadout, as a list of one: [{name, loadout}].
static func slots(mech_id: String) -> Array:
	return _mech(mech_id)["slots"]


static func active_index(mech_id: String) -> int:
	return int(_mech(mech_id)["active"])


static func set_active(mech_id: String, index: int) -> void:
	_mech(mech_id)["active"] = clampi(index, 0, SLOT_COUNT - 1)
	save()


static func save_slot(mech_id: String, index: int, slot_name: String, choice: Dictionary) -> void:
	var entry := _mech(mech_id)
	var cleaned := slot_name.strip_edges().left(NAME_LENGTH)
	if cleaned == "":
		cleaned = "Loadout"
	index = clampi(index, 0, SLOT_COUNT - 1)
	entry["slots"][index] = {"name": cleaned, "loadout": Loadout.complete(choice)}
	save()


## The loadout in use for a mech, ready to send to the server.
static func active_loadout(mech_id: String) -> Dictionary:
	var entry := _mech(mech_id)
	return Loadout.sanitize(GameData.get_entry("mechs", kind_of(mech_id)), entry["slots"][entry["active"]]["loadout"])


## A mech's multiplayer loadout: only what the pilot has found, the default everywhere else.
static func online_loadout(mech_id: String) -> Dictionary:
	var load := active_loadout(mech_id)
	return Loadout.found_only(load, LockerProgress.fitted(load))


## What goes to a match when a mech is picked: its loadout, with its own paint and which hangar
## mech it is, with the inventory guns it carries and its upgrades.
static func choice_for(mech_id: String) -> Dictionary:
	var choice := online_loadout(mech_id)
	choice["paint"] = paint(resolve(mech_id))
	choice["hangar"] = resolve(mech_id)
	# The pilot's own inventory goes along: the guns on this mech and its upgrades.
	choice["loot"] = LockerProgress.fitted(choice)
	choice["mech_upgrades"] = LockerProgress.upgrade_levels(choice["hangar"])
	return choice


static func active_name(mech_id: String) -> String:
	var entry := _mech(mech_id)
	return str(entry["slots"][entry["active"]]["name"])


## "Autocannon, Rocket Pod, Armor Plating, Sprinter" for a loadout.
static func summary(choice: Dictionary) -> String:
	var parts: Array[String] = []
	for slot in Loadout.SLOTS:
		parts.append(str(Loadout.item(slot, choice[slot]).get("name", choice[slot])))
	return ", ".join(parts)


static func save() -> void:
	_ensure()
	var out := {}
	for mech_id in _data:
		var entry: Dictionary = _data[mech_id]
		var slots_out: Array = []
		for slot in entry["slots"]:
			var row: Dictionary = slot["loadout"].duplicate()
			row["name"] = slot["name"]
			slots_out.append(row)
		out[mech_id] = {"active": entry["active"], "slots": slots_out}
	out["_hangar"] = {"picked": _picked, "names": _names}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(out, "\t"))
