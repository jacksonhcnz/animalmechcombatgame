extends SceneTree
## Story mode (Career): the data file, starting a career (Mk I starter, rookie contract), the
## season's fixtures, prize money split by the contract, the league table with the other teams'
## matches, saving and loading, finishing seasons and renewing, retiring; a career match kept apart
## from online play (its own pilots, no stats or weapon XP, no next match); playing one through the
## match scene to its payout and back to the hub, and forfeiting; and the hub screens. Run with:
##   godot --headless --path . --script tests/career_test.gd

var _checks := 0
var _failures := 0
var _file := "user://career_test/career.json"


func _initialize() -> void:
	create_timer(240.0).timeout.connect(func() -> void:
		printerr("FAIL: career test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _fresh() -> void:
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)
	Career.reset()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_file.get_base_dir())
	Career.path = _file
	_fresh()
	_data()
	_start()
	_money_and_table()
	_seasons()
	_fresh()
	await _session()
	_fresh()
	await _match_scene()
	_fresh()
	await _forfeit()
	_fresh()
	await _hub()
	_fresh()
	print("career_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _data() -> void:
	var problems := Career.validate()
	_check(problems.is_empty(), "career.json is valid: %s" % ", ".join(problems))
	_check(GameData.validate_all().is_empty(), "and the game's data check includes it")
	var t := Career.table()
	_check(int(t["season_matches"]) == 10, "a season (a contract year) is 10 matches")
	_check((t["starters"] as Dictionary).keys() == ["lion", "velociraptor", "pterodactyl"], "all three mechs are starters")
	_check(float(t["rookie_contract"]["team_cut"]) == 0.4 and int(t["rookie_contract"]["seasons"]) == 3, "the rookie contract: 3 seasons, 40% team cut")
	_check((t["leagues"][0]["teams"] as Array).size() == 7, "the Scrap League has 7 other teams (8 with yours)")


func _start() -> void:
	_check(not Career.has_career(), "no career to begin with")
	Career.start("Vex", "velociraptor", 42)
	var data := Career.current()
	_check(Career.has_career() and FileAccess.file_exists(_file), "starting one saves it")
	_check(data["pilot"] == "Vex" and data["mech"] == "velociraptor", "with your name and starter")
	_check(data["loadout"]["primary"] == "shotgun" and data["loadout"]["secondary"] == "machine_gun" and data["loadout"]["equipment"] == "none", "and its Mk I loadout: %s" % data["loadout"])
	_check(int(data["credits"]) == 0, "no credits yet")
	_check(int(data["contract"]["seasons_left"]) == 3 and float(data["contract"]["team_cut"]) == 0.4, "signed to the rookie contract")
	_check(Career.my_team()["name"] == "Cinder Valley Mechworks", "with Cinder Valley Mechworks")
	var schedule: Array = Career.season()["schedule"]
	_check(schedule.size() == 10, "season 1 has 10 fixtures")
	var met := {}
	for fixture: Dictionary in schedule:
		met[fixture["opponent"]] = true
	_check(met.size() == 7, "you meet every team in the league at least once")
	var maps := {}
	for fixture: Dictionary in schedule:
		maps[fixture["map"]] = true
	_check(maps.size() == 3, "on all three maps")
	_check((Career.season()["standings"] as Dictionary).size() == 8, "the table has 8 teams")
	var again: Array = (Career.season()["schedule"] as Array).duplicate(true)
	Career.reset()
	_check(Career.has_career() and Career.season()["schedule"] == again, "it loads back the same")
	var roster := Career.match_roster(Career.next_fixture())
	var ours := roster.filter(func(e: Dictionary) -> bool: return int(e["team"]) == 1)
	var theirs := roster.filter(func(e: Dictionary) -> bool: return int(e["team"]) == 2)
	var them := Career.team(str(Career.next_fixture()["opponent"]))
	_check(ours.size() == 2 and ours[0]["name"] == "Rook Hale" and ours[1]["name"] == "Pip Navarro", "your two teammates fly with you")
	_check(theirs.size() == 3 and theirs.map(func(e: Dictionary) -> String: return e["mech"]) == them["mechs"] and theirs[0]["level"] == them["level"], "against the other team's own pilots, mechs and skill")


func _money_and_table() -> void:
	var win := Career.payout(true)
	var loss := Career.payout(false)
	var forfeit := Career.payout(false, true)
	_check(win == {"prize": 1000, "team_cut": 400, "paid": 600}, "a win pays 1,000 CR: 400 to the team, 600 to you")
	_check(loss == {"prize": 250, "team_cut": 100, "paid": 150}, "a loss pays 250 CR: 100 to the team, 150 to you")
	_check(int(forfeit["prize"]) == 0, "a forfeit pays nothing")
	var opponent := str(Career.next_fixture()["opponent"])
	var result := Career.record_result(true, [3, 1], 5, 2)
	_check(result["won"] and result["rounds"] == [3, 1] and int(result["kills"]) == 5 and int(result["paid"]) == 600, "a win is recorded with its score and pay")
	var data := Career.current()
	_check(int(data["credits"]) == 600 and int(data["earned"]) == 600 and int(data["paid_to_team"]) == 400, "credits go up by your share; the team's cut is counted")
	var table: Dictionary = Career.season()["standings"]
	_check(int(table[Career.my_team_id()]["w"]) == 1 and int(table[opponent]["l"]) == 1, "the table: your win and their loss")
	var wins := 0
	var losses := 0
	for id: String in table:
		wins += int(table[id]["w"])
		losses += int(table[id]["l"])
	_check(wins == 4 and losses == 4, "and the other six teams played each other that round (4 games)")
	_check(Career.next_fixture()["index"] == 1, "on to the second fixture")
	Career.record_result(false, [], 0, 3, true)
	_check(bool(Career.current()["last"]["forfeit"]) and int(Career.current()["credits"]) == 600, "a forfeit is a loss with no pay")
	_check(Career.standings()[Career.position() - 1]["mine"], "your place in the table points at your row")


func _seasons() -> void:
	while not Career.season_over():
		Career.record_result(true, [3, 0], 2, 0)
	_check(Career.next_fixture().is_empty() and Career.record_result(true, [3, 0], 0, 0).is_empty(), "after 10 matches the season is over")
	_check(Career.position() == 1, "9 wins out of 10 tops the table")
	Career.finish_season()
	var data := Career.current()
	_check(int(Career.season()["number"]) == 2 and (Career.season()["played"] as Array).is_empty(), "the next season starts")
	var done: Dictionary = data["seasons_done"][0]
	_check(int(done["w"]) == 9 and int(done["l"]) == 1 and int(done["position"]) == 1 and int(done["earned"]) == 600 * 9, "season 1 is filed: 9-1, 1st, 5,400 CR")
	_check(int(data["contract"]["seasons_left"]) == 2 and not Career.contract_expired(), "the contract has 2 seasons left")
	for season in 2:
		while not Career.season_over():
			Career.record_result(false, [0, 3], 0, 3)
		Career.finish_season()
	_check(Career.contract_expired(), "after 3 seasons the contract has run out")
	Career.renew()
	_check(int(Career.current()["contract"]["seasons_left"]) == 3, "re-signing gives 3 more seasons")
	Career.retire()
	_check(not Career.has_career() and not FileAccess.file_exists(_file), "retiring deletes the career")


func _session() -> void:
	Career.start("Vex", "lion", 7)
	var fixture := Career.next_fixture()
	var roster := Career.match_roster(fixture)
	var s := NetSession.new()
	root.add_child(s)
	await process_frame
	var error := s.start_offline("practice_match", {"name": "Vex", "mech": "lion", "loadout": Career.current()["loadout"]}, 3, "", str(fixture["map"]), roster)
	_check(error == OK and s.career, "a career match starts with its roster")
	var names := []
	var teams := {1: 0, 2: 0}
	for slot in s._slots.values():
		names.append(slot.pilot_name)
		teams[slot.team] += 1
	_check(names.has("Rook Hale") and names.has(roster[4]["name"]) and not names.has("Bot Ash"), "flown by the named pilots, not random bots")
	_check(teams[1] == 3 and teams[2] == 3, "three a side, you with your teammates")
	var me = s._slots[s.my_id]
	_check(not s._keeps_stats(me) and me.stats.is_empty(), "no online player stats are counted")
	_check(not me.loadout.has("upgrades"), "online weapon upgrades don't come along")
	var bot = s._slots[-3]
	_check(not s._earns_from(me, bot), "and no weapon XP is earned")
	s._end_round(1)
	s._end_round(1)
	s._end_round(1)
	_check(s.phase == NetSession.Phase.FINISHED, "three round wins finish it")
	s._phase_left = 0.0
	for i in 5:
		await physics_frame
	_check(s.phase == NetSession.Phase.FINISHED, "and it doesn't roll on to another match")
	s.free()
	Career.retire()


func _match_scene() -> void:
	Career.start("Vex", "pterodactyl", 9)
	var fixture := Career.next_fixture()
	var career := fixture.duplicate()
	career["roster"] = Career.match_roster(fixture)
	_launch(career)
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 30:
		await physics_frame
	_check(scene.session.career and scene._pause.leave_text == "Forfeit and leave", "the match scene plays it as a career match")
	_check(not scene._choice.is_open(), "with no mech-and-loadout panel")
	scene.session._end_round(1)
	scene.session._end_round(2)
	scene.session._end_round(1)
	scene.session._end_round(1)
	for i in 5:
		await process_frame
	_check(int(Career.current()["credits"]) == 600 and Career.current()["last"]["rounds"] == [3, 1], "the win is paid out and saved (3-1)")
	_check(scene.session.team_names[0] == "Cinder Valley Mechworks" and scene.session.rules.display_name == "Scrap League", "the teams and league are named on screen")
	_check(scene.session.result_text.begins_with("VICTORY 3 - 1") and "You earned 600 CR" in scene.session.result_text, "and the end screen shows what you earned: %s" % scene.session.result_text.replace("\n", " / "))
	await create_timer(7.0).timeout
	await process_frame
	_check(root.get_node_or_null("CareerHub") != null and LaunchConfig.career.is_empty(), "then it goes back to the career hub")
	await _clear_scenes()
	Career.retire()


func _forfeit() -> void:
	Career.start("Vex", "lion", 11)
	var fixture := Career.next_fixture()
	var career := fixture.duplicate()
	career["roster"] = Career.match_roster(fixture)
	_launch(career)
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 20:
		await physics_frame
	scene._leave("")
	scene.queue_free()
	await process_frame
	var last: Dictionary = Career.current()["last"]
	_check(bool(last.get("forfeit", false)) and int(Career.current()["credits"]) == 0 and Career.next_fixture()["index"] == 1, "leaving early forfeits: a loss, no pay")
	await _clear_scenes()
	Career.retire()


func _hub() -> void:
	LaunchConfig.player_name = "Vex"
	var hub: CareerHub = load("res://scenes/career_hub.tscn").instantiate()
	root.add_child(hub)
	await process_frame
	_check(hub.find_child("Choose_lion", true, false) != null and hub.find_child("Choose_pterodactyl", true, false) != null, "with no career, the hub offers the three starters")
	(hub.find_child("Choose_lion", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == "Rookie contract" and hub.find_child("SignContract", true, false) != null, "picking one shows the rookie contract")
	(hub.find_child("SignContract", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.has_career() and Career.current()["mech"] == "lion" and Career.current()["pilot"] == "Vex", "signing starts the career")
	_check(hub._title.text == "Cinder Valley Mechworks" and hub.find_child("PlayMatch", true, false) != null, "and opens the team garage with the next match")
	while not Career.season_over():
		Career.record_result(true, [3, 0], 1, 0)
	hub.render()
	await process_frame
	await process_frame
	_check(hub.find_child("NextSeason", true, false) != null and hub.find_child("PlayMatch", true, false) == null, "at the season's end it offers the next season")
	(hub.find_child("NextSeason", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(int(Career.season()["number"]) == 2 and hub.find_child("PlayMatch", true, false) != null, "which starts it")
	var retire := hub.find_child("Retire", true, false) as Button
	retire.pressed.emit()
	_check(Career.has_career(), "retiring asks twice")
	(hub.find_child("Retire", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(not Career.has_career() and hub.find_child("Choose_lion", true, false) != null, "and then starts over")
	hub.queue_free()
	await process_frame


func _launch(career: Dictionary) -> void:
	var data := Career.current()
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.host = {}
	LaunchConfig.ruleset_id = str(Career.table()["ruleset"])
	LaunchConfig.team_size = 3
	LaunchConfig.map = str(career["map"])
	LaunchConfig.mech_id = str(data["mech"])
	LaunchConfig.loadout = data["loadout"]
	LaunchConfig.player_name = "Vex"
	career["team_names"] = [str(Career.my_team()["name"]), str(Career.team(str(career["opponent"]))["name"])]
	career["title"] = "Scrap League"
	LaunchConfig.career = career


func _clear_scenes() -> void:
	for child in root.get_children():
		if child is MatchScene or child is CareerHub:
			child.queue_free()
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
