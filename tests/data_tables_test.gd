extends SceneTree
## The data tables on the Manage mechs page: every weapon, equipment and perk, with its numbers
## and description from the game data; and every gun now fires from a clip and reloads. Run with:
##   godot --headless --path . --script tests/data_tables_test.gd

var _checks := 0
var _failures := 0


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run()


func _run() -> void:
	_check(GameData.validate_all().is_empty(), "the game data is valid: %s" % [GameData.validate_all()])
	for folder in ["weapons", "equipment", "perks"]:
		for id in GameData.ids(folder):
			_check(str(GameData.get_entry(folder, id).get("description", "")).length() > 10, "%s %s has a description" % [folder, id])
	var expected := {"autocannon": [40, 10, 2.5], "machine_gun": [100, 9, 3.0], "aa_gun": [200, 7, 3.5], "shotgun": [7, 10, 3.0],
		"rocket_pod": [16, 2, 4.0], "lockon_rockets": [2, 2, 4.0], "laser_rockets": [3, 2, 4.0], "grenade_launcher": [8, 5, 3.0],
		"flak_burst": [10, 9, 3.0], "flak_cannon": [6, 6, 3.5], "air_bomb": [4, 2, 5.0], "sniper_cannon": [5, 8, 3.0]}
	for id in expected:
		var w := GameData.get_entry("weapons", id)
		var want: Array = expected[id]
		_check(int(w.get("magazine", 0)) == want[0] and int(w["ammo"]) / int(w["magazine"]) == want[1] and is_equal_approx(float(w["reload_time"]), want[2]), "%s: clip of %d, %d clips, %.1f s reload" % [id, want[0], want[1], want[2]])
	_check(not GameData.get_entry("weapons", "ion_cannon").has("magazine"), "the ion cannon stays single shot")
	var rows := DataTables.weapon_rows()
	_check(rows.size() == GameData.ids("weapons").size(), "one row for every weapon (%d)" % rows.size())
	var by_name := {}
	for row: Array in rows:
		_check(row.size() == DataTables.WEAPON_COLUMNS.size(), "%s fills every column" % row[0])
		by_name[row[0]] = row
	var pod: Array = by_name.get("Rocket Pod", [])
	_check(pod.size() > 11 and pod[8] == "16" and pod[9] == "2" and pod[10] == "4 s" and pod[4] == "5.00" and pod[6] == "Low", "the rocket pod's row: %s" % [pod])
	var ion: Array = by_name.get("Ion Cannon", [])
	_check(ion.size() > 11 and ion[3] == "Destroys the mech" and ion[5] == "Instant (beam)" and ion[8] == "1" and ion[9] == "6", "the ion cannon's row: %s" % [ion])
	var claw: Array = by_name.get("Claw Strike", [])
	_check(claw.size() > 11 and claw[9] == "Unlimited", "melee never runs out")
	var equipment := DataTables.simple_rows("equipment")
	_check(equipment.size() == GameData.ids("equipment").size() and equipment[-1][0] == "No equipment", "every piece of equipment, none last")
	_check(DataTables.simple_rows("perks").size() == GameData.ids("perks").size(), "every perk")
	# The button is on the Manage mechs page, and opens the tables.
	var menu: Control = load("res://scenes/loadout_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var button: Button = menu.find_child("DataTablesButton", true, false)
	_check(button != null and button.text == "Data tables", "the Manage mechs page has a Data tables button")
	if button != null:
		var row := button.get_parent()
		var feedback_index := -1
		for child in row.get_children():
			if child is Button and (child as Button).text == "Feedback":
				feedback_index = child.get_index()
		_check(feedback_index > button.get_index(), "left of Feedback")
		button.pressed.emit()
		await process_frame
		var tables := root.find_children("*", "DataTables", true, false)
		_check(tables.size() == 1, "pressing it opens the tables")
		var tabs := (tables[0] as Node).find_children("*", "TabContainer", true, false) if not tables.is_empty() else []
		_check(not tabs.is_empty() and (tabs[0] as TabContainer).get_tab_count() == 4, "with Weapons, Equipment, Perks and Upgrades tabs")
	var main: Control = load("res://scenes/main_menu.tscn").instantiate() if ResourceLoader.exists("res://scenes/main_menu.tscn") else null
	if main != null:
		root.add_child(main)
		await process_frame
		_check(main.find_child("DataTablesButton", true, false) == null, "only on the Manage mechs page")
	print("data_tables_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
