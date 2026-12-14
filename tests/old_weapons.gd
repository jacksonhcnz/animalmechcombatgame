class_name OldWeapons
extends RefCounted
## For tests only: puts the old standard guns and equipment (tests/old_weapons/*.json) back, so the
## code for scopes, guided rockets, charging and flares is still tested though no gun in the game
## uses it now. Call `OldWeapons.use()` before anything loads.


static func use() -> void:
	var weapons := {}
	var equipment := {}
	for file in DirAccess.get_files_at("res://tests/old_weapons"):
		var entry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/old_weapons/" + file))
		(weapons if entry.has("damage") else equipment)[str(entry["id"])] = entry
	for id in ["autocannon", "machine_gun", "shotgun", "rocket_pod", "lockon_rockets"]:
		var frame := GameData.get_entry("weapons", id).duplicate(true)
		frame.erase("frame")
		if frame.has("guidance"):
			frame["guidance"].erase("min_height")  # so ground targets will do
		weapons[id] = frame
	GameData.test_entries = {"weapons": weapons, "equipment": equipment}
	# The tests fly the default loadout, not whatever this device's pilot has saved.
	LoadoutStore.path = "user://tests_no_loadouts.json"
	LoadoutStore.reset()
