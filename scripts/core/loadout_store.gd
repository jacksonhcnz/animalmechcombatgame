class_name LoadoutStore
extends RefCounted
## The player's saved loadouts, kept in user://loadouts.json. Every mech has one loadout (older
## versions had four boxes a mech: the one in use was kept). Nothing here is a game rule: the server still
## checks whatever loadout is sent against the mech's carry capacity.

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


## Forgets what was read, so the next call reads the file again (used by tests).
static func reset() -> void:
	_paints = {}
	_paints_loaded = false
	_data = {}
	_loaded = false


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


## A mech's paint scheme ("" until it's painted: the mech's own colours).
static func paint(mech_id: String) -> String:
	_load_paints()
	return str(_paints.get(mech_id, ""))


## Every mech's scheme ({mech id: scheme}), sent when joining a server so a change of mech
## mid-match keeps its paint.
static func paints() -> Dictionary:
	_load_paints()
	return _paints.duplicate()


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


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_data = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			for mech_id in parsed:
				# The pterodactyl's id used to be "hawk": carry its saved loadouts over.
				var id := "pterodactyl" if mech_id == "hawk" and not parsed.has("pterodactyl") else str(mech_id)
				_data[id] = _normalize(parsed[mech_id])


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


static func _mech(mech_id: String) -> Dictionary:
	_ensure()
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
	return Loadout.sanitize(GameData.get_entry("mechs", mech_id), entry["slots"][entry["active"]]["loadout"])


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
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(out, "\t"))
