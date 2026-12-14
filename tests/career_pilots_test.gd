extends SceneTree
## Story mode's computer pilots: records that last, pilots who get better or worse with results, and
## managers who drop whoever is costing them games. Run with:
##   godot --headless --path . --script tests/career_pilots_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	Career.path = "user://test_career_pilots.json"
	Career.reset()
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _run() -> void:
	await process_frame
	_check(CareerPilots.validate().is_empty(), "the managers data is valid: %s" % [CareerPilots.validate()])
	_test_records()
	_test_form()
	_test_managers()
	_test_my_team()
	_test_season()
	_test_old_save()
	_test_view()
	Career.retire()
	DirAccess.remove_absolute(Career.path)
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_records() -> void:
	Career.start("Vex", "lion", 7)
	var first: Dictionary = (Career.current()["pilots"] as Dictionary).duplicate(true)
	_check(first.size() >= 24 and first.has("Rook Hale") and first.has("Grit"), "every pilot has a record (%d)" % first.size())
	Career.start("Vex", "lion", 7)
	_check(Career.current()["pilots"] == first, "the same career makes the same pilots")
	Career.reset()
	_check(CareerPilots.rating("Grit") == PilotMind.rating(first["Grit"]["traits"]), "records are saved with the career")
	var roster := Career.match_roster(Career.next_fixture())
	_check(roster.all(func(e: Dictionary) -> bool: return (e["traits"] as Dictionary).size() == PilotMind.trait_ids().size() and str(e["style"]) != ""), "they bring their traits and style to a match")
	_check(roster[0]["style"] == "wingman", "a steady teammate flies as a wingman")


func _test_form() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var up := CareerPilots.rating("Grit")
	var down := CareerPilots.rating("Anvil")
	for i in 12:
		CareerPilots.played("Grit", true, 4, 1, rng)
		CareerPilots.played("Anvil", false, 0, 3, rng)
	_check(CareerPilots.rating("Grit") > up + 4, "a pilot who keeps winning gets better (%d to %d)" % [up, CareerPilots.rating("Grit")])
	_check(CareerPilots.rating("Anvil") < down, "one who keeps losing gets worse (%d to %d)" % [down, CareerPilots.rating("Anvil")])
	_check(float(CareerPilots.record("Grit")["form"]) > 0.5 and float(CareerPilots.record("Anvil")["form"]) < -0.5, "and it shows in their form")
	_check(int(CareerPilots.record("Grit")["w"]) == 12 and int(CareerPilots.record("Anvil")["deaths"]) == 36, "their numbers are kept")
	_check(Career.current()["pilot_news"].any(func(n: Dictionary) -> bool: return n["kind"] == "style" and n["name"] == "Anvil"), "a long losing run makes a pilot change how they fight")


func _test_managers() -> void:
	Career.start("Vex", "lion", 7)
	for name: String in CareerPilots.lineup("ironhide"):
		CareerPilots.record(name)["form"] = 0.2
	for i in 10:
		CareerPilots._review("ironhide", false)
	_check(CareerPilots.lineup("ironhide").has("Forge"), "a losing run with nobody to blame costs nobody their seat")
	CareerPilots.record("Forge")["form"] = -0.8
	_check(CareerPilots.costing("ironhide") == "Forge", "the manager sees who is costing them games")
	Career.current()["runs"]["ironhide"] = 0
	CareerPilots._review("ironhide", false)
	_check(CareerPilots.lineup("ironhide").has("Forge"), "one loss isn't enough")
	var tries := 0
	while CareerPilots.lineup("ironhide").has("Forge") and tries < 40:
		(Career.current()["season"]["played"] as Array).append({})  # the roll differs match by match
		CareerPilots._review("ironhide", false)
		tries += 1
	_check(not CareerPilots.lineup("ironhide").has("Forge") and CareerPilots.lineup("ironhide").size() == 3, "after a run of them the pilot is dropped and someone signed")
	_check((Career.current()["free_agents"] as Array).has("Forge"), "and is free to be signed elsewhere")
	_check(not CareerPilots.headlines(1).is_empty() and CareerPilots.headlines(1)[0].contains("Forge"), "it makes the news: %s" % [CareerPilots.headlines(1)])


func _test_my_team() -> void:
	Career.start("Vex", "lion", 7)
	var fixture := Career.next_fixture()
	var results := {}
	for entry: Dictionary in Career.match_roster(fixture):
		results[entry["name"]] = {"kills": 5 if entry["name"] == "Rook Hale" else 0, "deaths": 3}
	Career.record_result(false, [1, 3], 0, 3, false, {}, results)
	_check(int(CareerPilots.record("Rook Hale")["kills"]) == 5 and int(CareerPilots.record("Rook Hale")["l"]) == 1, "your teammates' matches go on their records")
	CareerPilots.record("Pip Navarro")["form"] = -0.9
	var fresh := CareerPilots.drop(Career.my_team_id(), "Pip Navarro")
	var names := Career.teammates().map(func(m: Dictionary) -> String: return m["name"])
	_check(fresh != "" and names.has(fresh) and not names.has("Pip Navarro"), "your own manager can drop a teammate (%s)" % [names])
	_check(Career.match_roster(Career.next_fixture())[1]["name"] == fresh, "and the new one flies the next match")


func _test_season() -> void:
	Career.start("Vex", "lion", 11)
	for season in 3:
		while not Career.next_fixture().is_empty():
			Career.record_result(false, [0, 3], 0, 3)
		Career.finish_season()
		if Career.awaiting_offers():
			Career.sign(0)
	var seen := {}
	var doubled: Array = []
	var full := true
	for team_id: String in Career.current()["lineups"]:
		if team_id == Career.my_team_id():
			continue
		full = full and CareerPilots.lineup(team_id).size() == 3
		for name: String in CareerPilots.lineup(team_id):
			if seen.has(name):
				doubled.append(name)
			seen[name] = true
	for mate: Dictionary in Career.current()["crew"]:
		if seen.has(mate["name"]):
			doubled.append(mate["name"])
	for name: String in Career.current()["free_agents"]:
		if seen.has(name):
			doubled.append(name)
	_check(full, "after three seasons every team still has three pilots")
	_check(doubled.is_empty(), "and nobody is in two places (%s)" % [doubled])
	_check((Career.current()["pilot_news"] as Array).any(func(n: Dictionary) -> bool: return n["kind"] == "dropped"), "some pilots were dropped along the way")


func _test_old_save() -> void:
	Career.start("Vex", "lion", 7)
	for key in ["pilots", "lineups", "free_agents", "runs", "pilot_news"]:
		Career.current().erase(key)
	Career.save()
	Career.reset()
	_check(CareerPilots.lineup("rustbucket").size() == 3 and (Career.current()["pilots"] as Dictionary).size() >= 24, "a career from before gets its pilots")


func _test_view() -> void:
	var view := PilotsView.open(root)
	_check(view.find_child("Pilot_Rook Hale", true, false) != null and view.find_child("Pilot_Grit", true, false) != null, "the Pilots screen lists your teammates and the other teams' pilots")
	view.free()
