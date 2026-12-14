class_name XpStore
extends RefCounted
## Weapon XP, kept by whoever runs the match: a dedicated server keeps everyone's in data/xp.json
## next to the server (or --data-dir); a game hosting or playing offline practice keeps its own in
## user://xp.json. Pilots are filed under a hash of their key (PlayerKey), never the key itself.
##
## {"players": {hash: {"name": "...", "weapons": {"kestrel_rifle": 950}, "updated": unix}},
##  "moved": {old hash: new hash}}
##
## Every day the file is first saved, a copy goes to backups/xp-YYYY-MM-DD.json next to it; copies
## older than BACKUP_DAYS are deleted.

const BACKUP_DAYS := 14

var path: String = ""
var _data: Dictionary = {}

## The store for this run: a dedicated server's, or this device's (shared by practice and hosting).
static var _shared: XpStore


static func shared() -> XpStore:
	if _shared == null:
		_shared = XpStore.new(default_path())
	return _shared


## Uses another file from now on (tests, or --data-dir).
static func use_path(file: String) -> void:
	_shared = XpStore.new(file)


static func default_path() -> String:
	if LaunchConfig.data_dir != "":
		return LaunchConfig.data_dir.path_join("xp.json")
	if OS.has_feature("dedicated_server") or (LaunchConfig.mode == LaunchConfig.SERVER and not OS.has_feature("editor")):
		return OS.get_executable_path().get_base_dir().path_join("data").path_join("xp.json")
	return SaveDir.file("xp.json")


func _init(file: String) -> void:
	path = file
	_load()


func _load() -> void:
	_data = {"players": {}, "moved": {}}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			if parsed.get("players") is Dictionary:
				_data["players"] = parsed["players"]
				# XP from before the old standard guns went.
				for who in _data["players"]:
					var entry: Variant = _data["players"][who]
					if entry is Dictionary and entry.get("weapons") is Dictionary:
						entry["weapons"] = Guns.moved(entry["weapons"])
			if parsed.get("moved") is Dictionary:
				_data["moved"] = parsed["moved"]


## Writes the file. Returns false if it could not (the folder is not writable).
func save() -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save weapon XP to %s" % path)
		return false
	file.store_string(JSON.stringify(_data))
	file.close()
	_daily_backup()
	return true


func _daily_backup() -> void:
	var folder := path.get_base_dir().path_join("backups")
	var today := Time.get_date_string_from_system()
	var copy := folder.path_join("xp-%s.json" % today)
	if FileAccess.file_exists(copy):
		return
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open(copy, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_data))
	var oldest := Time.get_unix_time_from_system() - BACKUP_DAYS * 86400.0
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for name in dir.get_files():
		if not (name.begins_with("xp-") and name.ends_with(".json")):
			continue
		var day := Time.get_unix_time_from_datetime_string(name.trim_prefix("xp-").trim_suffix(".json"))
		if day > 0 and day < oldest:
			dir.remove(name)


## Whether a key's XP was moved to a newer key ("Make new key"): its code no longer works here.
func retired(key_hash: String) -> bool:
	return _data["moved"].has(key_hash)


## A pilot's weapon XP: {weapon_id: xp}.
func weapons(key_hash: String) -> Dictionary:
	var record: Variant = _data["players"].get(key_hash)
	return (record["weapons"] as Dictionary).duplicate() if record is Dictionary and record.get("weapons") is Dictionary else {}


func xp(key_hash: String, weapon_id: String) -> int:
	return int(weapons(key_hash).get(weapon_id, 0))


func level(key_hash: String, weapon_id: String) -> int:
	return WeaponUpgrades.level_for(xp(key_hash, weapon_id))


## Adds XP to one of a pilot's weapons. Returns {xp, level, levelled_up}. Call save() afterwards.
func add(key_hash: String, weapon_id: String, amount: int, pilot_name: String = "") -> Dictionary:
	if key_hash == "" or retired(key_hash) or amount <= 0:
		return {"xp": xp(key_hash, weapon_id), "level": level(key_hash, weapon_id), "levelled_up": false}
	var record: Dictionary = _data["players"].get(key_hash, {"name": "", "weapons": {}})
	if not record.get("weapons") is Dictionary:
		record["weapons"] = {}
	var before := int(record["weapons"].get(weapon_id, 0))
	var after := before + amount
	record["weapons"][weapon_id] = after
	if pilot_name != "":
		record["name"] = pilot_name
	record["updated"] = int(Time.get_unix_time_from_system())
	_data["players"][key_hash] = record
	return {"xp": after, "level": WeaponUpgrades.level_for(after), "levelled_up": WeaponUpgrades.level_for(after) > WeaponUpgrades.level_for(before)}


## Moves the XP of a pilot's old keys to their current one (best of each weapon), so a new key keeps
## the progress and the old codes stop working. Returns true if anything moved.
func migrate(key_hash: String, old_hashes: Array) -> bool:
	var moved := false
	for old in old_hashes:
		var old_hash := str(old)
		if old_hash == key_hash or not _data["players"].has(old_hash):
			continue
		var old_record: Dictionary = _data["players"][old_hash]
		var record: Dictionary = _data["players"].get(key_hash, {"name": old_record.get("name", ""), "weapons": {}})
		for weapon_id in old_record.get("weapons", {}):
			record["weapons"][weapon_id] = maxi(int(record["weapons"].get(weapon_id, 0)), int(old_record["weapons"][weapon_id]))
		record["updated"] = int(Time.get_unix_time_from_system())
		_data["players"][key_hash] = record
		_data["players"].erase(old_hash)
		_data["moved"][old_hash] = key_hash
		moved = true
	return moved


func player_count() -> int:
	return _data["players"].size()


## The whole store as text, for the admin page's download.
func export_text() -> String:
	return JSON.stringify(_data, "\t")
