class_name MapStore
extends RefCounted
## Maps made in the map editor, kept as JSON files in user://maps (one per map, named by its id).
## Their ids all start with "custom_", so they never clash with the maps that come with the game.
## A client playing on a server's custom map is sent the map when it joins and keeps it here in
## memory for the match.

static var DIR: String = SaveDir.file("maps")
const PREFIX := "custom_"

static var _loaded: Dictionary = {}
static var _received: Dictionary = {}


static func is_custom(id: String) -> bool:
	return id.begins_with(PREFIX)


## A map id made from its name: "custom_" and the name in lower case, letters, digits and _ only.
static func id_for(name: String) -> String:
	var slug := ""
	for ch in name.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			slug += ch
		elif not slug.ends_with("_") and slug != "":
			slug += "_"
	slug = slug.trim_suffix("_")
	return PREFIX + (slug if slug != "" else "untitled")


static func path_for(id: String) -> String:
	return "%s/%s.json" % [DIR, id]


## The ids of every saved custom map, sorted.
static func ids() -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(DIR)
	if dir != null:
		for file in dir.get_files():
			if file.ends_with(".json") and is_custom(file.get_basename()):
				result.append(file.get_basename())
	result.sort()
	return result


## A custom map's data: the one a server sent, else the saved file. Empty if there is none.
static func load_map(id: String) -> Dictionary:
	if _received.has(id):
		return _received[id]
	if not _loaded.has(id):
		var def := GameData.read_json(path_for(id))
		if def.is_empty():
			return {}
		_loaded[id] = BlockMap.finish(def)
	return _loaded[id]


static func save(def: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(DIR)
	BlockMap.finish(def)
	var file := FileAccess.open(path_for(str(def["id"])), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(def, "\t"))
	file.close()
	_loaded[str(def["id"])] = def.duplicate(true)
	return OK


static func delete(id: String) -> void:
	_loaded.erase(id)
	DirAccess.remove_absolute(path_for(id))


## Keeps a map a server sent, for the length of the match.
static func receive(id: String, def: Dictionary) -> void:
	if is_custom(id) and BlockMap.is_block_map(def):
		def["id"] = id
		_received[id] = BlockMap.finish(def)


static func forget_received() -> void:
	_received.clear()
