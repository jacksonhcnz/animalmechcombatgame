extends SceneTree
## Tests and tools never touch the player's own files: run with --script, every save is in a folder
## of its own. Run with:
##   godot --headless --path . --script tests/save_dir_test.gd


func _initialize() -> void:
	var bad: Array[String] = []
	for path: String in [Career.path, Career.pilot_dir, ChatLog.dir, GameSettings.PATH, HostSettings.path, LoadoutStore.path, LoadoutStore.paint_path, LoadoutStore.old_paint_path, MapStore.DIR, PlayerKey.path, Settings.path, StatsStore.path, XpProgress.path, XpStore.default_path()]:
		if not path.begins_with("user://script_runs/"):
			bad.append(path)
	Career.restore_pilot()
	if not Career.path.begins_with("user://script_runs/"):
		bad.append("after the menu picks the last pilot: " + Career.path)
	for path in bad:
		printerr("FAIL: a script run would use the player's own file: " + path)
	print("save_dir_test: 15 checks, %d failed" % bad.size())
	quit(1 if not bad.is_empty() else 0)
