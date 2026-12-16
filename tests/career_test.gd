extends SceneTree
## Story mode (Career): the data file, starting a career (Mk I starter, rookie contract), the
## season's fixtures, prize money split by the contract, the league table with the other teams'
## matches, saving and loading, finishing seasons and renewing, retiring; a career match kept apart
## from online play (its own pilots, no stats or inventory, no next match); playing one through the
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
	_repairs()
	_fresh()
	await _part_upgrades()
	_fresh()
	await _contracts()
	_fresh()
	await _contract_drama()
	_fresh()
	await _step6_rest()
	_fresh()
	await _teammates()
	_fresh()
	await _events()
	_fresh()
	_elements()
	_old_guns()
	_fresh()
	_old_save()
	_fresh()
	await _session()
	_fresh()
	await _careful_ai()
	_fresh()
	await _match_scene()
	_fresh()
	await _forfeit()
	_fresh()
	await _hub()
	_fresh()
	await _pilots()
	Career.path = _file
	Career.reset()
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
	_check(data["loadout"]["primary"] == "meridian_shotgun" and data["loadout"]["secondary"] == "meridian_smg" and data["loadout"]["equipment"] == "none", "and its Mk I loadout: %s" % data["loadout"])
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
	_check(maps.size() == (Career.table()["maps"] as Array).size(), "on every map in the rotation")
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
	_check(Career.awaiting_offers() and Career.offers()[0]["loyal"] and Career.offers()[0]["team"] == Career.my_team_id(), "and offers are on the table, your own team's first")
	var resign: Dictionary = Career.offers()[0]
	_check(Career.sign(0) == "" and int(Career.current()["contract"]["seasons_left"]) == int(resign["seasons"]) and not Career.awaiting_offers(), "re-signing gives %d more seasons" % int(resign["seasons"]))
	Career.retire()
	_check(not Career.has_career() and not FileAccess.file_exists(_file), "retiring deletes the career")


func _shop() -> void:
	Career.start("Vex", "pterodactyl", 3)
	_check(Career.guns().size() == 2 and Career.gun_in("primary")["type"] == "smg" and Career.gun_in("secondary")["type"] == "smg" and Career.owns("equipment", "none"), "your starter's gear is yours: the pterodactyl's two SMGs")
	var items := Career.shop_items()
	_check(items.size() == (Career.table()["shop"]["items"] as Array).size(), "the shop lists everything it sells")
	var by_id := {}
	for item: Dictionary in items:
		by_id["%s/%s" % [item["kind"], item["id"]]] = item
	_check(by_id["equipment/smoke_screen"]["unlocked"] and not by_id["equipment/booster"]["unlocked"], "Scrap League gear is for sale; Regional Circuit gear is locked")
	_check(items.filter(func(i: Dictionary) -> bool: return i["kind"] == "weapon").map(func(i: Dictionary) -> String: return i["id"]) == ["side_blades", "energy_shield"], "the only weapons on the shelf are blades and the shield: guns come from the gun market")
	_check(by_id["equipment/air_bomb"]["usable"], "and what your mech can use")
	_check(Career.buy("equipment", "smoke_screen") == "You need 1500 more CR.", "no credits, no sale")
	Career.current()["credits"] = 4000
	_check(Career.buy("equipment", "booster") == "Unlocks in the Regional Circuit.", "locked gear can't be bought yet")
	_check(Career.buy("equipment", "smoke_screen") == "" and int(Career.current()["credits"]) == 2500 and Career.owns("equipment", "smoke_screen") and int(Career.current()["spent"]) == 1500, "buying takes the price and it's yours")
	_check(Career.buy("equipment", "smoke_screen") == "You already own it.", "once")
	Career.reset()
	_check(Career.owns("equipment", "smoke_screen") and int(Career.current()["credits"]) == 2500, "and it's saved")
	var kit: Dictionary = (Career.current()["loadout"] as Dictionary).duplicate()
	kit["primary"] = "side_blades"
	_check(Career.set_loadout(kit).begins_with("You don't own"), "you can only fit gear you own")
	kit["primary"] = "kestrel_rifle"
	_check(Career.set_loadout(kit) != "", "a factory gun isn't yours to pick in story mode")
	kit["primary"] = "meridian_smg"
	kit["equipment"] = "smoke_screen"
	_check(Career.set_loadout(kit) == "" and Career.current()["loadout"]["equipment"] == "smoke_screen" and not Career.gun_in("primary").is_empty(), "fitting the smoke screen keeps your guns")
	_check(Career.sell("equipment", "smoke_screen") == "Take it off your mech first.", "what's on your mech can't be sold")
	Career.current()["owned"]["weapon"].append("side_blades")
	kit["primary"] = "side_blades"
	kit["equipment"] = "none"
	_check(Career.set_loadout(kit) == "" and Career.gun_in("primary").is_empty() and not Career.gun_in("secondary").is_empty(), "blades take a gun's place in a slot")
	_check(Career.guns().size() == 2, "and the gun goes back in the locker")
	var before := int(Career.current()["credits"])
	_check(Career.sell("equipment", "smoke_screen") == "" and int(Career.current()["credits"]) == before + 750 and not Career.owns("equipment", "smoke_screen"), "selling gives back half the price")
	_check(Career.sell("equipment", "smoke_screen") == "You don't own it.", "and it's gone")
	Career.retire()


func _leagues() -> void:
	Career.start("Vex", "lion", 21)
	var t := Career.table()
	_check(Career.leagues().map(func(l: Dictionary) -> String: return l["id"]) == ["scrap", "regional", "pro", "championship"], "four leagues, Scrap League to Championship")
	_check(Career.outcome_for(1) == "up" and Career.outcome_for(2) == "up" and Career.outcome_for(3) == "stay" and Career.outcome_for(7) == "stay" and Career.outcome_for(8) == "stay", "in the Scrap League the top two go up and nobody goes down")
	var regional_gun := {}
	for item: Dictionary in Career.shop_items():
		if item["id"] == "booster":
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
	_check(roster[0]["loadout"]["equipment"] == "armor_plating" and Career.teammate_level() == "normal" and roster[0]["level"] == Career.mate_level(Career.teammates()[0]), "your teammates are kitted out for the league, at their own skill")
	for item: Dictionary in Career.shop_items():
		if item["id"] == "booster":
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


func _repairs() -> void:
	Career.start("Vex", "lion", 51)
	_check(Career.overall_condition() == 1.0 and Career.can_play() and int(Career.service("repair_share", 0.0) * 100) == 50, "a new mech is like new, and the rookie contract has the team pay half of repairs")
	Career.record_result(false, [1, 3], 0, 3, false, {"torso": 0.0, "leg_fl": 0.5, "head": 0.9, "tail": 1.0})
	_check(Career.condition_of("torso") == 0.0 and Career.condition_of("leg_fl") == 0.5 and Career.condition_of("tail") == 1.0, "damage carries over from the match")
	_check(not Career.can_play() and Career.destroyed_parts() == ["torso"], "a destroyed part has to be fixed before the next match")
	Career.record_result(false, [1, 3], 0, 3, false, {"leg_fl": 0.8})
	_check(Career.condition_of("leg_fl") == 0.5, "parts keep the worst damage, not the best")
	var torso := Career.repair_cost("torso")
	_check(torso["full"] == 250 and torso["team"] == 125 and torso["you"] == 125 and torso["replace"] == 200, "rebuilding the destroyed torso: 250 CR, half from the team; a new one is 200 CR, all yours: %s" % torso)
	var leg_half := int(Career.repair_cost("leg_fl")["full"])
	Career.current()["condition"]["leg_fl"] = 0.75
	var leg_quarter := int(Career.repair_cost("leg_fl")["full"])
	Career.current()["condition"]["leg_fl"] = 0.5
	_check(leg_half > leg_quarter * 2 and leg_quarter > 0, "twice the damage costs more than twice as much (%d vs %d CR)" % [leg_half, leg_quarter])
	Career.current()["credits"] = 0
	_check(Career.repair("leg_fl").begins_with("You need"), "ordinary repairs need the credits")
	_check(Career.repair("torso") == "" and int(Career.current()["credits"]) == -125 and Career.can_play(), "but a destroyed part is fixed on the team's credit: you owe 125 CR")
	_check(Career.condition_of("torso") == 1.0, "and it's back to 100%")
	_check(Career.buy("equipment", "smoke_screen").begins_with("You need"), "in debt, the shop waits")
	Career.record_result(true, [3, 0], 2, 0, false, {"pod_l": 0.0})
	_check(int(Career.current()["credits"]) == -125 + 600, "the next prize pays the debt off first")
	var replace_price := int(Career.repair_cost("pod_l")["replace"])
	var before := int(Career.current()["credits"])
	_check(Career.replace("pod_l") == "" and int(Career.current()["credits"]) == before - replace_price and Career.condition_of("pod_l") == 1.0, "replacing a destroyed gun pod: a new one at full price")
	_check(Career.replace("leg_fl") == "Only destroyed parts are replaced.", "only destroyed parts are replaced")
	Career.current()["credits"] = 5000
	var bill := Career.repair_all_cost()
	_check(Career.repair_all() == 2 and Career.overall_condition() == 1.0 and int(Career.current()["credits"]) == 5000 - bill, "repair everything: the leg and head, for %d CR" % bill)
	Career.current()["condition"]["torso"] = 0.0
	Career.place_in("regional")
	_check(Career.repair_cost("torso")["full"] == 625, "repairs cost more in higher leagues (Regional Circuit: x2.5)")
	Career.retire()


func _part_upgrades() -> void:
	_check(PartUpgrades.tracks().size() == 5, "five upgrade tracks")
	var lion := Loadout.apply(GameData.get_entry("mechs", "lion"), {})
	_check(PartUpgrades.apply(lion, {}) == lion, "no levels leave the mech as it is")
	var tuned := PartUpgrades.apply(lion, {"armour": 2, "actuators": 1, "servos": 1, "reactor": 1, "fire_control": 1})
	_check(is_equal_approx(float(tuned["base"]["armor"]), float(lion["base"]["armor"]) * 1.16), "armour 2: +16% armour")
	_check(is_equal_approx(float(tuned["base"]["speed"]), float(lion["base"]["speed"]) * 1.04) and is_equal_approx(float(tuned["base"]["jump_speed"]), float(lion["base"]["jump_speed"]) * 1.04), "actuators 1: +4% speed and jump")
	_check(is_equal_approx(float(tuned["base"]["turn_rate"]), float(lion["base"]["turn_rate"]) * 1.08) and is_equal_approx(float(tuned["aim_mult"]), 1.08), "servos 1: +8% turning and aim")
	_check(float(tuned["base"]["jump_cooldown"]) < float(lion["base"]["jump_cooldown"]) and is_equal_approx(float(tuned["energy_mult"]), 1.12), "reactor 1: faster jump recharge, bigger boost tank")
	_check(is_equal_approx(float(tuned["spread_mult"]), 0.92) and is_equal_approx(float(tuned["lock_mult"]), 0.9), "fire control 1: -8% spread, -10% lock-on time")
	_check(PartUpgrades.describe("armour", 2) == "+16% armour" and PartUpgrades.describe("fire_control", 1) == "-8% spread, -10% lock-on time", "the garage describes them: %s" % PartUpgrades.describe("fire_control", 1))
	_check(PartUpgrades.all_at(9)["servos"] == 3 and PartUpgrades.all_at(0).is_empty(), "a league level is capped at each track's top")
	# Upgrades show on the mech.
	var lion_parts: Array = GameData.get_entry("mechs", "lion")["parts"]
	var torso: Dictionary = lion_parts.filter(func(p: Dictionary) -> bool: return p["id"] == "torso")[0]
	var head: Dictionary = lion_parts.filter(func(p: Dictionary) -> bool: return p["id"] == "head")[0]
	var leg: Dictionary = lion_parts.filter(func(p: Dictionary) -> bool: return p["id"] == "leg_fl")[0]
	_check(UpgradeLook.pieces_for(torso, {}, "hips").is_empty(), "stock parts look stock")
	_check(UpgradeLook.pieces_for(torso, {"armour": 1}, "hips").size() == 2 and UpgradeLook.pieces_for(torso, {"armour": 3}, "hips").size() == 3, "armour adds plates to the body, more at higher levels")
	_check(UpgradeLook.rear_torso(lion_parts) == "hips" and UpgradeLook.pieces_for(torso, {"reactor": 2}, "hips").is_empty() and UpgradeLook.pieces_for(lion_parts[2], {"reactor": 2}, "hips").size() == 4, "reactor exhausts go on the rearmost body part, two stacks at level 2")
	_check(UpgradeLook.pieces_for(head, {"fire_control": 1}, "hips").size() == 1 and UpgradeLook.pieces_for(head, {"fire_control": 4}, "hips").size() == 4, "fire control: an antenna, then a dish, a sensor and a second antenna")
	_check(UpgradeLook.pieces_for(leg, {"actuators": 1}, "hips").size() == 1 and UpgradeLook.pieces_for(leg, {"actuators": 4, "armour": 4}, "hips").size() == 5, "actuators put rams on the legs; top armour plates them too")
	var rules := Ruleset.load_id("standard")
	var stock := Mech.create("lion", rules)
	var built := Mech.create("lion", rules, {}, "", {"armour": 5, "reactor": 4})
	var stock_mesh := stock.find_child("Part_hips", true, false).find_child("Pieces", true, false) as MeshInstance3D
	var built_mesh := built.find_child("Part_hips", true, false).find_child("Pieces", true, false) as MeshInstance3D
	_check(built_mesh.mesh.get_faces().size() > stock_mesh.mesh.get_faces().size(), "and they're built into the mech's parts")
	_check(built.damage.part_ratio("hips") == 1.0 and built.find_child("Hitbox_hips", true, false) != null, "without changing its hitboxes")
	stock.free()
	built.free()
	Career.start("Vex", "lion", 61)
	_check(Career.upgrade_levels().is_empty() and Career.upgrade_tracks()[0]["level"] == 0, "a new career starts on stock parts")
	_check(Career.buy_upgrade("armour").begins_with("You need"), "upgrades cost credits")
	Career.current()["credits"] = 10000
	_check(Career.buy_upgrade("armour") == "" and Career.upgrade_level("armour") == 1 and int(Career.current()["credits"]) == 8500 and int(Career.current()["spent"]) == 1500, "armour 1 for 1,500 CR")
	_check(Career.buy_upgrade("armour") == "" and Career.upgrade_level("armour") == 2, "armour 2 for 3,000 CR")
	_check(Career.buy_upgrade("armour") == "The next level unlocks in the Regional Circuit.", "armour 3 waits for the Regional Circuit")
	_check(Career.buy_upgrade("servos") == "" and Career.buy_upgrade("servos").begins_with("The next level"), "one servo level in the Scrap League")
	Career.place_in("championship")
	Career.current()["credits"] = 1000000
	for i in 3:
		Career.buy_upgrade("armour")
	_check(Career.upgrade_level("armour") == 5 and Career.buy_upgrade("armour") == "Armour is fully upgraded.", "armour tops out at level 5")
	Career.reset()
	_check(Career.upgrade_level("armour") == 5, "upgrades are saved")
	var roster := Career.match_roster(Career.next_fixture())
	_check(roster[0]["upgrades"].get("armour", 0) == 3 and roster[4]["upgrades"].get("fire_control", 0) == 3, "every mech in the Championship has its parts upgraded to level 3, teammates too")
	Career.place_in("scrap")
	roster = Career.match_roster(Career.next_fixture())
	_check(roster[0]["upgrades"].is_empty() and roster[3]["upgrades"].is_empty(), "and in the Scrap League none have")
	Career.place_in("regional")
	var fixture := Career.next_fixture()
	roster = Career.match_roster(fixture)
	var s := NetSession.new()
	root.add_child(s)
	await process_frame
	s.start_offline("practice_match", {"name": "Vex", "mech": "lion", "loadout": Career.current()["loadout"], "upgrades": Career.upgrade_levels()}, 3, "", str(fixture["map"]), roster)
	_check(s._slots[s.my_id].upgrades == Career.upgrade_levels() and s._slots[-4].upgrades.get("armour", 0) == 1, "the match gets your levels and the opponents' league levels")
	var plain := Mech.create("lion", s.rules, Career.current()["loadout"])
	var mine := Mech.create("lion", s.rules, Career.current()["loadout"], "", s._slots[s.my_id].upgrades)
	_check(is_equal_approx(mine.damage.armor(), plain.damage.armor() * 1.4), "your upgraded mech is built with its armour (+40%)")
	_check(is_equal_approx(float(mine.def["spread_mult"]), 1.0) and float(mine.def["aim_mult"]) > 1.0, "and its other levels")
	plain.free()
	mine.free()
	s.free()
	Career.retire()


func _contracts() -> void:
	# Pilot rank, roles and fit.
	_check(Contracts.rank_for(0)["name"] == "Rookie" and Contracts.rank_for(60)["name"] == "Veteran" and Contracts.rank_for(500)["next"] == "", "pilot ranks: Rookie, Veteran at 60 points, Legend at the top")
	_check(Contracts.role_of("lion", {"primary": "meridian_smg", "secondary": "meridian_shotgun"}) == "tank", "a starter Lion reads as a Tank")
	_check(Contracts.role_of("velociraptor", {"primary": "meridian_shotgun", "secondary": "meridian_smg"}) == "striker", "a starter Raptor as a Striker")
	_check(Contracts.role_of("pterodactyl", {"primary": "meridian_smg", "secondary": "meridian_smg"}) == "air", "a Pterodactyl as Air")
	_check(Contracts.role_of("lion", {"primary": "meridian_sniper", "secondary": "meridian_smg", "equipment": "targeting_computer"}) == "marksman", "a Lion with a sniper rifle and targeting computer as a Marksman")
	var lion_kit := {"primary": "meridian_smg", "secondary": "meridian_shotgun"}
	_check(Contracts.fit(Career.team("ironhide"), "lion", lion_kit) == "perfect", "a Lion Tank is a perfect fit for Ironhide Works")
	_check(Contracts.fit(Career.team("mesa_wardens"), "lion", lion_kit) == "partial", "a partial fit for Mesa Wardens (any mech, needs Support)")
	_check(Contracts.fit(Career.team("skyline"), "lion", lion_kit) == "none", "and no fit for Skyline Cartel (Pterodactyls, Air)")
	_check(Contracts.requirement_text(Career.team("talon_pack")) == "Velociraptors only" and Contracts.requirement_text(Career.team("ironhide")) == "Ground mechs only", "requirements in words: %s" % Contracts.requirement_text(Career.team("talon_pack")))
	Career.start("Vex", "lion", 71)
	_check(Career.rank()["name"] == "Rookie" and Career.role() == "tank" and Career.fit_with(Career.my_team_id()) == "perfect", "a new career: a Rookie flying a Tank, a perfect fit for Cinder Valley (any mech, any role)")
	_check(Contracts.describe(Career.current()["contract"]["services"]) == ["Repairs: the team pays 50%"], "the rookie contract's service: half your repairs")
	# Services.
	Career.current()["contract"]["services"] = {"repair_share": 0.5, "win_bonus": 0.1, "salvage": 0.05, "insurance": 0.5, "parts_discount": {"armour": 0.3}, "tuning": {"speed_mult": 0.05}, "fame": 1.5, "scouting": true, "teammates": "hard"}
	_check(Career.payout(true)["paid"] == 700 and Career.payout(true)["win_bonus"] == 100 and Career.payout(false)["paid"] == 150, "a win bonus: +100 CR on a win")
	var result := Career.record_result(true, [3, 0], 2, 0)
	_check(int(result["salvage"]) == 100 and int(result["paid"]) == 800, "salvage rights: 50 CR a kill")
	_check(int(result["rank_points"]) == 8 and Career.rank()["points"] == 8, "a win and 2 kills: 5 rank points, 8 with the media team")
	Career.current()["condition"] = {"torso": 0.0}
	var torso := Career.repair_cost("torso")
	_check(torso["you"] == 62 and torso["insured"] == 63 and torso["replace"] == 100, "insurance pays half your bill for a destroyed part: %s" % torso)
	_check(Career.upgrade_tracks()[0]["price"] == 1050 and Career.upgrade_tracks()[1]["price"] == 1200, "30% off armour upgrades, and only armour")
	var levels := Career.mech_upgrades()
	var lion := Loadout.apply(GameData.get_entry("mechs", "lion"), {})
	_check(is_equal_approx(float(PartUpgrades.apply(lion, levels)["base"]["speed"]), float(lion["base"]["speed"]) * 1.05), "mechanic tuning: +5% speed on your mech")
	var roster := Career.match_roster(Career.next_fixture())
	_check(roster[0]["level"] == "hard" and roster[0]["upgrades"].get("tuning", {}).get("speed_mult", 0.0) == 0.05 and roster[3]["upgrades"].is_empty(), "and your teammates fly Hard with it, the opponents without")
	# Offers when the contract runs out.
	Career.current()["contract"]["services"] = {"repair_share": 0.5}
	Career.current()["contract"]["seasons_left"] = 1
	Career.current()["rank_points"] = 65
	while not Career.season_over():
		Career.record_result(true, [3, 0], 1, 0)
	Career.finish_season()
	var offers := Career.offers()
	_check(Career.awaiting_offers() and offers.size() == 5 and bool(offers[4].get("independent", false)), "a Veteran gets 5 offers: your team's, 3 more, and going independent")
	var leagues_ok := true
	var cuts_ok := true
	var c: Dictionary = Career.table()["contracts"]
	for i in offers.size() - 1:
		var offer: Dictionary = offers[i]
		leagues_ok = leagues_ok and Career.league_index(str(offer["league"])) <= Career.league_index() + 1 and Career.league_index(str(offer["league"])) >= Career.league_index()
		var team := Career.team(str(offer["team"]))
		var expected := float(team["profile"]["base_cut"]) + float(c["fit_cut"][offer["fit"]]) + float(c["rank_cut"]) * int(Career.rank()["index"]) + (float(c["loyalty_cut"]) if offer["loyal"] else 0.0) - (float(c["clauses"]["cut_off"]) if not (offer["clause"] as Dictionary).is_empty() else 0.0) - float(c["extras"].get(str(offer["extra"].get("kind", "")), {}).get("cut_off", 0.0))
		cuts_ok = cuts_ok and is_equal_approx(float(offer["team_cut"]), snappedf(clampf(expected, float(c["min_cut"]), float(c["max_cut"])), 0.01))
		cuts_ok = cuts_ok and int(offer["seasons"]) >= 1 and int(offer["seasons"]) <= 3 and offer["fit"] == Career.fit_with(str(offer["team"]))
	_check(leagues_ok, "from your league and the one above (a Veteran's reach)")
	_check(cuts_ok, "each cut is the team's base, less for a better fit, your rank and loyalty")
	Career.reset()
	_check(Career.offers().size() == offers.size() and Career.offers()[2]["team"] == offers[2]["team"] and int(Career.offers()[2]["signing_bonus"]) == int(offers[2]["signing_bonus"]), "the offers are saved")
	offers = Career.offers()
	var pick := 1
	var offer: Dictionary = offers[pick]
	var credits := int(Career.current()["credits"])
	_check(Career.sign(9) != "" and Career.awaiting_offers(), "only offers on the table can be signed")
	_check(Career.sign(pick) == "", "signing with %s" % Career.team(str(offer["team"]))["name"])
	_check(Career.my_team_id() == offer["team"] and Career.current()["league"] == offer["league"] and int(Career.current()["credits"]) == credits + int(offer["signing_bonus"]), "moves you to the team and its league, with the signing bonus")
	_check(float(Career.current()["contract"]["team_cut"]) == float(offer["team_cut"]) and Career.current()["contract"]["services"] == offer["services"], "on its terms and services")
	var them := Career.team(str(offer["team"]))
	_check(Career.teammates()[0]["name"] == them["pilots"][0] and Career.teammates()[1]["mech"] == them["mechs"][1], "its first two pilots are your teammates now")
	roster = Career.match_roster(Career.next_fixture())
	_check(roster[0]["name"] == them["pilots"][0] and roster[0]["loadout"] == them["loadout"] and roster.size() == 5, "and fly with you in its colours")
	_check((Career.season()["played"] as Array).is_empty() and Career.season()["standings"].has(Career.my_team_id()) and not Career.league_teams().has(them), "the season starts there")
	_check(Career.league_of("cinder_valley") != "" and Career.moved()["from"] == "cinder_valley", "and Cinder Valley plays on without you")
	_check(not Career.awaiting_offers() and Career.sign(0) != "", "the offers are gone")
	_check(Career.validate().is_empty(), "the data still checks out")
	# The offers screen.
	Career.current()["contract"]["seasons_left"] = 1
	Career.current()["contract"]["team"] = "cinder_valley"
	Career.retire()
	Career.start("Vex", "lion", 72)
	Career.current()["contract"]["seasons_left"] = 1
	while not Career.season_over():
		Career.record_result(true, [3, 0], 1, 0)
	var hub: CareerHub = load("res://scenes/career_hub.tscn").instantiate()
	root.add_child(hub)
	_check(hub._main_menu.visible, "the garage has a Main menu button")
	for screen in ["_loadout_open", "_shop_open", "_repairs_open", "_upgrades_open", "_paint_open"]:
		hub.set(screen, true)
		hub.render()
		await process_frame
		await process_frame
		var ways_back := hub.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text.to_lower() == "back to the garage")
		_check(not hub._main_menu.visible and not ways_back.is_empty(), "%s: no Main menu button, only the way back to the garage" % screen)
		hub.set(screen, false)
	hub.render()
	await process_frame
	await process_frame
	(hub.find_child("SeeOffers", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == "CONTRACT OFFERS" and hub.find_child("Sign_0", true, false) != null and hub.find_child("Sign_%d" % (Career.offers().size() - 1), true, false) != null, "the last season's end opens the contract offers")
	var leaving: Dictionary = Career.offers()[1]
	(hub.find_child("Sign_1", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == str(Career.team(str(leaving["team"]))["name"]).to_upper() and hub.find_child("PlayMatch", true, false) != null, "signing one opens your new team's garage")
	_check(hub.find_child("FitLine", true, false) != null and hub.find_child("RoleLine", true, false) != null, "which shows your contract, fit and role")
	hub.queue_free()
	await process_frame
	Career.retire()


func _win_season() -> void:
	while not Career.season_over():
		Career.record_result(true, [3, 0], 1, 0)
	Career.finish_season()


func _lose_season() -> void:
	while not Career.season_over():
		Career.record_result(false, [0, 3], 0, 1)
	Career.finish_season()


func _contract_drama() -> void:
	_check(Career.clause_met({"kind": "top", "value": 4}, 4, 0.0) and not Career.clause_met({"kind": "top", "value": 4}, 5, 1.0), "a top-4 clause: 4th meets it, 5th doesn't")
	_check(Career.clause_met({"kind": "win_rate", "value": 0.6}, 8, 0.6) and not Career.clause_met({"kind": "win_rate", "value": 0.6}, 1, 0.5), "a 60% clause: 6 wins in 10 meets it")
	_check(Career.clause_text({"kind": "top", "value": 2}) == "Finish in the top 2", "clauses in words")
	# Trust and asking for a lower cut.
	Career.start("Vex", "lion", 81)
	_check(Career.trust() == 50 and Career.trust_name(50) == "Steady" and not Career.can_ask(), "a new team's trust is steady (50), and there's nothing to ask yet")
	_win_season()
	var done: Dictionary = Career.current()["seasons_done"][-1]
	_check(Career.trust() == 75 and int(done["trust"]) == 25, "a winning season, promotion and the title: +25 trust (%d)" % Career.trust())
	_check(Career.can_ask(), "between seasons you can ask for a lower cut")
	var said := Career.ask_for_lower_cut()
	_check("agreed" in said and is_equal_approx(float(Career.current()["contract"]["team_cut"]), 0.35) and Career.trust() == 70, "after a winning season the team agrees: 35%, for a little trust")
	_check(not Career.can_ask() and Career.ask_for_lower_cut() != "", "once a season")
	Career.retire()
	Career.start("Vex", "lion", 82)
	_lose_season()
	_check(Career.trust() == 45 and "said no" in Career.ask_for_lower_cut() and Career.trust() == 30 and float(Career.current()["contract"]["team_cut"]) == 0.4, "after a losing season the team says no, and trusts you less (30)")
	Career.retire()
	# A performance clause.
	Career.start("Vex", "lion", 83)
	Career.current()["contract"]["clause"] = {"kind": "top", "value": 2}
	_lose_season()
	done = Career.current()["seasons_done"][-1]
	_check(done["clause"] == "penalty" and Career.trust() == 30 and is_equal_approx(float(Career.current()["contract"]["team_cut"]), 0.45), "missing a top-2 clause: -15 trust, and the cut goes up to 45%")
	_lose_season()
	done = Career.current()["seasons_done"][-1]
	_check(done["released"] and Career.awaiting_offers() and bool(Career.current()["released"]), "missing it again with low trust: the team releases you")
	var own := false
	for offer: Dictionary in Career.offers():
		own = own or offer["team"] == Career.my_team_id()
	_check(not own and Career.offers().size() == 3, "and only other teams make offers")
	Career.retire()
	Career.start("Vex", "lion", 84)
	Career.current()["contract"]["clause"] = {"kind": "win_rate", "value": 0.5}
	_win_season()
	_check(Career.current()["seasons_done"][-1]["clause"] == "met" and Career.trust() == 85, "meeting a clause: +10 trust")
	Career.retire()
	# Poaching and rivals.
	Career.start("Vex", "lion", 85)
	_lose_season()
	_check(Career.rank()["name"] == "Rookie" and Career.poach().is_empty(), "nobody poaches a Rookie")
	Career.retire()
	Career.start("Vex", "lion", 86)
	Career.current()["rank_points"] = 50
	_win_season()
	var offer := Career.poach()
	_check(Career.rank()["name"] == "Veteran" and not offer.is_empty(), "making Veteran brings a poaching offer")
	var them := str(offer.get("team", ""))
	_check(Career.league_index(Career.league_of(them)) > Career.league_index() or float(Career.team(them)["strength"]) > float(Career.my_team()["strength"]), "from a higher league or a stronger team")
	_check(int(offer["buyout"]) == 3000 * 2 * 2, "the buyout: two Regional wins for each of the 2 seasons left (12,000 CR)")
	var copy := offer.duplicate(true)
	Career.decline_poach()
	_check(Career.poach().is_empty() and Career.trust() == 80, "turning it down: +5 trust (80)")
	Career.current()["poach"] = copy.duplicate(true)
	Career.current()["credits"] = 0
	_check(Career.accept_poach().begins_with("You need"), "the buyout needs the credits (less their signing bonus)")
	Career.current()["credits"] = 20000
	_check(Career.accept_poach() == "", "taking the offer")
	_check(Career.my_team_id() == them and int(Career.current()["credits"]) == 20000 - 12000 + int(copy["signing_bonus"]) and Career.is_rival("cinder_valley"), "moves you, pays the buyout, and Cinder Valley are rivals now")
	_check(Career.trust() == 50 and Career.moved()["from"] == "cinder_valley" and not Career.can_ask(), "a new team: trust starts over, and no asking yet")
	var rival := str(Career.next_fixture()["opponent"])
	Career.current()["rivals"].append(rival)
	var result := Career.record_result(true, [3, 0], 0, 0)
	_check(result["rival"] and int(result["rival_bonus"]) == int(Career.league()["prize_win"]) / 2, "beating a rival pays half a win's prize more")
	Career.current()["poach"] = copy.duplicate(true)
	Career.record_result(true, [3, 0], 0, 0)
	_check(Career.poach().is_empty(), "a poaching offer lapses once you play")
	# The hub.
	Career.current()["poach"] = copy.duplicate(true)
	Career.current()["contract"]["clause"] = {"kind": "top", "value": 4}
	var hub: CareerHub = load("res://scenes/career_hub.tscn").instantiate()
	root.add_child(hub)
	await process_frame
	await process_frame
	_check(hub.find_child("PoachOffer", true, false) != null and hub.find_child("TrustLine", true, false) != null and hub.find_child("ClauseLine", true, false) != null, "the garage shows the offer, your team's trust and your clause")
	(hub.find_child("DeclinePoach", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub.find_child("PoachOffer", true, false) == null and "turned" in (hub.find_child("ContractNotice", true, false) as Label).text, "turning it down there")
	hub.queue_free()
	await process_frame
	Career.retire()


func _step6_rest() -> void:
	# Clause surprises.
	Career.start("Vex", "lion", 91)
	var found := {}
	var rng := RandomNumberGenerator.new()
	for i in 300:
		rng.seed = i
		var extra := Career._make_extra("ironhide", "scrap", rng)
		found[str(extra.get("kind", ""))] = extra
	_check(found.has("sponsor") and found.has("image") and found.has("no_trade") and found.has(""), "offers sometimes carry a sponsor, image or no-trade clause")
	var sponsor: Dictionary = found["sponsor"]
	_check(Guns.valid(sponsor["gun"]) and sponsor["gun"]["rarity"] != "common" and int(sponsor["bonus"]) == 200, "a sponsor's gun is uncommon or better, and pays 200 CR a match in the Scrap League")
	_check(found["image"]["team"] != "ironhide" and Career.league_of(str(found["image"]["team"])) == "scrap", "an image clause names another team in the league")
	# Signing a sponsor deal hands over the gun; carrying it pays.
	Career.current()["offers"] = [{"team": Career.my_team_id(), "league": "scrap", "seasons": 3, "team_cut": 0.4, "signing_bonus": 0, "services": {"repair_share": 0.5}, "fit": "perfect", "loyal": false, "clause": {}, "extra": sponsor}]
	Career.current()["contract"]["seasons_left"] = 0
	_check(Career.sign(0) == "" and not Career.gun(str(sponsor["gun"]["uid"])).is_empty(), "the sponsor hands over its %s" % Guns.gun_name(sponsor["gun"]))
	var result := Career.record_result(true, [3, 0], 0, 0)
	_check(result.get("sponsor_missed", false) and Career.trust() == 45, "leaving it at home upsets the team (-5 trust)")
	_check(Career.sell_gun(sponsor["gun"]["uid"]).contains("sponsor"), "it can't be sold")
	_check(Career.fit_gun(sponsor["gun"]["uid"], "primary") == "", "fitting it")
	result = Career.record_result(true, [3, 0], 0, 0)
	_check(int(result.get("sponsor_bonus", 0)) == 200 and int(result["paid"]) == 800, "carrying it pays the sponsor's bonus")
	# The image clause.
	var target := str(Career.next_fixture()["opponent"])
	Career.current()["contract"]["extra"] = {"kind": "image", "team": target}
	var before := Career.trust()
	result = Career.record_result(false, [0, 3], 0, 0)
	_check(result.get("image", "") == "broken" and Career.trust() == before - 10, "losing to the named team costs 10 trust")
	# The no-trade clause.
	Career.current()["contract"]["extra"] = {"kind": "no_trade"}
	Career.current()["rank_points"] = 400
	Career._roll_poach(true)
	_check(Career.poach().is_empty(), "with a no-trade clause, nobody tries to poach you")
	Career.current()["contract"]["extra"] = {}
	Career._roll_poach(true)
	_check(not Career.poach().is_empty(), "without one, a Legend gets offers")
	Career.retire()
	# Loyalty.
	Career.start("Vex", "lion", 92)
	_check(Career.loyalty() == 0 and Career.loyalty_perks().is_empty() and Career.next_loyalty_perk()["repair_share"] == 0.1, "no loyalty yet; re-signing would add 10% to the repair share")
	for times in 3:
		Career.current()["contract"]["seasons_left"] = 0
		Career.current()["offers"] = [Career._offer(Career.my_team_id(), true, RandomNumberGenerator.new())]
		Career.current()["offers"][0]["clause"] = {}
		Career.sign(0)
	_check(Career.loyalty() == 3 and Career.loyalty_perks().size() == 3, "re-signing three times: three loyalty perks")
	_check(is_equal_approx(float(Career.service("repair_share", 0.0)), 0.6) and Career.upgrade_tracks()[0]["price"] == 1350, "a bigger repair share (60%) and 10% off part upgrades")
	_check(Career.can_name_mech() and Career.set_mech_name("  Old Faithful  ") == "" and Career.mech_name() == "Old Faithful", "and naming your mech")
	Career.retire()
	Career.start("Vex", "lion", 93)
	_check(not Career.can_name_mech() and Career.set_mech_name("Nope") != "", "a new pilot can't name a mech yet")
	# Going independent.
	Career.current()["rank_points"] = 70
	Career.current()["contract"]["seasons_left"] = 1
	_win_season()
	var own := -1
	for i in Career.offers().size():
		if Career.offers()[i].get("independent", false):
			own = i
	_check(own >= 0, "a Veteran can go independent")
	var league_before := str(Career.current()["league"])
	var size_before := Career.league_size()
	_check(Career.sign(own) == "" and Career.is_independent() and Career.my_team()["name"] == "Vex Independent", "going independent: your own outfit")
	_check(Career.current()["league"] == league_before and Career.league_size() == size_before + 1 and Career.league_of("cinder_valley") != "", "in the same league, alongside your old team")
	_check(float(Career.current()["contract"]["team_cut"]) == 0.0 and Career.services().is_empty() and int(Career.current()["contract"]["seasons_left"]) == 1, "no cut, no services, a season at a time")
	var mates := Career.teammates()
	var roster := Career.match_roster(Career.next_fixture())
	_check(mates.size() == 2 and roster[0]["name"] == mates[0]["name"] and roster[0]["level"] == "normal", "two hired pilots fly with you (Normal by default)")
	Career.set_hire_level("hard")
	var fee := Career.hire_fee()
	_check(fee == 2 * int(round(3000 * 0.35)) and Career.match_roster(Career.next_fixture())[0]["level"] == "hard", "hard pilots cost %d CR a match for two" % fee)
	var credits := int(Career.current()["credits"])
	result = Career.record_result(true, [3, 0], 0, 0)
	_check(int(result["team_cut"]) == 0 and int(result["paid"]) == 3000 - fee and int(Career.current()["credits"]) == credits + 3000 - fee, "a win's whole prize is yours, less the pilots' fee")
	_check(Career.teammates()[0]["name"] != mates[0]["name"] or Career.teammates()[1]["name"] != mates[1]["name"], "and the next match hires different pilots")
	while not Career.season_over():
		Career.record_result(true, [3, 0], 0, 0)
	Career.finish_season()
	var stay := -1
	var other := -1
	for i in Career.offers().size():
		if Career.offers()[i].get("independent", false):
			stay = i
		else:
			other = i
	_check(Career.awaiting_offers() and stay >= 0 and Career.offers()[stay]["loyal"], "after the season you can stay independent")
	var joining := str(Career.offers()[other]["team"])
	Career.sign(other)
	_check(Career.my_team_id() == joining and Career.league_of("independent") == "", "or join a team, and your outfit is gone")
	Career.retire()
	# The hub.
	Career.start("Vex", "lion", 94)
	Career.current()["rank_points"] = 70
	Career.current()["contract"]["seasons_left"] = 1
	_win_season()
	var hub: CareerHub = load("res://scenes/career_hub.tscn").instantiate()
	root.add_child(hub)
	await process_frame
	await process_frame
	var go: Button = null
	for i in Career.offers().size():
		if Career.offers()[i].get("independent", false):
			go = hub.find_child("Sign_%d" % i, true, false)
	_check(go != null and go.text == "Go independent", "the offers include going independent")
	go.pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == "VEX INDEPENDENT" and hub.find_child("HireLevel", true, false) != null, "your own outfit's garage, hiring pilots for the match")
	hub.queue_free()
	await process_frame
	Career.retire()


func _teammates() -> void:
	Career.start("Vex", "lion", 95)
	var crew := Career.teammates()
	_check(crew.size() == 2 and crew[0]["personality"] == "steady" and crew[1]["personality"] == "nervous", "Rook is a steady veteran, Pip a nervous rookie")
	_check(Career.mate_level(crew[0]) == "normal" and Career.mate_level(crew[1]) == "easy", "the rookie flies a level below the team")
	var roster := Career.match_roster(Career.next_fixture())
	_check(roster[1]["level"] == "easy" and roster[0]["careful"] and roster[0]["order"] == "", "and so in a match; no orders before the match without a tactics coach")
	crew[0]["personality"] = "cocky"
	_check(not Career.match_roster(Career.next_fixture())[0]["careful"], "a cocky ace doesn't hold back")
	crew[0]["personality"] = "steady"
	_check(Career.mate_line(crew[0]) != "" and Career.mate_line(crew[1]) != Career.mate_line(crew[0]), "each has something to say before the match")
	var before_line := Career.mate_line(crew[1])
	for i in 9:
		Career.record_result(true, [3, 0], 0, 0)
	_check(int(crew[0]["chemistry"]) == 54 and Career.chemistry_bonus(crew[0]) == {"aim_mult": 0.05}, "9 wins together: chemistry 54, quicker aim")
	roster = Career.match_roster(Career.next_fixture())
	_check(is_equal_approx(float(roster[0]["upgrades"]["tuning"]["aim_mult"]), 0.05), "which they take into the match")
	var lines: Array = Career.table()["crew"]["personalities"]["nervous"]["lines"]["win"]
	_check(lines.has(Career.mate_line(crew[1])), "after a win they talk about the win")
	# A season's end: the rookie grows; an old hand retires.
	crew[0]["seasons"] = 5
	Career.record_result(true, [3, 0], 0, 0)
	while not Career.season_over():
		Career.record_result(true, [3, 0], 0, 0)
	Career.finish_season()
	crew = Career.teammates()
	var kinds := {}
	for item: Dictionary in Career.crew_news():
		kinds[item["kind"]] = item
	_check(kinds.has("grew") and Career.mate_level(crew[1]) == Career.teammate_level(), "after a good season the rookie grows into a team-level pilot")
	_check(kinds.has("retired") and kinds["retired"]["name"] == "Rook Hale" and crew[0]["name"] == kinds["retired"]["new"] and int(crew[0]["chemistry"]) == 0, "Rook Hale retires after six seasons; %s takes the seat" % crew[0]["name"])
	# A teammate who left turns up on another team.
	var fixture := Career.next_fixture()
	Career.current()["former"] = [{"name": "Rook Hale", "mech": "lion", "team": str(fixture["opponent"])}]
	roster = Career.match_roster(fixture)
	_check(roster[2]["name"] == "Rook Hale" and Career.former_on(str(fixture["opponent"]))["name"] == "Rook Hale", "a former teammate flies against you")
	# Orders.
	var uncoached := Career.refuse_chance("nervous", "flank", 0)
	Career.current()["contract"]["services"]["tactics"] = true
	_check(uncoached > 0.0 and is_equal_approx(Career.refuse_chance("nervous", "flank", 0), uncoached * 0.5), "a tactics coach halves the refusals")
	_check(Career.has_tactics() and Career.order_for(str(crew[0]["name"])) == "support", "with a tactics coach your teammates support you by default")
	Career.set_order(str(crew[0]["name"]), "follow")
	Career.set_order(str(crew[0]["name"]), "nonsense")
	_check(Career.match_roster(fixture)[0]["order"] == "follow", "an order you give goes into the match")
	var s := NetSession.new()
	root.add_child(s)
	await process_frame
	s.start_offline("practice_match", {"name": "Vex", "mech": "lion", "loadout": Career.current()["loadout"]}, 3, "", str(fixture["map"]), Career.match_roster(fixture))
	_check(s._slots[-1].pilot.order == "follow" and s._slots[-2].pilot.order == "support" and s._slots[-3].pilot.order == "", "the pilots get their orders (opponents get none)")
	_check(s.order_teammates("follow")["order"] == "", "no orders without your mech in the match")
	s.free()
	Career.retire()
	# The AI under orders.
	var rules := Ruleset.load_id("standard")
	var me := Mech.create("lion", rules)
	var mate := Mech.create("lion", rules)
	root.add_child(me)
	root.add_child(mate)
	me.global_position = Vector3(5000, 0, 5000)
	mate.global_position = Vector3(5060, 0, 5000)
	var pilot := AiPilot.new("normal")
	pilot.leader = me
	pilot._home = Vector3(5060, 0, 5000)
	_check(pilot._goal(mate) == null, "with no orders a pilot fights where it likes")
	pilot.order = "follow"
	_check(pilot._goal(mate) == me.global_position, "following, it heads back to you")
	pilot.order = "defend"
	_check(pilot._goal(mate) == null, "defending, it stays near its start")
	mate.global_position = Vector3(5000, 0, 5040)
	_check(pilot._goal(mate) == Vector3(5060, 0, 5000), "and goes back there if it strays")
	pilot.order = "attack"
	pilot.give_command("follow")
	_check(pilot._goal(mate) == me.global_position, "told to follow in the match, it comes back to you")
	mate.global_position = Vector3(5010, 0, 5000)
	_check(pilot._goal(mate) == null, "and fights freely once it's with you")
	pilot.give_command("hold", null, Vector3(5100, 0, 5000))
	_check(pilot._goal(mate) == Vector3(5100, 0, 5000), "told to hold, it goes to the spot")
	var enemy := Mech.create("lion", rules)
	root.add_child(enemy)
	enemy.global_position = Vector3(5000, 0, 4900)
	pilot.flank_side = 1.0
	pilot.give_command("flank", enemy)
	var side: Vector3 = pilot.flank_point(mate)
	_check(absf(side.z - 4900.0) < 0.5 and absf(absf(side.x - 5000.0) - AiPilot.FLANK_WIDTH) < 0.5, "a flank swings out square to the side of the target")
	pilot.flank_side = -1.0
	_check(absf(pilot.flank_point(mate).x - (10000.0 - side.x)) < 0.5, "and the other teammate takes the other side")
	_check(pilot._goal(mate) == pilot.flank_point(mate), "flanking, it heads for the side")
	mate.global_position = pilot.flank_point(mate)
	_check(pilot._goal(mate) == null and pilot.command == "attack", "round the side, it attacks")
	pilot.give_command("attack", null)
	_check(pilot.command == "" and pilot.focus == null, "attack with no target: weapons free")
	pilot.give_command("hold", null, Vector3(5100, 0, 5000))
	pilot.on_spawn()
	_check(pilot.command == "", "a fresh mech forgets the order")
	enemy.free()
	# Refusals and radio lines.
	_check(Career.refuse_chance("steady", "hold", 0) == 0.0, "a steady veteran never refuses")
	_check(Career.refuse_chance("nervous", "flank", 0) > 0.0 and Career.refuse_chance("nervous", "flank", 50) < Career.refuse_chance("nervous", "flank", 0) and Career.refuse_chance("nervous", "flank", 100) == 0.0, "a nervous rookie may refuse a flank, less often with chemistry")
	var radio_rng := RandomNumberGenerator.new()
	for kind: String in ["cocky", "steady", "nervous"]:
		for command: String in ["follow", "flank", "attack", "hold", "free"]:
			_check(Career.radio_reply(kind, command, true, radio_rng)["text"] != "", "%s has a line for %s" % [kind, command])
			_check(Career.radio_call(command, radio_rng)["text"] != "", "you have a call for %s" % command)
		for command: String in ["follow", "flank", "attack", "hold"]:
			if Career.refuse_chance(kind, command, 0) > 0.0:
				_check(Career.radio_reply(kind, command, false, radio_rng)["text"] != "", "%s has a refusal for %s" % [kind, command])
	me.free()
	mate.free()
	# An old save gets a crew.
	Career.start("Vex", "lion", 96)
	var data := Career.current().duplicate(true)
	data.erase("crew")
	var file := FileAccess.open(_file, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	Career.reset()
	_check(Career.teammates().size() == 2 and Career.teammates()[0]["name"] == "Rook Hale" and Career.teammates()[0].has("chemistry"), "a career from before personalities gets Rook and Pip as they were")
	# Joining a team brings its pilots.
	Career.current()["contract"]["seasons_left"] = 0
	Career.current()["offers"] = [Career._offer("ironhide", false, RandomNumberGenerator.new())]
	Career.sign(0)
	_check(Career.teammates()[0]["name"] == Career.team("ironhide")["pilots"][0] and int(Career.teammates()[0]["chemistry"]) == 0, "a new team: its pilots, and chemistry starts over")
	Career.retire()


func _events() -> void:
	Career.start("Vex", "lion", 97)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# An injury: a stand-in flies until the teammate is back.
	Career.current()["event"] = Career._make_event("injury", rng)
	var hurt := str(Career.event()["name"])
	var out := int(Career.event()["matches"])
	var names: Array = []
	for mate: Dictionary in Career.teammates():
		names.append(mate["name"])
	_check(not names.has(hurt) and names.has(Career.event()["stand_in"]), "an injured teammate's seat goes to a stand-in")
	_check(Career.match_roster(Career.next_fixture())[0]["name"] != hurt and Career.match_roster(Career.next_fixture())[1]["name"] != hurt, "who flies the match")
	for i in out:
		Career.current()["event"] = {}
		Career.record_result(true, [3, 0], 0, 0)
		Career.current()["week"] = {}
	names = []
	for mate: Dictionary in Career.teammates():
		names.append(mate["name"])
	_check(names.has(hurt), "back after %d matches" % out)
	# A sponsor's challenge.
	Career.current()["event"] = Career._make_event("challenge", rng)
	_check(Career.event_choices().size() == 2 and int(Career.event()["bonus"]) == 500, "a sponsor's challenge: 500 CR in the Scrap League")
	Career.answer_event("accept")
	var result := Career.record_result(true, [3, 0], 0, 0, false, {"leg_fl": 0.4})
	_check(int(result.get("challenge_bonus", 0)) == 500 and int(result["paid"]) == 1100 and Career.week().is_empty(), "won without a part destroyed: the bonus")
	Career.current()["event"] = Career._make_event("challenge", rng)
	Career.answer_event("accept")
	var trust := Career.trust()
	result = Career.record_result(true, [3, 0], 0, 0, false, {"torso": 0.0})
	_check(result.get("challenge_failed", false) and Career.trust() == trust - 3, "a part lost: no bonus, a little trust")
	Career.current()["condition"] = {}
	# The owner.
	Career.current()["event"] = Career._make_event("owner", rng)
	trust = Career.trust()
	Career.answer_event("share")
	_check(int(Career.payout(true)["team_cut"]) == 600 and Career.trust() == trust + 10, "taking a smaller share: the team takes 60% of the next prize, and trusts you more")
	_check(Career.answer_event("refuse") == "", "an event is answered once")
	Career.current()["event"] = {}
	Career.record_result(true, [3, 0], 0, 0)
	_check(int(Career.payout(true)["team_cut"]) == 400, "for one match")
	Career.current()["event"] = Career._make_event("owner", rng)
	Career.answer_event("repairs")
	_check(Career.service("repair_share", 0.0) == 0.0, "doing without team repairs: they're all yours this week")
	Career.current()["event"] = {}
	Career.record_result(true, [3, 0], 0, 0)
	_check(Career.service("repair_share", 0.0) == 0.5, "until the next match")
	# The black market.
	Career.current()["event"] = Career._make_event("black_market", rng)
	var gun: Dictionary = Career.event()["gun"]
	_check(Guns.valid(gun) and Guns.rarity_rank(str(gun["rarity"])) >= Guns.rarity_rank("rare") and Career.gun(str(gun["uid"])).is_empty(), "a dealer offers a rare gun from a league up: %s" % Guns.gun_name(gun))
	Career.current()["credits"] = 50000
	trust = Career.trust()
	Career.answer_event("buy")
	_check(not Career.gun(str(gun["uid"])).is_empty() and Career.sell_gun(str(gun["uid"])) != "" and Career.trust() == trust - 10, "bought: yours to use, not to sell, and the team isn't pleased")
	# Weather and the press.
	Career.current()["event"] = Career._make_event("weather", rng)
	_check(["night", "fog"].has(str(Career.week().get("weather", ""))) and Career.event_choices().is_empty(), "the weather for the next match is news, nothing to choose")
	var world := Node3D.new()
	root.add_child(world)
	Arena.add_environment(world)
	Arena.apply_weather(world, "fog")
	var env: Environment = (world.get_child(0) as WorldEnvironment).environment
	_check(env.fog_enabled and env.fog_depth_end < 300.0, "fog closes the view in")
	Arena.apply_weather(world, "night")
	_check((world.get_child(1) as DirectionalLight3D).light_energy < 0.3, "night dims the sun")
	world.free()
	Career.current()["event"] = Career._make_event("press", rng)
	var points := int(Career.rank()["points"])
	Career.answer_event("confident")
	_check(int(Career.rank()["points"]) == points + 5, "a confident press day: 5 rank points")
	# Events come up after league matches, and lapse.
	var seen := 0
	for i in 3:
		Career.record_result(true, [3, 0], 0, 0)
		if not Career.event().is_empty():
			seen += 1
	_check(seen >= 0 and (Career.event().is_empty() or not bool(Career.event().get("answered", false))), "a new match brings a fresh event, or none")
	Career.retire()
	# Season goals.
	Career.start("Vex", "lion", 98)
	var goal := Career.season_goal()
	_check(goal["kind"] == "promotion" and int(goal["reward"]) == 1500, "season 1's goal: promotion, for 1,500 CR")
	var credits := int(Career.current()["credits"])
	var earned := 0
	while not Career.season_over():
		Career.current()["event"] = {}
		Career.current()["week"] = {}
		earned += int(Career.record_result(true, [3, 0], 0, 0)["paid"])
	Career.finish_season()
	_check(Career.current()["seasons_done"][-1]["goal"]["done"] and int(Career.current()["credits"]) == credits + earned + 1500, "promoted: the bonus is paid")
	goal = Career.season_goal()
	_check(goal["kind"] == "beat_team" and Career.league_of(str(goal["team"])) == Career.current()["league"], "season 2's goal: beat the league's best, %s" % goal.get("team", ""))
	var best := 0.0
	for entry: Dictionary in Career.league_teams():
		best = maxf(best, float(entry["strength"]))
	_check(float(Career.team(str(goal["team"]))["strength"]) == best, "the strongest team in it")
	var index := -1
	var schedule: Array = Career.season()["schedule"]
	for i in schedule.size():
		if schedule[i]["opponent"] == goal["team"] and index < 0:
			index = i
	while (Career.season()["played"] as Array).size() < index:
		Career.current()["event"] = {}
		Career.record_result(false, [0, 3], 0, 0)
	result = Career.record_result(true, [3, 0], 0, 0)
	_check(int(result.get("goal_bonus", 0)) == 3000 and Career.season_goal()["done"], "beating them pays the sponsor's 3,000 CR")
	while not Career.season_over():
		Career.current()["event"] = {}
		Career.record_result(false, [0, 3], 0, 0)
	Career.finish_season()
	_check(Career.season_goal()["kind"] == "offer" and not Career.poach().is_empty(), "season 3: a bigger team tries to buy you out")
	_check(Career.career_goals().size() == 3 and not Career.career_goals()[0]["done"], "and the career goals are still ahead")
	# The hub.
	Career.current()["event"] = {"kind": "press"}
	Career.current()["poach"] = {}
	var hub: CareerHub = load("res://scenes/career_hub.tscn").instantiate()
	root.add_child(hub)
	await process_frame
	await process_frame
	_check(hub.find_child("EventPanel", true, false) != null and hub.find_child("Event_humble", true, false) != null and hub.find_child("GoalLine", true, false) != null, "the garage shows the event and the season goal")
	trust = Career.trust()
	(hub.find_child("Event_humble", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.trust() == trust + 5 and hub.find_child("Event_humble", true, false) == null, "answering it there")
	hub.queue_free()
	await process_frame
	Career.retire()


## What the gun elements do to a mech: fire, and the shock that drains a flyer's boost.
func _elements() -> void:
	var rules := Ruleset.load_id("practice_match")
	var lion := Mech.create("lion", rules)
	var target := Mech.create("lion", rules)
	root.add_child(target)
	target.global_position = Vector3(6000, 0, 6000)
	target.team = 2
	target.ignite("torso", 10.0, 3.0, lion, "prisma_smg")
	target._tick_ammo_effects(0.1)
	_check(target.damage.part_ratio("torso") < 1.0 and target.burns.has("torso"), "a fire hit sets the part burning")
	for i in 40:
		target._tick_ammo_effects(0.1)
	_check(not target.burns.has("torso"), "until it burns out")
	var flyer := Mech.create("pterodactyl", rules)
	root.add_child(flyer)
	flyer.team = 2
	flyer.emp(3.0, lion)
	_check(flyer.boost_left == 0.0 and flyer.emp_left == 3.0, "a shock hit drains the boost")
	flyer.lock_target = target
	Guidance.update_lock(flyer, 0.1)
	_check(flyer.lock_target == null, "and jams lock-ons")
	for n in [target, flyer, lion]:
		n.free()


## A career from before the standard guns went: each becomes a generated gun of its own.
func _old_guns() -> void:
	Career.start("Vex", "lion", 7)
	var data := Career.current().duplicate(true)
	for key in ["guns", "gun_slots"]:
		data.erase(key)
	data["ammo"] = {"primary": "tracer"}
	data["owned"]["weapon"] = ["machine_gun", "autocannon", "grenade_launcher", "side_blades"]
	data["owned"]["equipment"] = ["none", "flares"]
	data["loadout"] = {"primary": "autocannon", "secondary": "autocannon", "equipment": "flares", "perk": "none"}
	data["contract"]["extra"] = {"kind": "sponsor", "sponsor": "Torque Fuel", "weapon": "booster", "bonus": 100}
	var credits := int(data["credits"])
	var file := FileAccess.open(_file, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	Career.reset()
	var now := Career.current()
	var types: Array = Career.guns().map(func(g: Dictionary) -> String: return g["type"])
	types.sort()
	_check(types == ["launcher", "rifle", "rifle", "smg"], "an old career's standard guns become generated ones of the same sort: %s" % [types])
	_check(now["owned"]["weapon"] == ["side_blades"] and not now.has("ammo"), "blades stay, special ammo goes")
	_check(str(Career.gun_in("primary").get("type", "")) == "rifle" and str(Career.gun_in("secondary").get("type", "")) == "rifle" and Career.gun_in("primary")["uid"] != Career.gun_in("secondary")["uid"], "a gun of its own in each slot")
	_check(now["loadout"]["equipment"] == "flares" and int(now["credits"]) == credits, "flares stay")
	_check((now["contract"]["extra"] as Dictionary).is_empty(), "a sponsor's old gun goes")
	Career.save()
	Career.reset()
	_check(Career.guns().size() == 4, "once only")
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
	data.erase("guns")
	data.erase("gun_slots")
	data["loadout"] = {"primary": "machine_gun", "secondary": "shotgun", "equipment": "none", "perk": "none"}
	data.erase("spent")
	data.erase("rosters")
	data.erase("joined")
	data.erase("upgrades")
	data.erase("rank_points")
	data.erase("offers")
	data["contract"]["services"] = ["Basic repairs"]
	data["contract"]["repair_share"] = 0.5
	var file := FileAccess.open(_file, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	Career.reset()
	_check(Career.guns().size() == 2 and int(Career.current()["spent"]) == 0, "a 0.27 career loads, owning its mech's gear")
	_check(Career.upgrade_levels().is_empty() and Career.buy_upgrade("servos").begins_with("You need"), "on stock parts")
	_check(Career.current()["contract"]["services"] == {"repair_share": 0.5} and Career.rank()["points"] == 0 and Career.service("repair_share", 0.0) == 0.5, "with the rookie contract's services, as a Rookie")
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
	_check(PaintScheme.parse(str(roster[0]["paint"]))["primary"] == Career.my_team()["color"] and PaintScheme.parse(str(roster[3]["paint"]))["primary"] == Career.team(str(fixture["opponent"]))["color"], "each side wears its team's colour")
	_check(s._paint_for(s._slots[-1]) == roster[0]["paint"], "on its mechs")
	var me = s._slots[s.my_id]
	_check(not s._keeps_stats(me) and me.stats.is_empty(), "no online player stats are counted")
	_check(not me.loadout.has("upgrades") and not me.loadout.has("hangar"), "online upgrades don't come along")
	var bot = s._slots[-3]
	_check(bot.pilot.careful, "the computer pilots look after their mechs")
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


## A careful (story-mode) computer pilot that's badly hurt backs off instead of charging in.
func _careful_ai() -> void:
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	shape.shape = box
	shape.position.y = -1
	floor.add_child(shape)
	root.add_child(floor)
	# Well away from anything earlier tests left near the origin.
	floor.global_position = Vector3(4000, 0, 4000)
	var rules := Ruleset.load_id("practice_match")
	var mechs: Array[Mech] = []
	for i in 2:
		var m := Mech.create("lion", rules, Loadout.default_loadout())
		root.add_child(m)
		m.global_position = Vector3(4000, 2, 4000 - 22.0 * i)
		m.rotation.y = 0.0 if i == 0 else PI
		m.team = i + 1
		mechs.append(m)
	for i in 20:
		await physics_frame
	var me := mechs[0]
	var enemy: Array[Mech] = [mechs[1]]
	var bold := AiPilot.new("normal")
	bold.think(me, enemy, 1.0 / 60.0)
	var bold_throttle := me.controls.throttle
	me.damage.health["torso"] = float(me.damage.max_health["torso"]) * 0.1
	var careful := AiPilot.new("normal")
	careful.careful = true
	careful.think(me, enemy, 1.0 / 60.0)
	_check(bold_throttle > 0.0, "a normal pilot closes in for melee (throttle %.1f)" % bold_throttle)
	_check(me.controls.throttle < 0.0, "a careful pilot with its torso at 10%% backs off (throttle %.1f)" % me.controls.throttle)
	bold.think(me, enemy, 1.0 / 60.0)
	_check(me.controls.throttle > 0.0, "while a normal one still charges in hurt")
	for m in mechs:
		m.queue_free()
	floor.queue_free()
	await process_frame


func _match_scene() -> void:
	Career.start("Vex", "pterodactyl", 9)
	Career.current()["condition"] = {"torso": 0.5}
	var fixture := Career.next_fixture()
	var career := fixture.duplicate()
	career["roster"] = Career.match_roster(fixture)
	career["upgrades"] = {"armour": 2, "actuators": 1}
	_launch(career)
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 30:
		await physics_frame
	_check(scene.session.career and scene._pause.leave_text == "Forfeit and leave", "the match scene plays it as a career match")
	_check(not scene._choice.is_open(), "with no mech-and-loadout panel")
	var mine: Mech = scene.session.local_mech
	_check(mine != null and absf(mine.damage.part_ratio("torso") - 0.5) < 0.02, "your mech starts with the damage it carried in (torso at 50%)")
	_check(mine != null and int(mine.def.get("part_upgrades", {}).get("armour", 0)) == 2 and is_equal_approx(float(mine.def.get("energy_mult", 0.0)), 1.0), "and with its part upgrades")
	mine.damage.apply_damage("wing_l", 20.0)
	for i in 3:
		await physics_frame
	scene.session._end_round(1)
	scene.session._end_round(2)
	scene.session._end_round(1)
	scene.session._end_round(1)
	for i in 5:
		await process_frame
	_check(int(Career.current()["credits"]) == 600 and Career.current()["last"]["rounds"] == [3, 1], "the win is paid out and saved (3-1)")
	_check(Career.condition_of("torso") <= 0.5 and Career.condition_of("wing_l") < 1.0, "and the match's damage is kept (wing hit: %d%%)" % roundi(Career.condition_of("wing_l") * 100.0))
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
	_check(hub._title.text == "ROOKIE CONTRACT" and hub.find_child("SignContract", true, false) != null, "picking one shows the rookie contract")
	(hub.find_child("SignContract", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.has_career() and Career.current()["mech"] == "lion" and Career.current()["pilot"] == "Vex", "signing starts the career")
	_check(hub._title.text == "CINDER VALLEY MECHWORKS" and hub.find_child("PlayMatch", true, false) != null, "and opens the team garage with the next match")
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
	_check(hub._title.text == "SHOP" and hub.find_child("Buy_equipment_smoke_screen", true, false) != null, "the garage opens the shop")
	(hub.find_child("Buy_equipment_smoke_screen", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.owns("equipment", "smoke_screen") and hub.find_child("Sell_equipment_smoke_screen", true, false) != null and "Bought" in (hub.find_child("Notice", true, false) as Label).text, "buying there: the card turns to Sell")
	(hub.find_child("CloseShop", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	(hub.find_child("OpenLoadout", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	var page := hub.find_child("StoryLoadout", true, false) as StoryLoadout
	var bought := page.inventory("equipment").filter(func(e: Dictionary) -> bool: return e["id"] == "smoke_screen" and (e["gun"] as Dictionary).is_empty())
	_check(hub._title.text == "LOADOUT" and bought.size() == 1, "the loadout page has a card for the smoke screen")
	page.fit(bought[0], "equipment")
	await process_frame
	await process_frame
	_check(Career.current()["loadout"]["equipment"] == "smoke_screen", "and fitting it puts it on your mech")
	(hub.find_child("CloseLoadout", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	Career.current()["condition"] = {"torso": 0.0, "leg_fl": 0.4}
	hub.render()
	await process_frame
	await process_frame
	_check((hub.find_child("PlayMatch", true, false) as Button).disabled, "with a destroyed part, Play is locked")
	(hub.find_child("OpenRepairs", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == "REPAIRS" and hub.find_child("Replace_torso", true, false) != null and hub.find_child("Repair_leg_fl", true, false) != null, "the repairs screen lists the damage: rebuild or replace the torso, repair the leg")
	(hub.find_child("Repair_torso", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.can_play() and "repaired" in (hub.find_child("Notice", true, false) as Label).text, "rebuilding the torso there")
	(hub.find_child("CloseRepairs", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(not (hub.find_child("PlayMatch", true, false) as Button).disabled, "and Play is open again")
	Career.current()["credits"] = 2000
	(hub.find_child("OpenUpgrades", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(hub._title.text == "PART UPGRADES" and (hub.find_child("Upgrade_armour", true, false) as Button).text == "Upgrade for 1,500 CR", "the part upgrades screen offers armour 1 for 1,500 CR")
	(hub.find_child("Upgrade_armour", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(Career.upgrade_level("armour") == 1 and "level 1" in (hub.find_child("Notice", true, false) as Label).text and (hub.find_child("Upgrade_armour", true, false) as Button).disabled, "buying it, and the next is too dear for what's left")
	(hub.find_child("CloseUpgrades", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check((hub.find_child("UpgradeLine", true, false) as Label).text == "Upgrades: Armour 1", "the garage lists the mech's upgrades")
	_check(hub.find_child("Retire", true, false) == null, "retiring lives in Options, not the hub")
	# Options lists the careers in the pilots' folder: give this one a folder of its own.
	var keep_dir := Career.pilot_dir
	var keep_path := Career.path
	var folder := "user://career_test/retire"
	DirAccess.make_dir_recursive_absolute(folder)
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))
	Career.pilot_dir = folder
	Career.path = folder.path_join("career.json")
	Career.save()
	var account := AccountPanel.new()
	root.add_child(account)
	await process_frame
	var retire := account.find_child("Retire_0", true, false) as Button
	_check(retire != null and "Story career" in _texts(account), "Options > Account lists the story career with a Retire button")
	retire.pressed.emit()
	_check(Career.has_career(), "retiring asks first")
	(account.find_child("AccountConfirm", true, false) as ConfirmationDialog).confirmed.emit()
	await process_frame
	hub.render()
	await process_frame
	await process_frame
	_check(not Career.has_career() and not FileAccess.file_exists(folder.path_join("career.json")) and hub.find_child("Choose_lion", true, false) != null, "and then the hub starts over")
	account.queue_free()
	Career.pilot_dir = keep_dir
	Career.path = keep_path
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
	career["condition"] = (Career.current().get("condition", {}) as Dictionary).duplicate()
	LaunchConfig.career = career


func _clear_scenes() -> void:
	for child in root.get_children():
		if child is MatchScene or child is CareerHub:
			child.queue_free()
	if current_scene != null:
		current_scene.queue_free()
	await process_frame


## Several story pilots, each a career of their own, picked on the main menu.
func _pilots() -> void:
	var folder := "user://career_test/pilots"
	DirAccess.make_dir_recursive_absolute(folder)
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	var keep_dir := Career.pilot_dir
	Career.pilot_dir = folder
	_check(Career.pilot_paths().is_empty() and Career.new_pilot_path() == folder.path_join("career.json"), "no pilots yet: the first goes in career.json")
	Career.use_pilot(Career.new_pilot_path())
	Career.start("Jackson", "lion", 3)
	Career.use_pilot(Career.new_pilot_path())
	_check(Career.path == folder.path_join("career_2.json") and not Career.has_career(), "a new pilot gets a file of their own, with no career yet")
	Career.start("Ava", "pterodactyl", 4)
	_check(Career.pilot_paths() == [folder.path_join("career.json"), folder.path_join("career_2.json")], "both pilots are listed, oldest first")
	var first := Career.pilot_summary(folder.path_join("career.json"))
	_check(first["pilot"] == "Jackson" and first["mech"] == "lion" and str(first["team"]) != "", "a pilot's summary: name, mech and team (%s)" % first)
	_check(Career.path == folder.path_join("career_2.json") and Career.current()["pilot"] == "Ava", "reading a summary doesn't switch pilots")
	Career.path = folder.path_join("career.json")
	Career.reset()
	Career.restore_pilot()
	_check(Career.current()["pilot"] == "Ava", "the pilot chosen last is the one you come back to")
	Career.use_pilot(folder.path_join("career.json"))
	Career.path = "elsewhere"
	Career.restore_pilot()
	_check(Career.path == folder.path_join("career.json"), "and choosing another is remembered")
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var pick: OptionButton = menu.find_child("PilotPick", true, false)
	var picture: MechPreview = menu.find_child("PilotMech", true, false)
	_check(pick != null and pick.item_count == 3 and pick.get_item_text(0).begins_with("Jackson") and pick.get_item_text(2).contains("New pilot"), "the menu's story card lists both pilots and a new one")
	_check(picture != null and picture.visible and picture.mech_id == "lion" and picture.profile, "with the chosen pilot's mech side on, holding still")
	pick.select(1)
	pick.item_selected.emit(1)
	_check(picture.mech_id == "pterodactyl", "picking another pilot shows their mech")
	pick.select(2)
	pick.item_selected.emit(2)
	_check(not picture.visible and (menu.find_child("StoryMode", true, false) as Button).text == "Start career", "a new pilot has no mech yet, and the button starts a career")
	_check(menu.find_child("ManageMechs", true, false) != null, "managing mechs is on the multiplayer card")
	menu.queue_free()
	await process_frame
	Career.pilot_dir = keep_dir


func _texts(node: Node) -> String:
	var out := ""
	for l in node.find_children("*", "Label", true, false):
		out += (l as Label).text + "\n"
	return out
