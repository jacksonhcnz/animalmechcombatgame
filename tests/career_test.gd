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
	_shop()
	_fresh()
	_leagues()
	_fresh()
	_playoffs()
	_fresh()
	_pyramid()
	_fresh()
	_old_save()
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
	_check(win["prize"] == 1000 and win["team_cut"] == 400 and win["paid"] == 600, "a win pays 1,000 CR: 400 to the team, 600 to you")
	_check(loss["prize"] == 250 and loss["team_cut"] == 100 and loss["paid"] == 150, "a loss pays 250 CR: 100 to the team, 150 to you")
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
	_check(int(done["w"]) == 9 and int(done["l"]) == 1 and int(done["position"]) == 1 and int(done["earned"]) >= 600 * 9, "season 1 is filed: 9-1, 1st, at least 5,400 CR (with the playoffs): %d" % int(done["earned"]))
	_check(done["playoffs"] == "champion" and done["champion"] == Career.my_team_id(), "and winning every playoff match takes the title")
	_check(int(data["contract"]["seasons_left"]) == 2 and not Career.contract_expired(), "the contract has 2 seasons left")
	_check(data["league"] == "regional" and done["moved"] == "up" and done["league"] == "scrap", "1st place: promoted to the Regional Circuit")
	for season in 2:
		while not Career.season_over():
			Career.record_result(false, [0, 3], 0, 3)
		Career.finish_season()
	_check(Career.contract_expired(), "after 3 seasons the contract has run out")
	_check(Career.current()["seasons_done"][1]["moved"] == "down" and Career.current()["league"] == "scrap", "losing every match drops you back to the Scrap League")
	_check(Career.current()["seasons_done"][2]["moved"] == "stay", "and the bottom league has no further to fall")
	Career.renew()
	_check(int(Career.current()["contract"]["seasons_left"]) == 3, "re-signing gives 3 more seasons")
	Career.retire()
	_check(not Career.has_career() and not FileAccess.file_exists(_file), "retiring deletes the career")


func _shop() -> void:
	Career.start("Vex", "pterodactyl", 3)
	_check(Career.owns("weapon", "machine_gun") and not Career.owns("weapon", "shotgun") and Career.owns("equipment", "none"), "your starter's gear is yours: the pterodactyl's machine guns")
	var items := Career.shop_items()
	_check(items.size() == (Career.table()["shop"]["items"] as Array).size(), "the shop lists everything it sells")
	var by_id := {}
	for item: Dictionary in items:
		by_id["%s/%s" % [item["kind"], item["id"]]] = item
	_check(by_id["weapon/autocannon"]["unlocked"] and not by_id["weapon/aa_gun"]["unlocked"], "Scrap League gear is for sale; Regional Circuit gear is locked")
	_check(by_id["weapon/machine_gun"]["owned"] and by_id["weapon/machine_gun"]["equipped"], "it knows what you own and carry")
	_check(not by_id["equipment/sniper_rifle"]["usable"] and by_id["equipment/air_bomb"]["usable"], "and what your mech can't use (the raptor's rifle)")
	_check(Career.buy("weapon", "autocannon") == "You need 2500 more CR.", "no credits, no sale")
	Career.current()["credits"] = 4000
	_check(Career.buy("weapon", "aa_gun") == "Unlocks in the Regional Circuit.", "locked gear can't be bought yet")
	_check(Career.buy("weapon", "machine_gun") == "You already own it.", "nor what you already own")
	_check(Career.buy("weapon", "autocannon") == "" and int(Career.current()["credits"]) == 1500 and Career.owns("weapon", "autocannon") and int(Career.current()["spent"]) == 2500, "buying takes the price and the gun is yours")
	Career.reset()
	_check(Career.owns("weapon", "autocannon") and int(Career.current()["credits"]) == 1500, "and it's saved")
	_check(Career.set_loadout({"primary": "autocannon", "secondary": "shotgun", "equipment": "none", "perk": "none"}).begins_with("You don't own"), "you can only fit gear you own")
	_check(Career.set_loadout({"primary": "autocannon", "secondary": "machine_gun", "equipment": "none", "perk": "none"}) == "" and Career.current()["loadout"]["primary"] == "autocannon", "fitting the autocannon")
	_check(Career.sell("weapon", "autocannon") == "Take it off your mech first.", "what's on your mech can't be sold")
	Career.current()["credits"] = 50000
	Career.current()["owned"]["weapon"].append("ion_cannon")
	_check(Career.set_loadout({"primary": "ion_cannon", "secondary": "ion_cannon", "equipment": "none", "perk": "none"}) == "" and Career.current()["loadout"]["secondary"] == "ion_cannon", "a two-slot gun fills both gun slots")
	Career.set_loadout({"primary": "machine_gun", "secondary": "machine_gun", "equipment": "none", "perk": "none"})
	var before := int(Career.current()["credits"])
	_check(Career.sell("weapon", "autocannon") == "" and int(Career.current()["credits"]) == before + 1250 and not Career.owns("weapon", "autocannon"), "selling gives back half the price")
	_check(Career.sell("weapon", "autocannon") == "You don't own it.", "and it's gone")
	Career.retire()


func _leagues() -> void:
	Career.start("Vex", "lion", 21)
	var t := Career.table()
	_check(Career.leagues().map(func(l: Dictionary) -> String: return l["id"]) == ["scrap", "regional", "pro", "championship"], "four leagues, Scrap League to Championship")
	_check(Career.outcome_for(1) == "up" and Career.outcome_for(2) == "up" and Career.outcome_for(3) == "stay" and Career.outcome_for(7) == "stay" and Career.outcome_for(8) == "stay", "in the Scrap League the top two go up and nobody goes down")
	var regional_gun := {}
	for item: Dictionary in Career.shop_items():
		if item["id"] == "aa_gun":
			regional_gun = item
	_check(not regional_gun["unlocked"], "Regional Circuit gear is locked in the Scrap League")
	while not Career.season_over():
		Career.record_result(true, [3, 0], 1, 0)
	Career.finish_season()
	_check(Career.league()["name"] == "Regional Circuit" and Career.payout(true)["prize"] == 3000, "promoted: Regional Circuit prizes (3,000 CR a win)")
	var opponents := {}
	for fixture: Dictionary in Career.season()["schedule"]:
		opponents[fixture["opponent"]] = true
	_check(opponents.has("granite_guard") and not opponents.has("rustbucket"), "against the Regional Circuit's teams")
	var roster := Career.match_roster(Career.next_fixture())
	_check(roster[0]["loadout"]["equipment"] == "armor_plating" and roster[0]["level"] == "normal", "your teammates are kitted out for the league")
	for item: Dictionary in Career.shop_items():
		if item["id"] == "aa_gun":
			regional_gun = item
	_check(regional_gun["unlocked"], "and the shop sells the Regional Circuit's gear")
	_check(Career.outcome_for(7) == "down" and Career.outcome_for(8) == "down" and Career.outcome_for(6) == "stay", "here the bottom two go down")
	Career.place_in("championship")
	_check((Career.season()["standings"] as Dictionary).size() == 6 and (Career.season()["schedule"] as Array).size() == 10, "the Championship: 6 teams, still 10 matches")
	Career.record_result(true, [3, 0], 0, 0)
	var wins := 0
	for id: String in Career.season()["standings"]:
		wins += int(Career.season()["standings"][id]["w"])
	_check(wins == 3, "with the other four teams playing each other (two games a round)")
	_check(Career.outcome_for(1) == "stay" and Career.outcome_for(5) == "down", "no promotion from the top league, but the bottom two go down")
	_check(Career.match_roster(Career.next_fixture())[0]["level"] == "hard" and Career.payout(true)["prize"] == 20000, "Championship teammates fly hard, and a win pays 20,000 CR")
	Career.retire()


func _playoffs() -> void:
	Career.start("Vex", "lion", 31)
	for i in 10:
		Career.record_result(true, [3, 0], 1, 0)
	_check(Career.regular_over() and not Career.season_over(), "after 10 league matches the playoffs come")
	var p := Career.playoffs()
	var seeds: Array = p["seeds"]
	_check(seeds.size() == 4 and seeds[0] == Career.my_team_id(), "the top four, you first")
	_check(p["semis"][0] == [seeds[0], seeds[3]] and p["semis"][1] == [seeds[1], seeds[2]], "1st plays 4th and 2nd plays 3rd")
	_check(str(p["semi_winners"][1]) != "" and str(p["semi_winners"][0]) == "", "the other semi-final is worked out; yours is to play")
	var semi := Career.next_fixture()
	_check(semi["playoff"] == "semi" and semi["opponent"] == seeds[3], "your semi-final is against 4th")
	_check(Career.payout(true, false, "semi")["prize"] == 2000, "playoff matches pay double")
	var credits := int(Career.current()["credits"])
	Career.record_result(true, [3, 1], 2, 0)
	var final := Career.next_fixture()
	_check(final["playoff"] == "final" and final["opponent"] == p["semi_winners"][1], "winning it takes you to the final, against the other winner")
	_check(int(Career.current()["credits"]) == credits + 1200, "the semi-final paid 2,000 CR before the team's cut")
	var title := Career.payout(true, false, "final")
	_check(title["prize"] == 2000 + 5000 and title["title_bonus"] == 5000, "the final pays double, plus a 5,000 CR title bonus")
	var standings_before: Dictionary = (Career.season()["standings"] as Dictionary).duplicate(true)
	Career.record_result(true, [3, 2], 1, 1)
	_check(Career.season_over() and Career.playoff_finish() == "champion", "winning the final: league champions")
	_check(Career.season()["standings"] == standings_before, "the playoffs don't change the league table")
	_check(bool(Career.current()["last"]["title_bonus"] == 5000), "the title bonus is recorded")
	Career.finish_season()
	_check(Career.current()["seasons_done"][0]["playoffs"] == "champion", "and filed with the season")
	# Losing a semi-final ends your playoffs, and the rest are worked out.
	for i in 10:
		Career.record_result(i < 9, [3, 0], 1, 0)
	if Career.playoff_finish() == "":
		Career.record_result(false, [1, 3], 0, 2)
	_check(Career.season_over() and Career.playoff_finish() == "semi" and str(Career.playoffs()["champion"]) != "" and Career.next_fixture().is_empty(), "lose the semi-final: out, and someone else is champion")
	Career.retire()
	# Missing the top four: the playoffs are all worked out.
	Career.start("Vex", "lion", 32)
	for i in 10:
		Career.record_result(false, [0, 3], 0, 3)
	_check(Career.season_over() and Career.playoff_finish() == "none" and str(Career.playoffs()["champion"]) != "", "miss the top four and the playoffs play out without you")
	Career.retire()


func _pyramid() -> void:
	Career.start("Vex", "lion", 41)
	var sizes := {}
	var everyone := {}
	for league_id: String in Career.rosters():
		sizes[league_id] = (Career.rosters()[league_id] as Array).size()
		for id in Career.rosters()[league_id]:
			everyone[id] = true
	_check(sizes == {"scrap": 8, "regional": 8, "pro": 8, "championship": 6} and everyone.size() == 30, "30 teams: 8 a league, 6 in the Championship, yours in the Scrap League")
	_check(Career.league_teams("pro")[0]["id"] == "apex" and Career.team_level(Career.team("rustbucket"), "pro") == "hard", "computer teams fly at least their league's level")
	while not Career.season_over():
		Career.record_result(true, [3, 0], 1, 0)
	var table := Career.standings()
	var second: String = table[1]["team"]
	var seventh: String = table[6]["team"]
	Career.finish_season()
	var r := Career.rosters()
	_check((r["regional"] as Array).has(Career.my_team_id()) and (r["regional"] as Array).has(second), "you and 2nd place go up together")
	_check((r["scrap"] as Array).has(seventh) and (r["scrap"] as Array).size() == 8, "7th stays put (there's no lower league)")
	var came_down := 0
	for id in r["scrap"]:
		if Career.team(str(id)) in Career.leagues()[1]["teams"]:
			came_down += 1
	_check(came_down == 2, "two Regional Circuit teams came down to the Scrap League")
	var all_sizes := {}
	for league_id: String in r:
		all_sizes[league_id] = (r[league_id] as Array).size()
	_check(all_sizes == {"scrap": 8, "regional": 8, "pro": 8, "championship": 6}, "every league keeps its size")
	var froms := Career.joined().map(func(e: Dictionary) -> String: return e["from"])
	_check(froms.size() == 3 and froms.count("pro") == 2 and froms.count("scrap") == 1, "three teams joined your new league: 2nd place with you, and two down from the Pro Division (%s)" % [froms])
	Career.reset()
	_check((Career.rosters()["regional"] as Array).has(Career.my_team_id()), "the line-ups are saved")
	Career.retire()


## A career saved before the shop came in still loads, owning what its mech carries.
func _old_save() -> void:
	Career.start("Vex", "lion", 4)
	var data := Career.current().duplicate(true)
	data.erase("owned")
	data.erase("spent")
	data.erase("rosters")
	data.erase("joined")
	var file := FileAccess.open(_file, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	Career.reset()
	_check(Career.owns("weapon", "machine_gun") and Career.owns("weapon", "shotgun") and int(Career.current()["spent"]) == 0, "a 0.27 career loads, owning its mech's gear")
	_check((Career.rosters()["scrap"] as Array).has(Career.my_team_id()) and (Career.rosters()["scrap"] as Array).size() == 8, "and gets the league line-ups, with your team in its league")
	Career.retire()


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
	(hub.find_child("OpenShop", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == "Shop" and hub.find_child("Buy_weapon_autocannon", true, false) != null, "the garage opens the shop")
	(hub.find_child("Buy_weapon_autocannon", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.owns("weapon", "autocannon") and hub.find_child("Sell_weapon_autocannon", true, false) != null and "Bought" in (hub.find_child("Notice", true, false) as Label).text, "buying there: the card turns to Sell")
	(hub.find_child("CloseShop", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	var pick := hub.find_child("Pick_primary", true, false) as OptionButton
	var index := -1
	for i in pick.item_count:
		if pick.get_item_metadata(i) == "autocannon":
			index = i
	_check(index >= 0, "back in the garage the autocannon can be picked")
	pick.select(index)
	pick.item_selected.emit(index)
	await process_frame
	await process_frame
	_check(Career.current()["loadout"]["primary"] == "autocannon", "and picking it fits it to your mech")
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
