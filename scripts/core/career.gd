class_name Career
extends RefCounted
## Story mode: your career as a pilot on a three-pilot team, kept on this PC in
## user://career.json and separate from online play (no inventory, online stats or loadouts cross
## over either way). The leagues, teams, starters and the rookie contract are in data/career.json.
##
## A career is a run of seasons of `season_matches` matches each. Every match is a 3v3 against
## another team in your league; the other teams play each other too (worked out, not played), and
## the league table counts wins and losses. Every prize is split by your contract: the team takes
## its cut, the rest is yours. At the end of a season the top `promotion` teams go up a league and
## the bottom `relegation` teams go down (your team moves; the other teams stay in their leagues),
## so the prizes, the other teams and your teammates' skill and gear change with the league.
##
## Credits buy guns, equipment and perks in the shop (`shop` in the data): each is sold from a
## league on, so the shop grows as you climb, and sells back for part of its price. Your loadout
## can only use what you own (the starter's gear is yours from the start).
##
## Damage carries over: each part's health after a match is kept (`condition`, the lowest it got)
## and your next match starts with it. Repairs in the garage put a part back to 100%; the cost
## climbs steeply with the damage (`repairs` in the data), and your team pays its share by your
## contract. A destroyed part must be rebuilt (a repair) or replaced (a new part, all at your cost)
## before you can play; for those, the team lends you the credits if you're short.
##
## {"version", "pilot", "mech", "loadout", "condition", "owned": {"weapon", "equipment", "perk"}, "credits",
##  "earned", "paid_to_team", "spent", "seed",
##  "guns": [generated gun (Guns)...], "gun_slots": {slot: gun uid}, "gun_stock": {"key", "guns"},
##  "contract": {"team", "seasons", "seasons_left", "team_cut", "signing_bonus", "services" (Contracts)},
##  "rank_points", "offers" (when the contract has run out), "moved" (the team you left, this season),
##  "league", "season": {"number", "schedule": [{"opponent", "map"}], "played": [result...],
##  "standings": {team: {"w", "l"}}}, "seasons_done": [{"number", "position", "w", "l", "earned"}],
##  "last": result}

const VERSION := 1
const TABLE_PATH := "res://data/career.json"

static var path: String = SaveDir.file("career.json")
static var _data: Dictionary = {}
static var _loaded: bool = false


## Forgets what was read, so the next call reads the file again (tests, or a new path).
static func reset() -> void:
	_data = {}
	_loaded = false


static func table() -> Dictionary:
	return GameData.read_json(TABLE_PATH)


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_data = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary and int(parsed.get("version", 0)) == VERSION:
			_data = parsed
			# Careers from before the shop own just what their mech carries.
			if not _data.has("owned"):
				_data["owned"] = _gear_of(_data.get("loadout", {}))
			if not _data.has("spent"):
				_data["spent"] = 0
			if not _data.has("upgrades"):
				_data["upgrades"] = {}
			if not _data.has("condition"):
				_data["condition"] = {}
				_data["repairs_paid"] = 0
			# Careers from before contract offers: the rookie contract's services as a dictionary.
			var contract: Dictionary = _data.get("contract", {})
			if not (contract.get("services", null) is Dictionary):
				contract["services"] = (table()["rookie_contract"].get("services", {}) as Dictionary).duplicate(true)
			contract.erase("repair_share")
			if not _data.has("rank_points"):
				_data["rank_points"] = 0
			if not _data.has("offers"):
				_data["offers"] = []
			# Careers from before teammates had personalities: the team's two pilots, as they are.
			if not _data.has("crew"):
				_data["crew"] = []
				if not is_independent():
					_data["crew"] = _crew_for(my_team_id())
			# Careers from before teams moved between leagues: the starting line-ups, with your team
			# swapped into the league it had reached.
			if not _data.has("rosters"):
				var league_id := str(_data.get("league", ""))
				_data["rosters"] = _starting_rosters()
				if league_id != leagues()[0]["id"]:
					var swap: String = str(_data["rosters"][league_id][-1])
					(_data["rosters"][league_id] as Array).erase(swap)
					(_data["rosters"][leagues()[0]["id"]] as Array).erase(my_team_id())
					(_data["rosters"][league_id] as Array).append(my_team_id())
					(_data["rosters"][leagues()[0]["id"]] as Array).append(swap)
				_data["joined"] = []
			_replace_old_guns()
			# Careers from before pilots had records and managers.
			CareerPilots.ensure()
			# A season whose league matches were all played before the playoffs came in starts them.
			if regular_over() and not (_data.get("season", {}) as Dictionary).has("playoffs") and not (_data.get("season", {}) as Dictionary).is_empty():
				_start_playoffs()
			# A contract that ran out with no offers on the table gets them.
			if contract_expired() and (_data["offers"] as Array).is_empty() and (season().get("played", []) as Array).is_empty():
				_data["offers"] = _make_offers()


static func has_career() -> bool:
	_ensure()
	return not _data.is_empty()


# ---------------------------------------------------------------- pilots

## Each story pilot is a career of its own: the first in user://career.json, more in
## user://career_2.json, user://career_3.json and on. The one last chosen is remembered.
## The folder the pilots' saves are in (tests use their own).
static var pilot_dir: String = SaveDir.root()


## The saved pilots' files, oldest first.
static func pilot_paths() -> Array[String]:
	var numbered: Array[int] = []
	var dir := DirAccess.open(pilot_dir)
	if dir != null:
		for file in dir.get_files():
			var middle := file.trim_prefix("career_").trim_suffix(".json")
			if file.begins_with("career_") and file.ends_with(".json") and middle.is_valid_int():
				numbered.append(int(middle))
	numbered.sort()
	var paths: Array[String] = []
	if FileAccess.file_exists(_pilot_path(1)):
		paths.append(_pilot_path(1))
	for n in numbered:
		paths.append(_pilot_path(n))
	return paths


static func _pilot_path(n: int) -> String:
	return pilot_dir.path_join("career.json" if n <= 1 else "career_%d.json" % n)


## A free file for a new pilot.
static func new_pilot_path() -> String:
	var n := 1
	while FileAccess.file_exists(_pilot_path(n)):
		n += 1
	return _pilot_path(n)


## Plays as the pilot saved in `file` (or a new one there), and remembers the choice.
static func use_pilot(file: String) -> void:
	path = file
	reset()
	var out := FileAccess.open(pilot_dir.path_join("pilot.txt"), FileAccess.WRITE)
	if out != null:
		out.store_string(file)


## Goes back to the pilot chosen last time, if their save is still there.
static func restore_pilot() -> void:
	var choice := pilot_dir.path_join("pilot.txt")
	if not FileAccess.file_exists(choice):
		return
	var file := FileAccess.get_file_as_string(choice).strip_edges()
	if file != path and pilot_paths().has(file):
		path = file
		reset()


## What the menu shows of a saved pilot without switching to them:
## {"pilot", "team", "mech", "loadout", "upgrades"}; empty if the file has no career.
static func pilot_summary(file: String) -> Dictionary:
	var keep_path := path
	var keep_data := _data
	var keep_loaded := _loaded
	path = file
	reset()
	var summary := {}
	if has_career():
		summary = {
			"pilot": str(_data.get("pilot", "Pilot")),
			"team": str(my_team().get("name", "")),
			"mech": str(_data.get("mech", "")),
			"loadout": (_data.get("loadout", {}) as Dictionary).duplicate(),
			"upgrades": mech_upgrades(),
		}
	path = keep_path
	_data = keep_data
	_loaded = keep_loaded
	return summary


## The save as it stands (read it; change it through the functions here).
static func current() -> Dictionary:
	_ensure()
	return _data


static func save() -> bool:
	_ensure()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save your career to %s" % path)
		return false
	file.store_string(JSON.stringify(_data, "\t"))
	file.close()
	return true


## Ends the career and deletes its save.
static func retire() -> void:
	_data = {}
	_loaded = true
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path) if path.begins_with("user://") else path)


## Starts a new career: a Mk I starter mech, signed to the player team on the rookie contract.
static func start(pilot: String, mech_id: String, seed: int = -1) -> void:
	var t := table()
	var starter: Dictionary = t["starters"].get(mech_id, {})
	var rookie: Dictionary = t["rookie_contract"]
	if seed < 0:
		seed = randi()
	_loaded = true
	_data = {
		"version": VERSION,
		"pilot": pilot.strip_edges() if pilot.strip_edges() != "" else "Pilot",
		"mech": mech_id,
		"loadout": Loadout.complete(starter.get("loadout", {}), mech_id),
		"owned": _gear_of(starter.get("loadout", {})),
		"condition": {},
		"repairs_paid": 0,
		"upgrades": {},
		"rank_points": 0,
		"offers": [],
		"credits": int(rookie.get("signing_bonus", 0)),
		"spent": 0,
		"earned": 0,
		"paid_to_team": 0,
		"seed": seed,
		"contract": {
			"team": str(t["player_team"]["id"]),
			"seasons": int(rookie["seasons"]),
			"seasons_left": int(rookie["seasons"]),
			"team_cut": float(rookie["team_cut"]),
			"signing_bonus": int(rookie.get("signing_bonus", 0)),
			"services": (rookie.get("services", {}) as Dictionary).duplicate(true),
		},
		"league": str(t["leagues"][0]["id"]),
		"seasons_done": [],
		"last": {},
	}
	_data["rosters"] = _starting_rosters()
	_data["joined"] = []
	_data["crew"] = _crew_for(my_team_id())
	CareerPilots.ensure()
	_data["season"] = _new_season(1)
	# The starter's two guns are yours: plain level 1 ones, ready to be bettered.
	_data["guns"] = []
	_data["gun_slots"] = {}
	for slot in ["primary", "secondary"]:
		var id := str(_data["loadout"][slot])
		if Guns.is_factory(id):
			var g := Guns.factory_record(id)
			g["uid"] = "starter_%s" % slot
			(_data["guns"] as Array).append(g)
			_data["gun_slots"][slot] = g["uid"]
	save()


## Careers from before the standard guns went: each one you owned becomes a generated gun of the
## same sort from your league, fitted where the old one was.
static func _replace_old_guns() -> void:
	_data.erase("ammo")
	if not _data.has("guns"):
		_data["guns"] = []
	if not _data.has("gun_slots"):
		_data["gun_slots"] = {}
	var loadout: Dictionary = _data.get("loadout", {})
	var owned: Dictionary = _data["owned"]
	var league_id := str(_data.get("league", "scrap"))
	var rng := _gun_rng("old guns")
	var swap := func(old: String) -> String:
		var floor_id: String = "rare" if ["ion_cannon", "laser_rockets", "lockon_rockets", "sniper_cannon"].has(old) else "uncommon"
		var g := Guns.roll(league_id, rng, floor_id, [Guns.type_of(Guns.current_id(old))])
		(_data["guns"] as Array).append(g)
		return str(g["uid"])
	# The generated guns already fitted stay: their slots now name the factory gun of their type.
	for slot in ["primary", "secondary"]:
		var g := gun(str((_data["gun_slots"] as Dictionary).get(slot, "")))
		if not g.is_empty() and Guns.base_of(g) == str(loadout.get(slot, "")):
			loadout[slot] = Guns.carrier_of(g)
	var made := {}
	for old: String in (owned.get("weapon", []) as Array).duplicate():
		if Guns.current_id(old) != old:
			(owned["weapon"] as Array).erase(old)
			made[old] = swap.call(old)
	for slot in ["primary", "secondary"]:
		var old := str(loadout.get(slot, ""))
		if Guns.current_id(old) == old:
			continue
		var uid: String = made.get(old, "")
		made.erase(old)  # a second one of the same needs a gun of its own
		if uid == "":
			uid = swap.call(old)
		_data["gun_slots"][slot] = uid
		loadout[slot] = Guns.carrier_of(gun(uid))
	if (owned.get("equipment", []) as Array).has("sniper_rifle"):
		(owned["equipment"] as Array).erase("sniper_rifle")
		swap.call("sniper_cannon")
	if str(loadout.get("equipment", "")) == "sniper_rifle":
		loadout["equipment"] = "none"
	# Too heavy now: the equipment comes off (it's still yours).
	var mech := GameData.get_entry("mechs", str(_data.get("mech", "")))
	if not mech.is_empty() and not loadout.is_empty() and not Loadout.fits(mech, Loadout.complete(loadout, str(_data["mech"]))):
		loadout["equipment"] = "none"
	# A sponsor's gun, or an offer of one, was a standard gun.
	var deals: Array = [_data.get("contract", {}), _data.get("poach", {})]
	deals.append_array(_data.get("offers", []))
	for deal: Dictionary in deals:
		if (deal.get("extra", {}) as Dictionary).has("weapon"):
			deal["extra"] = {}
	if str((_data.get("event", {}) as Dictionary).get("kind", "")) == "black_market" and not _data["event"].has("gun"):
		_data["event"] = {}


static func league() -> Dictionary:
	_ensure()
	for entry: Dictionary in table()["leagues"]:
		if entry["id"] == _data.get("league", ""):
			return entry
	return table()["leagues"][0]


## A team by id: the player's team or one from any league.
static func team(id: String) -> Dictionary:
	var t := table()
	if t["player_team"]["id"] == id:
		return t["player_team"]
	if t.get("independent_team", {}).get("id", "") == id:
		# Your own outfit, named after you.
		var own: Dictionary = (t["independent_team"] as Dictionary).duplicate(true)
		own["name"] = "%s Independent" % str(_data.get("pilot", "Pilot"))
		return own
	for entry: Dictionary in t["leagues"]:
		for other: Dictionary in entry["teams"]:
			if other["id"] == id:
				return other
	return {}


static func my_team() -> Dictionary:
	_ensure()
	return team(str(_data.get("contract", {}).get("team", "")))


## --- The league pyramid ---
## Which teams are in which league this season ({league: [team ids]}, yours included) is saved,
## because teams move: at the end of every season the top teams of each league go up and the
## bottom ones come down, your team among them. The data's league team lists are where they start.

static func _starting_rosters() -> Dictionary:
	var rosters := {}
	for entry: Dictionary in leagues():
		var ids: Array = []
		for other: Dictionary in entry["teams"]:
			ids.append(other["id"])
		rosters[entry["id"]] = ids
	(rosters[leagues()[0]["id"]] as Array).push_front(my_team_id())
	return rosters


static func rosters() -> Dictionary:
	_ensure()
	return _data.get("rosters", {})


## The teams in a league this season, as data entries, yours left out.
static func league_teams(league_id: String = "") -> Array:
	_ensure()
	if league_id == "":
		league_id = str(_data.get("league", ""))
	var list: Array = []
	for id in rosters().get(league_id, []):
		if str(id) != my_team_id():
			list.append(team(str(id)))
	return list


static func league_size(league_id: String = "") -> int:
	_ensure()
	return (rosters().get(league_id if league_id != "" else str(_data.get("league", "")), []) as Array).size()


## A computer team's skill: the league's, or the team's own if that's higher.
static func team_level(entry: Dictionary, league_id: String = "") -> String:
	var order: Array = (GameData.ai_table()["levels"] as Dictionary).keys()
	var floor_level := str(leagues()[league_index(league_id)].get("level", "easy"))
	var own := str(entry.get("level", floor_level))
	return own if order.find(own) > order.find(floor_level) else floor_level


## A season's fixtures: every team in the league once, then rematches up to `season_matches`,
## shuffled, with the maps in turn.
static func _new_season(number: int) -> Dictionary:
	var t := table()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 31 + number
	var opponents: Array = []
	for entry: Dictionary in league_teams():
		opponents.append(entry["id"])
	var order: Array = opponents.duplicate()
	_shuffle(order, rng)
	var extra: Array = opponents.duplicate()
	_shuffle(extra, rng)
	while order.size() < int(t["season_matches"]):
		order.append(extra[order.size() % extra.size()])
	order.resize(int(t["season_matches"]))
	var maps: Array = t["maps"]
	var first_map := rng.randi() % maps.size()
	var schedule: Array = []
	for i in order.size():
		schedule.append({"opponent": order[i], "map": maps[(first_map + i) % maps.size()]})
	var standings := {str(my_team_id()): {"w": 0, "l": 0}}
	for id in opponents:
		standings[id] = {"w": 0, "l": 0}
	return {"number": number, "schedule": schedule, "played": [], "standings": standings, "first_map": first_map, "goal": _goal_for(number, opponents)}


static func my_team_id() -> String:
	return str(_data.get("contract", {}).get("team", table()["player_team"]["id"]))


static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = list[i]
		list[i] = list[j]
		list[j] = swap


static func season() -> Dictionary:
	_ensure()
	return _data.get("season", {})


## Whether the season's 10 league matches are played (the playoffs may still be to come).
static func regular_over() -> bool:
	var s := season()
	return s.is_empty() or _regular_played() >= (s["schedule"] as Array).size()


static func _regular_played() -> int:
	var count := 0
	for result: Dictionary in season().get("played", []):
		if str(result.get("playoff", "")) == "":
			count += 1
	return count


## Whether the season is over: its league matches and its playoffs.
static func season_over() -> bool:
	if not regular_over():
		return false
	var playoffs: Dictionary = season().get("playoffs", {})
	return playoffs.is_empty() or str(playoffs.get("champion", "")) != ""


## The next match: {"index", "opponent", "map"} (and "playoff": "semi" or "final" in the
## playoffs), or empty when the season is over or your playoffs are.
static func next_fixture() -> Dictionary:
	var s := season()
	if s.is_empty():
		return {}
	var index := (s["played"] as Array).size()
	if not regular_over():
		var fixture: Dictionary = (s["schedule"][index] as Dictionary).duplicate()
		fixture["index"] = index
		return fixture
	var playoffs: Dictionary = s.get("playoffs", {})
	var me := my_team_id()
	var opponent := ""
	var stage := ""
	for i in (playoffs.get("semis", []) as Array).size():
		var pair: Array = playoffs["semis"][i]
		if pair.has(me) and str(playoffs["semi_winners"][i]) == "":
			opponent = str(pair[1] if pair[0] == me else pair[0])
			stage = "semi"
	var final: Array = playoffs.get("final", [])
	if stage == "" and final.has(me) and str(playoffs.get("champion", "")) == "":
		opponent = str(final[1] if final[0] == me else final[0])
		stage = "final"
	if stage == "":
		return {}
	var maps: Array = table()["maps"]
	return {"index": index, "opponent": opponent, "map": maps[(int(s.get("first_map", 0)) + index) % maps.size()], "playoff": stage}


## Who flies for a computer team just now.
static func pilots_of(team_id: String) -> Array:
	var pilots := CareerPilots.lineup(team_id).duplicate()
	# A teammate who left you may be flying for them now.
	var former := former_on(team_id)
	if not former.is_empty() and not pilots.is_empty() and not pilots.has(former["name"]):
		pilots[0] = former["name"]
	return pilots


## The computer pilots for a fixture, for NetSession.start_offline: your two teammates on team 1
## and the opposing team on team 2. [{"name", "mech", "team", "level", "loadout"}, ...]
static func match_roster(fixture: Dictionary) -> Array:
	var mine := my_team()
	var roster: Array = []
	# Every mech in a league has its part upgrades at that league's level, yours excepted.
	var tuned := PartUpgrades.all_at(PartUpgrades.league_level(str(_data.get("league", ""))))
	# Your teammates get the team's mechanic tuning too.
	var team_tuned := tuned.duplicate()
	if not (service("tuning", {}) as Dictionary).is_empty():
		team_tuned["tuning"] = (service("tuning", {}) as Dictionary).duplicate()
	for mate: Dictionary in teammates():
		# Each teammate's own skill, style and chemistry with you; the orders you gave.
		var mate_tuned := team_tuned.duplicate(true)
		var bonus := chemistry_bonus(mate)
		if not bonus.is_empty():
			var tuning: Dictionary = mate_tuned.get("tuning", {})
			for key: String in bonus:
				tuning[key] = float(tuning.get(key, 0.0)) + float(bonus[key])
			mate_tuned["tuning"] = tuning
		_bring_guns(mate_tuned, teammate_loadout(), fixture, str(mate["name"]))
		var flies := CareerPilots.for_match(str(mate["name"]), mate_level(mate), str(mate.get("personality", "")))
		roster.append({"name": mate["name"], "mech": mate["mech"], "team": 1, "traits": flies["traits"], "style": flies["style"], "morale": flies["morale"], "level": mate_level(mate), "loadout": teammate_loadout(), "upgrades": mate_tuned, "paint": _team_paint(mine),
			"careful": bool(_personality(mate).get("careful", true)), "order": order_for(str(mate["name"])),
			"personality": str(mate.get("personality", "")), "chemistry": int(mate.get("chemistry", 0))})
	var them := team(str(fixture.get("opponent", "")))
	var mechs: Array = them.get("mechs", [])
	var pilots := pilots_of(str(fixture.get("opponent", "")))
	for i in mechs.size():
		var who := str(pilots[i]) if i < pilots.size() else "Pilot %d" % (i + 1)
		var flies := CareerPilots.for_match(who, team_level(them))
		var their_tuned := tuned.duplicate()
		_bring_guns(their_tuned, them.get("loadout", {}), fixture, "%s %d" % [them.get("id", ""), i])
		roster.append({"name": who, "mech": mechs[i], "team": 2, "traits": flies["traits"], "style": flies["style"], "morale": flies["morale"], "level": team_level(them), "loadout": them.get("loadout", {}), "upgrades": their_tuned, "paint": _team_paint(them)})
	return roster


## A computer team's mechs wear its colour as the body, with a dark trim and a shade of it as
## detail.
static func _team_paint(entry: Dictionary) -> String:
	var hex := str(entry.get("color", ""))
	if not Color.html_is_valid(hex):
		return ""
	var colour := Color.html(hex)
	return PaintScheme.make({"primary": hex, "accent": "#2b2f33", "dark": "#" + colour.darkened(0.4).to_html(false)})


## What a match pays: the prize for a win or a loss (nothing for a forfeit), the team's cut and
## the rest, which is yours. Playoff matches pay `prize_mult` times as much, and winning the
## final adds the title bonus (`title_bonus_wins` league wins' worth). {"prize", "team_cut",
## "paid", "title_bonus"}
static func payout(won: bool, forfeit: bool = false, stage: String = "") -> Dictionary:
	_ensure()
	var l := league()
	var prize := 0 if forfeit else int(l["prize_win"] if won else l["prize_loss"])
	var bonus := 0
	if stage != "":
		var playoffs: Dictionary = table()["playoffs"]
		prize = int(round(prize * float(playoffs["prize_mult"])))
		if stage == "final" and won and not forfeit:
			bonus = int(l["prize_win"]) * int(playoffs["title_bonus_wins"])
			prize += bonus
	var cut := int(round(prize * minf(1.0, float(_data["contract"]["team_cut"]) + float(week().get("cut_up", 0.0)))))
	var win_bonus := int(round(int(l["prize_win"]) * float(service("win_bonus", 0.0)))) if won and not forfeit else 0
	return {"prize": prize, "team_cut": cut, "paid": prize - cut + win_bonus, "title_bonus": bonus, "win_bonus": win_bonus}


## Records the next fixture's result, pays out, plays the league's other matches that round (or
## moves the playoffs on), and saves. Returns the result: {"opponent", "map", "won", "rounds":
## [ours, theirs], "kills", "deaths", "forfeit", "playoff", "prize", "team_cut", "paid",
## "title_bonus"}.
static func record_result(won: bool, rounds: Array, kills: int, deaths: int, forfeit: bool = false, wear: Dictionary = {}, pilots: Dictionary = {}) -> Dictionary:
	var fixture := next_fixture()
	if fixture.is_empty():
		return {}
	if forfeit:
		won = false
	var stage := str(fixture.get("playoff", ""))
	var result := {
		"opponent": fixture["opponent"], "map": fixture["map"], "won": won,
		"rounds": [int(rounds[0]), int(rounds[1])] if rounds.size() == 2 else [0, 0],
		"kills": kills, "deaths": deaths, "forfeit": forfeit, "playoff": stage,
	}
	result.merge(payout(won, forfeit, stage))
	# Salvage rights pay per kill; your results build your pilot rank.
	result["salvage"] = 0 if forfeit else kills * int(round(int(league()["prize_win"]) * float(service("salvage", 0.0))))
	# Beating a rival (a team you left for another) pays a bonus.
	result["rival"] = is_rival(str(fixture["opponent"]))
	result["rival_bonus"] = int(round(int(league()["prize_win"]) * float(table()["contracts"].get("rival_bonus", 0.0)))) if result["rival"] and won and not forfeit else 0
	result["paid"] = int(result["paid"]) + int(result["salvage"]) + int(result["rival_bonus"])
	# A poaching offer not taken before the season's first match lapses.
	_data["poach"] = {}
	_apply_extra(result, won, forfeit)
	_apply_week(result, won, forfeit, wear)
	_apply_goal(result, won, forfeit)
	if not forfeit:
		_grow_chemistry(won)
	# An independent pays the pilots it hired.
	if is_independent():
		result["hire_fee"] = hire_fee()
		result["paid"] = int(result["paid"]) - int(result["hire_fee"])
	var points := kills * Contracts.rank_points("kill")
	if int(result["rival_bonus"]) > 0:
		points += Contracts.rank_points("rival_win")
	if not forfeit:
		points += Contracts.rank_points("win" if won else "loss")
	if stage == "final" and won:
		points += Contracts.rank_points("title")
	result["rank_points"] = _add_rank_points(points)
	_data["credits"] = int(_data["credits"]) + int(result["paid"])
	_data["earned"] = int(_data["earned"]) + int(result["paid"])
	_data["paid_to_team"] = int(_data["paid_to_team"]) + int(result["team_cut"])
	_add_wear(wear)
	_drop_loot(result, won, forfeit, stage)
	var s: Dictionary = _data["season"]
	(s["played"] as Array).append(result)
	if stage == "":
		var standings: Dictionary = s["standings"]
		_tally(standings, my_team_id(), won)
		_tally(standings, str(fixture["opponent"]), not won)
		_play_other_matches(standings, str(fixture["opponent"]), int(fixture["index"]))
		if regular_over():
			_start_playoffs()
	else:
		_playoff_result(stage, my_team_id() if won else str(fixture["opponent"]))
	_data["last"] = result
	# How it went for the computer pilots in it, and what their managers make of that.
	CareerPilots.after_yours(str(fixture["opponent"]), won, pilots)
	# Something may come up before the next match.
	_data["event"] = {}
	if stage == "" and not regular_over():
		_roll_event()
	save()
	return result


static func _tally(standings: Dictionary, id: String, won: bool) -> void:
	var row: Dictionary = standings.get(id, {"w": 0, "l": 0})
	row["w" if won else "l"] = int(row["w" if won else "l"]) + 1
	standings[id] = row


## A worked-out match between two computer teams: the stronger is likelier to win. True if `a` wins.
static func _sim_match(a: Dictionary, b: Dictionary, rng: RandomNumberGenerator) -> bool:
	var chance := clampf(0.5 + (CareerPilots.strength(a) - CareerPilots.strength(b)) * 0.8, 0.1, 0.9)
	return rng.randf() < chance


## The rest of the league plays the same round: the teams not facing you pair up.
static func _play_other_matches(standings: Dictionary, busy: String, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 7919 + int(season().get("number", 1)) * 101 + index
	var free: Array = []
	for entry: Dictionary in league_teams():
		if entry["id"] != busy:
			free.append(entry)
	_shuffle(free, rng)
	for i in range(0, free.size() - 1, 2):
		var a_wins := _sim_match(free[i], free[i + 1], rng)
		_tally(standings, free[i]["id"], a_wins)
		_tally(standings, free[i + 1]["id"], not a_wins)
		CareerPilots.worked_out(str(free[i]["id"]), a_wins)
		CareerPilots.worked_out(str(free[i + 1]["id"]), not a_wins)


## --- Playoffs ---
## After the league matches, the top `playoffs.teams` (4) play for the league title: 1st against
## 4th and 2nd against 3rd in the semi-finals, then the final. You play your own playoff
## matches; the others are worked out. Promotion and relegation still go by the table.

static func _start_playoffs() -> void:
	var s: Dictionary = _data["season"]
	if s.has("playoffs"):
		return
	var seeds: Array = []
	for row: Dictionary in standings().slice(0, int(table()["playoffs"]["teams"])):
		seeds.append(row["team"])
	s["playoffs"] = {"seeds": seeds, "semis": [[seeds[0], seeds[3]], [seeds[1], seeds[2]]], "semi_winners": ["", ""], "final": [], "champion": ""}
	_advance_playoffs()


## Plays every playoff match that doesn't involve you, as far as the bracket allows.
static func _advance_playoffs() -> void:
	var playoffs: Dictionary = _data["season"]["playoffs"]
	var me := my_team_id()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 4973 + int(season().get("number", 1))
	for i in 2:
		var pair: Array = playoffs["semis"][i]
		if str(playoffs["semi_winners"][i]) == "" and not pair.has(me):
			playoffs["semi_winners"][i] = pair[0] if _sim_match(team(pair[0]), team(pair[1]), rng) else pair[1]
	if (playoffs["final"] as Array).is_empty() and str(playoffs["semi_winners"][0]) != "" and str(playoffs["semi_winners"][1]) != "":
		playoffs["final"] = [playoffs["semi_winners"][0], playoffs["semi_winners"][1]]
	var final: Array = playoffs["final"]
	if not final.is_empty() and str(playoffs["champion"]) == "" and not final.has(me):
		playoffs["champion"] = final[0] if _sim_match(team(final[0]), team(final[1]), rng) else final[1]


static func _playoff_result(stage: String, winner: String) -> void:
	var playoffs: Dictionary = _data["season"]["playoffs"]
	if stage == "semi":
		for i in 2:
			if (playoffs["semis"][i] as Array).has(my_team_id()):
				playoffs["semi_winners"][i] = winner
	else:
		playoffs["champion"] = winner
	_advance_playoffs()


static func playoffs() -> Dictionary:
	return season().get("playoffs", {})


## How far you got in this season's playoffs: "champion", "final" (lost it), "semi" (lost it),
## "none" (not in them), or "" before they're decided.
static func playoff_finish() -> String:
	var p := playoffs()
	if p.is_empty():
		return ""
	var me := my_team_id()
	if not (p["seeds"] as Array).has(me):
		return "none"
	if str(p["champion"]) == me:
		return "champion"
	if (p["final"] as Array).has(me):
		return "final" if str(p["champion"]) != "" else ""
	for i in 2:
		if (p["semis"][i] as Array).has(me) and str(p["semi_winners"][i]) != "":
			return "semi"
	return ""


## The league table, best first: [{"team", "name", "w", "l", "mine"}, ...]. Ties go to fewer
## losses, then the name.
static func standings() -> Array:
	return _ranked(season().get("standings", {}))


static func _ranked(table_now: Dictionary) -> Array:
	var rows: Array = []
	for id: String in table_now:
		rows.append({"team": id, "name": str(team(id).get("name", id)), "w": int(table_now[id]["w"]), "l": int(table_now[id]["l"]), "mine": id == my_team_id()})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["w"] != b["w"]:
			return a["w"] > b["w"]
		if a["l"] != b["l"]:
			return a["l"] < b["l"]
		return a["name"] < b["name"])
	return rows


## Your team's place in the league table, from 1.
static func position() -> int:
	var rows := standings()
	for i in rows.size():
		if rows[i]["mine"]:
			return i + 1
	return rows.size()


static func contract_expired() -> bool:
	_ensure()
	return int(_data.get("contract", {}).get("seasons_left", 0)) <= 0


static func leagues() -> Array:
	return table()["leagues"]


static func league_index(league_id: String = "") -> int:
	_ensure()
	if league_id == "":
		league_id = str(_data.get("league", ""))
	for i in leagues().size():
		if leagues()[i]["id"] == league_id:
			return i
	return 0


## Where a place in a league's table leaves a team: "up" (promoted), "down" (relegated) or
## "stay". The top league has no promotion and the bottom one no relegation.
static func outcome_for(place: int, league_id: String = "") -> String:
	var t := table()
	var index := league_index(league_id)
	var teams := league_size(league_id)
	if place <= int(t.get("promotion", 0)) and index < leagues().size() - 1:
		return "up"
	if place > teams - int(t.get("relegation", 0)) and index > 0:
		return "down"
	return "stay"


## Where the season (as the table stands) leaves your team, as outcome_for.
static func season_outcome() -> String:
	return outcome_for(position())


## The tables of the leagues you're not in: a whole season of worked-out matches.
static func _sim_league(league_id: String, number: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 2909 + number * 37 + league_index(league_id)
	var teams: Array = []
	var table_now := {}
	for id in rosters()[league_id]:
		teams.append(team(str(id)))
		table_now[str(id)] = {"w": 0, "l": 0}
	for round_number in int(table()["season_matches"]):
		_shuffle(teams, rng)
		for i in range(0, teams.size() - 1, 2):
			var a_wins := _sim_match(teams[i], teams[i + 1], rng)
			_tally(table_now, teams[i]["id"], a_wins)
			_tally(table_now, teams[i + 1]["id"], not a_wins)
	return _ranked(table_now)


## After the season (and its playoffs): files the season's summary; moves the top teams of every
## league up and the bottom ones down, yours by its place in its table; counts down the contract;
## and starts the next season.
static func finish_season() -> void:
	if not season_over():
		return
	var s := season()
	var mine: Dictionary = s["standings"].get(my_team_id(), {"w": 0, "l": 0})
	var earned := 0
	for result: Dictionary in s["played"]:
		earned += int(result.get("paid", 0))
	var moved := season_outcome()
	var from := str(_data["league"])
	var number := int(s["number"])
	(_data["seasons_done"] as Array).append({"number": number, "league": from, "position": position(), "w": int(mine["w"]), "l": int(mine["l"]), "earned": earned, "moved": moved, "playoffs": playoff_finish(), "champion": str(playoffs().get("champion", ""))})
	# Every league's final table: yours as played, the others worked out.
	var tables := {}
	for entry: Dictionary in leagues():
		tables[entry["id"]] = standings() if entry["id"] == from else _sim_league(entry["id"], number)
		if entry["id"] != from:
			CareerPilots.season_elsewhere(tables[entry["id"]])
	var going := {}  # team id -> league it moves to
	for entry: Dictionary in leagues():
		var rows: Array = tables[entry["id"]]
		for place in rows.size():
			var outcome := outcome_for(place + 1, entry["id"])
			if outcome != "stay":
				going[rows[place]["team"]] = leagues()[league_index(entry["id"]) + (1 if outcome == "up" else -1)]["id"]
	var joined: Array = []
	for id: String in going:
		for league_id: String in rosters():
			(rosters()[league_id] as Array).erase(id)
		(rosters()[going[id]] as Array).append(id)
	_data["league"] = going.get(my_team_id(), from)
	for id: String in going:
		if going[id] == _data["league"] and id != my_team_id():
			joined.append({"team": id, "from": _league_of_before(id, tables)})
	_data["joined"] = joined
	if moved == "up":
		_add_rank_points(Contracts.rank_points("promotion"))
	var goal: Dictionary = s.get("goal", {})
	if str(goal.get("kind", "")) == "promotion":
		goal["done"] = moved == "up"
		if goal["done"]:
			_data["credits"] = int(_data["credits"]) + int(goal["reward"])
			_data["earned"] = int(_data["earned"]) + int(goal["reward"])
	(_data["seasons_done"] as Array)[-1]["goal"] = goal.duplicate()
	# How the season went with the team: its trust in you, and the contract's clause.
	var all_done: Array = _data["seasons_done"]
	var rank_before := int(all_done[-2].get("rank", 0)) if all_done.size() > 1 else 0
	var games := int(mine["w"]) + int(mine["l"])
	var rate := float(mine["w"]) / games if games > 0 else 0.0
	var done: Dictionary = (_data["seasons_done"] as Array)[-1]
	var trust_before := trust()
	if rate >= float(table()["contracts"]["renegotiate"]["min_win_rate"]):
		_change_trust("good_season")
	elif rate < 0.4:
		_change_trust("bad_season")
	if moved == "up":
		_change_trust("promotion")
	if playoff_finish() == "champion":
		_change_trust("title")
	var contract: Dictionary = _data["contract"]
	var released := false
	var clause: Dictionary = contract.get("clause", {})
	if not clause.is_empty():
		var met := clause_met(clause, int(done["position"]), rate)
		done["clause"] = "met" if met else "missed"
		if met:
			_change_trust("clause_met")
		else:
			_change_trust("clause_missed")
			var c: Dictionary = table()["contracts"]
			if trust() < int(c["trust"]["release_below"]):
				released = true
			else:
				contract["team_cut"] = snappedf(minf(float(contract["team_cut"]) + float(c["clauses"]["penalty_cut"]), float(c["max_cut"])), 0.01)
				done["clause"] = "penalty"
	done["trust"] = trust() - trust_before
	done["rank"] = int(rank()["index"])
	contract["seasons_left"] = 0 if released else maxi(0, int(contract["seasons_left"]) - 1)
	done["released"] = released
	_data["released"] = released
	_crew_season(rate)
	CareerPilots.new_season()
	_data["season"] = _new_season(number + 1)
	_data["last"] = {}
	_data["moved"] = {}
	_data["poach"] = {}
	_data["asked"] = false
	if contract_expired():
		_data["offers"] = _make_offers(not released)
	else:
		_roll_poach(int(rank()["index"]) > rank_before or str(season().get("goal", {}).get("kind", "")) == "offer")
	_data["event"] = {}
	_data["week"] = {}
	save()


static func _league_of_before(id: String, tables: Dictionary) -> String:
	for league_id: String in tables:
		for row: Dictionary in tables[league_id]:
			if row["team"] == id:
				return league_id
	return ""


## The teams that came into your league at the start of this season: [{"team", "from"}, ...].
static func joined() -> Array:
	_ensure()
	return _data.get("joined", [])


## Puts your team in a league (for tests and set-ups): it swaps places with that league's last team.
static func place_in(league_id: String) -> void:
	_ensure()
	var from := str(_data["league"])
	if from == league_id:
		return
	var swap: String = str(rosters()[league_id][-1])
	(rosters()[league_id] as Array).erase(swap)
	(rosters()[from] as Array).erase(my_team_id())
	(rosters()[league_id] as Array).append(my_team_id())
	(rosters()[from] as Array).append(swap)
	_data["league"] = league_id
	_data["season"] = _new_season(int(season().get("number", 1)))
	save()


## --- Contracts, offers and your pilot rank ---
## When your contract runs out (at the end of its last season), your team and a few others make
## offers (`contracts` in the data). The teams are from your league, and from the league above
## once you're a Veteran (`reach`: how many leagues up each rank hears from). A team's cut starts at its base cut (its profile) and drops the better you fit
## it, the higher your rank, and if you're re-signing; each offer brings the team's services. Signing
## with another team moves you to it: its league, its two pilots as your teammates.

## A contract service of yours (see Contracts), or `default` without it.
static func service(key: String, default: Variant = null) -> Variant:
	return services().get(key, default)


## Your contract's services, with your loyalty perks with the team added (`contracts.loyalty`:
## a bigger repair share, a parts discount).
static func services() -> Dictionary:
	_ensure()
	var raw: Variant = _data.get("contract", {}).get("services", {})
	var result: Dictionary = (raw as Dictionary).duplicate(true) if raw is Dictionary else {}
	if bool(week().get("no_team_repairs", false)):
		result["repair_share"] = 0.0
		result["insurance"] = 0.0
		return result
	for perk: Dictionary in loyalty_perks():
		if perk.has("repair_share"):
			result["repair_share"] = minf(1.0, float(result.get("repair_share", 0.0)) + float(perk["repair_share"]))
		if perk.has("parts_discount"):
			var discount: Dictionary = result.get("parts_discount", {})
			discount["all"] = maxf(float(discount.get("all", 0.0)), float(perk["parts_discount"]))
			result["parts_discount"] = discount
	return result


## --- Your teammates ---
## Your two teammates (`crew` in the save) are pilots with a personality (`crew.personalities`):
## a cocky ace flies boldly, a steady veteran covers you, a nervous rookie starts a level down and
## grows. Each has a skill (levels above or below the team's) that grows after a good season, a
## chemistry with you (0 to 100) that playing together builds and that gives small bonuses in a
## match (`crew.chemistry`), and lines for the garage. At the end of a season a teammate may leave
## (or retire, for an old hand); a new pilot from the pool takes the seat, and the one who left
## turns up on another team, which may be one you meet.

static func _crew_for(team_id: String) -> Array:
	var crew: Array = []
	var kinds: Array = (table()["crew"]["personalities"] as Dictionary).keys()
	for mate: Dictionary in teammates_of(team_id):
		var kind := str(mate.get("personality", kinds[absi(hash(str(mate["name"]))) % kinds.size()]))
		crew.append(_new_mate(str(mate["name"]), str(mate["mech"]), kind, str(mate.get("about", ""))))
	return crew


static func _new_mate(name: String, mech_id: String, kind: String, about: String = "") -> Dictionary:
	var info: Dictionary = table()["crew"]["personalities"].get(kind, {})
	return {"name": name, "mech": mech_id, "personality": kind, "about": about if about != "" else str(info.get("name", "")),
		"skill": int(info.get("start_skill", 0)), "chemistry": 0, "seasons": 0}


static func _personality(mate: Dictionary) -> Dictionary:
	return table()["crew"]["personalities"].get(str(mate.get("personality", "")), {})


## A teammate's AI level: the team's (teammate_level) moved by their own skill.
static func mate_level(mate: Dictionary) -> String:
	var order: Array = (GameData.ai_table()["levels"] as Dictionary).keys()
	var index := clampi(order.find(teammate_level()) + int(mate.get("skill", 0)), 0, order.size() - 1)
	return str(order[index])


## The in-match bonus a teammate's chemistry with you gives (stat changes, as tuning).
static func chemistry_bonus(mate: Dictionary) -> Dictionary:
	var best := {}
	for step: Dictionary in table()["crew"]["chemistry"]["bonuses"]:
		if int(mate.get("chemistry", 0)) >= int(step["at"]):
			best = step.duplicate()
			best.erase("at")
	return best


static func _grow_chemistry(won: bool) -> void:
	var c: Dictionary = table()["crew"]["chemistry"]
	for mate: Dictionary in _data.get("crew", []):
		mate["chemistry"] = mini(100, int(mate.get("chemistry", 0)) + int(c["win" if won else "loss"]))


## A teammate's line for the garage: before the match, or about the last one.
static func mate_line(mate: Dictionary) -> String:
	var lines: Dictionary = _personality(mate).get("lines", {})
	var last: Dictionary = _data.get("last", {})
	var key := "before" if last.is_empty() else ("win" if bool(last.get("won", false)) else "loss")
	var list: Array = lines.get(key, [])
	if list.is_empty():
		return ""
	var index := absi(hash(str(mate["name"]))) + (season().get("played", []) as Array).size() + int(season().get("number", 1)) * 3
	return str(list[index % list.size()])


## At the end of a season: teammates who did well grow, everyone's a season older, and some move
## on (`leave_chance`, or retiring after `retire_after` seasons); a pilot from the pool replaces
## each, and the leaver joins another team. The changes are kept as news for the garage.
static func _crew_season(rate: float) -> void:
	var c: Dictionary = table()["crew"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 3301 + (_data.get("seasons_done", []) as Array).size() * 13
	var news: Array = []
	var crew: Array = _data.get("crew", [])
	for i in crew.size():
		var mate: Dictionary = crew[i]
		var info := _personality(mate)
		mate["seasons"] = int(mate.get("seasons", 0)) + 1
		if rate >= float(c["growth"]["min_win_rate"]) or int(mate.get("skill", 0)) < 0:
			if int(mate.get("skill", 0)) < int(c["growth"]["max_above"]):
				mate["skill"] = int(mate.get("skill", 0)) + 1
				CareerPilots.sharpen(CareerPilots.record(str(mate["name"])), 5.0)
				news.append({"kind": "grew", "name": mate["name"]})
		var retire_after := int(info.get("retire_after", 0))
		var retiring := retire_after > 0 and int(mate["seasons"]) >= retire_after
		if retiring or rng.randf() < float(info.get("leave_chance", 0.0)):
			var taken: Array = []
			for other: Dictionary in crew:
				taken.append(other["name"])
			for gone: Dictionary in _data.get("former", []):
				taken.append(gone["name"])
			var fresh: Array = []
			for entry: Dictionary in c["pool"]:
				if not taken.has(entry["name"]) and not (_data.get("pilots", {}) as Dictionary).has(entry["name"]):
					fresh.append(entry)
			if fresh.is_empty():
				continue
			var pick: Dictionary = fresh[rng.randi() % fresh.size()]
			var replacement := _new_mate(str(pick["name"]), str(mate["mech"]), str(pick["personality"]))
			if retiring:
				news.append({"kind": "retired", "name": mate["name"], "new": replacement["name"]})
			else:
				var teams: Array = []
				for league_id: String in rosters():
					if league_rank(league_id) >= league_rank(str(_data["league"])) - 1:
						for id in rosters()[league_id]:
							if str(id) != my_team_id() and str(id) != str(table().get("independent_team", {}).get("id", "")):
								teams.append(str(id))
				var to := str(teams[rng.randi() % teams.size()]) if not teams.is_empty() else ""
				if not _data.has("former"):
					_data["former"] = []
				(_data["former"] as Array).append({"name": mate["name"], "mech": mate["mech"], "team": to})
				if to != "":
					CareerPilots.joined_team(str(mate["name"]), to)
				news.append({"kind": "left", "name": mate["name"], "team": to, "new": replacement["name"]})
			crew[i] = replacement
			CareerPilots.record(str(replacement["name"]), mate_level(replacement), str(replacement["personality"]))
	_data["crew_news"] = news


## News about your teammates from the end of last season: [{"kind": "grew" / "left" / "retired",
## "name", "team" (where a leaver went), "new" (who took the seat)}].
static func crew_news() -> Array:
	_ensure()
	return _data.get("crew_news", [])


## A former teammate now flying for a team ({} if none).
static func former_on(team_id: String) -> Dictionary:
	_ensure()
	for gone: Dictionary in _data.get("former", []):
		if str(gone.get("team", "")) == team_id:
			return gone
	return {}


## --- Events between matches ---
## After a league match, something may come up before the next (`events`): a teammate is injured
## and a stand-in flies for a match or three; a sponsor's challenge (win without a part destroyed,
## for a bonus); the owner is short of money (a bigger cut this match, no team repairs this week,
## or say no); a black-market dealer with a gun from a league up (cheap, can't be sold, and the
## team doesn't like it); the weather (night or fog for the next match); or a press day (humble
## for trust, confident for fame, or quiet). An unanswered event lapses at the next match. What
## the answers set for the next match is `week`, cleared once it's played.

static func event() -> Dictionary:
	_ensure()
	return _data.get("event", {})


static func week() -> Dictionary:
	_ensure()
	return _data.get("week", {})


static func _roll_event() -> void:
	var e: Dictionary = table().get("events", {})
	if e.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 1709 + int(season().get("number", 1)) * 97 + (season().get("played", []) as Array).size()
	if rng.randf() >= float(e["chance"]):
		return
	var kinds: Dictionary = e["kinds"]
	var total := 0.0
	for kind: String in kinds:
		total += float(kinds[kind].get("weight", 1.0))
	var roll := rng.randf() * total
	var picked := ""
	for kind: String in kinds:
		roll -= float(kinds[kind].get("weight", 1.0))
		if roll <= 0.0 and picked == "":
			picked = kind
	_data["event"] = _make_event(picked if picked != "" else str(kinds.keys()[0]), rng)


## An event of a kind, with what it needs: {"kind", ...}. {} if it can't happen now.
static func _make_event(kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var e: Dictionary = table()["events"]
	var k: Dictionary = e["kinds"].get(kind, {})
	var prize := int(league()["prize_win"])
	match kind:
		"injury":
			var crew: Array = _data.get("crew", [])
			var fit: Array = []
			for i in crew.size():
				if int(crew[i].get("injured", 0)) <= 0:
					fit.append(i)
			if fit.is_empty():
				return {}
			var who: int = fit[rng.randi() % fit.size()]
			var matches: Array = k["matches"]
			var names: Array = e["stand_ins"]
			crew[who]["injured"] = rng.randi_range(int(matches[0]), int(matches[1]))
			crew[who]["stand_in"] = str(names[rng.randi() % names.size()])
			return {"kind": "injury", "name": crew[who]["name"], "matches": crew[who]["injured"], "stand_in": crew[who]["stand_in"]}
		"challenge":
			return {"kind": "challenge", "sponsor": str(Guns._pick(Guns.table()["makers"], rng)["name"]), "bonus": int(round(prize * float(k["bonus_wins"])))}
		"owner":
			return {"kind": "owner"}
		"black_market":
			# A gun from the league above, rare or better, for less than the market asks.
			var above := mini(league_index() + 1, leagues().size() - 1)
			var offered := Guns.roll(str(leagues()[above]["id"]), rng, "rare")
			return {"kind": "black_market", "gun": offered, "price": int(round(Guns.price(offered) * float(k["price_mult"]) / 10.0)) * 10}
		"weather":
			var list: Array = k["kinds"]
			var weather := str(list[rng.randi() % list.size()])
			_data["week"] = {"weather": weather}
			return {"kind": "weather", "weather": weather, "map": str(next_fixture().get("map", ""))}
		"press":
			return {"kind": "press"}
	return {}


## The choices an event offers ([] for news that needs no answer): [{"id", "text"}, ...].
static func event_choices(e: Dictionary = {}) -> Array:
	if e.is_empty():
		e = event()
	match str(e.get("kind", "")):
		"challenge":
			return [{"id": "accept", "text": "Take it on"}, {"id": "decline", "text": "No thanks"}]
		"owner":
			return [{"id": "share", "text": "Take a smaller share this match"}, {"id": "repairs", "text": "Do without team repairs this week"}, {"id": "refuse", "text": "Say no"}]
		"black_market":
			return [{"id": "buy", "text": "Buy it (%s)" % _credits_text(int(e["price"]))}, {"id": "decline", "text": "Walk away"}]
		"press":
			return [{"id": "humble", "text": "Humble"}, {"id": "confident", "text": "Confident"}, {"id": "quiet", "text": "Keep it quiet"}]
	return []


## Answers the event. Returns what happened, in a line.
static func answer_event(choice: String) -> String:
	_ensure()
	var e := event()
	var k: Dictionary = table()["events"]["kinds"].get(str(e.get("kind", "")), {})
	if e.is_empty() or bool(e.get("answered", false)):
		return ""
	var said := ""
	var w: Dictionary = _data.get("week", {})
	match str(e["kind"]) + "/" + choice:
		"challenge/accept":
			w["challenge"] = int(e["bonus"])
			said = "Challenge on: win the next match without a part destroyed for %s." % _credits_text(int(e["bonus"]))
		"owner/share":
			w["cut_up"] = float(k["cut_up"])
			_change_trust_by(int(k["share_trust"]))
			said = "The team takes %d%% more of the next prize, and won't forget it." % roundi(float(k["cut_up"]) * 100.0)
		"owner/repairs":
			w["no_team_repairs"] = true
			_change_trust_by(int(k["repairs_trust"]))
			said = "No team repairs until the next match: the bills are all yours."
		"owner/refuse":
			_change_trust_by(int(k["refuse_trust"]))
			said = "The owner isn't happy."
		"black_market/buy":
			if int(_data["credits"]) < int(e["price"]):
				return "You need %s more." % _credits_text(int(e["price"]) - int(_data["credits"]))
			if guns().size() >= int(Guns.table()["locker"]):
				return "Your inventory is full: sell something first."
			_data["credits"] = int(_data["credits"]) - int(e["price"])
			_data["spent"] = int(_data.get("spent", 0)) + int(e["price"])
			if not _data.has("guns"):
				_data["guns"] = []
			(_data["guns"] as Array).append(e["gun"])
			if not _data.has("hot"):
				_data["hot"] = []
			(_data["hot"] as Array).append(str(e["gun"]["uid"]))
			_change_trust_by(int(k["trust"]))
			said = "The %s is yours. It can't be sold on, and the team has heard about it." % Guns.gun_name(e["gun"])
		"press/humble":
			_change_trust_by(int(k["humble_trust"]))
			said = "The team likes a humble pilot."
		"press/confident":
			_add_rank_points(int(k["confident_points"]))
			said = "The fans love it: your name gets around."
		_:
			said = ""
	_data["week"] = w
	e["answered"] = true
	e["said"] = said
	save()
	return said


## What the week's answers do to a match: the challenge's bonus (or the sponsor's upset). Clears
## the week and counts down injuries.
static func _apply_week(result: Dictionary, won: bool, forfeit: bool, wear: Dictionary) -> void:
	var w := week()
	if w.has("challenge"):
		var lost_part := false
		for part: String in wear:
			lost_part = lost_part or float(wear[part]) <= 0.0
		if won and not forfeit and not lost_part:
			result["challenge_bonus"] = int(w["challenge"])
			result["paid"] = int(result["paid"]) + int(w["challenge"])
		else:
			result["challenge_failed"] = true
			_change_trust_by(int(table()["events"]["kinds"]["challenge"]["fail_trust"]))
	if w.has("cut_up"):
		result["cut_up"] = float(w["cut_up"])
	result["weather"] = str(w.get("weather", ""))
	for mate: Dictionary in _data.get("crew", []):
		if int(mate.get("injured", 0)) > 0:
			mate["injured"] = int(mate["injured"]) - 1
	_data["week"] = {}


## --- Season goals ---
## The first three seasons each have a goal (`goals.seasons`): promotion (a bonus if you go up),
## beating the league's strongest team (a sponsor's bonus the first time), and then a bigger team's
## offer to buy you out. Later seasons have the career goals: the Championship title, a fully
## upgraded mech and Legend rank.

static func _goal_for(number: int, opponents: Array) -> Dictionary:
	var list: Array = table().get("goals", {}).get("seasons", [])
	if number < 1 or number > list.size():
		return {}
	var g: Dictionary = (list[number - 1] as Dictionary).duplicate()
	var prize := int(league()["prize_win"])
	g["done"] = false
	match str(g["kind"]):
		"promotion":
			if league_index() >= leagues().size() - 1:
				return {}
			g["reward"] = int(round(prize * float(g["reward_wins"])))
		"beat_team":
			var best := ""
			for id in opponents:
				if best == "" or float(team(str(id)).get("strength", 0.0)) > float(team(best).get("strength", 0.0)):
					best = str(id)
			if best == "":
				return {}
			g["team"] = best
			g["reward"] = int(round(prize * float(g["reward_wins"])))
	return g


static func season_goal() -> Dictionary:
	_ensure()
	return season().get("goal", {})


static func goal_text(g: Dictionary) -> String:
	match str(g.get("kind", "")):
		"promotion":
			return "Get promoted: finish in the top %d for a %s bonus" % [int(table()["promotion"]), _credits_text(int(g["reward"]))]
		"beat_team":
			return "%s's ace has called you out: beat them for a %s sponsor bonus" % [team(str(g["team"])).get("name", "?"), _credits_text(int(g["reward"]))]
		"offer":
			return "Word is a bigger team wants you: stay loyal, or move up?"
	return ""


static func _apply_goal(result: Dictionary, won: bool, forfeit: bool) -> void:
	var g := season_goal()
	if str(g.get("kind", "")) == "beat_team" and not bool(g.get("done", false)) and won and not forfeit and str(result["opponent"]) == str(g["team"]):
		g["done"] = true
		result["goal_bonus"] = int(g["reward"])
		result["paid"] = int(result["paid"]) + int(g["reward"])


## The long-term goals: [{"text", "done"}].
static func career_goals() -> Array:
	_ensure()
	var champion := false
	for done: Dictionary in _data.get("seasons_done", []):
		champion = champion or (str(done.get("league", "")) == str(leagues()[-1]["id"]) and str(done.get("playoffs", "")) == "champion")
	var maxed := true
	for info: Dictionary in upgrade_tracks():
		maxed = maxed and int(info["level"]) >= int(info["max"])
	return [
		{"text": "Win the Championship", "done": champion},
		{"text": "Max every part upgrade", "done": maxed},
		{"text": "Reach Legend pilot rank", "done": str(rank()["id"]) == str(Contracts.ranks()[-1]["id"])},
	]


## --- Team orders ---
## With any team, orders go out during the match. With the tactics coach service, you also give each teammate an order before a match: attack (bold,
## up close), defend (hold near the start), support (stay near you and take on what's near you) or
## follow (stay with you). In the match, the number keys give orders over the radio (AiPilot.COMMANDS):
## follow me, flank, attack my target and hold. Your pilot calls each one (`crew.radio.calls`) and
## each teammate answers in their own words (`radio` in their personality). A teammate can refuse
## an order their personality doesn't like (`refuse`: a chance per order), less often the better
## your chemistry: the chance shrinks to nothing at 100 chemistry. A tactics coach halves it.

const ORDERS: Array[String] = ["attack", "defend", "support", "follow"]


## How much of a teammate's chance to refuse is left with a tactics coach.
const COACHED := 0.5


## The chance a teammate with `kind` of personality refuses an in-match `command`.
static func refuse_chance(kind: String, command: String, chemistry: int) -> float:
	var chances: Dictionary = table()["crew"]["personalities"].get(kind, {}).get("refuse", {})
	return float(chances.get(command, 0.0)) * clampf(1.0 - float(chemistry) / 100.0, 0.0, 1.0) * (COACHED if has_tactics() else 1.0)


## What your pilot says over the radio for an in-match order ("free" for weapons free), and which
## of the lines it was (for a recorded voice clip): {"text", "index"}.
static func radio_call(command: String, rng: RandomNumberGenerator) -> Dictionary:
	return _pick_line(table()["crew"]["radio"]["calls"].get(command, []), rng)


## A teammate's answer to an order: `agreed` picks from `radio.<order>`, a refusal from
## `radio.refuse.<order>`. {"text", "index"}, or an empty text when there's no line.
static func radio_reply(kind: String, command: String, agreed: bool, rng: RandomNumberGenerator) -> Dictionary:
	var radio: Dictionary = table()["crew"]["personalities"].get(kind, {}).get("radio", {})
	var lines: Array = radio.get(command, []) if agreed else (radio.get("refuse", {}) as Dictionary).get(command, [])
	return _pick_line(lines, rng)


static func _pick_line(lines: Array, rng: RandomNumberGenerator) -> Dictionary:
	if lines.is_empty():
		return {"text": "", "index": -1}
	var index := rng.randi_range(0, lines.size() - 1)
	return {"text": str(lines[index]), "index": index}


static func has_tactics() -> bool:
	return bool(service("tactics", false))


static func order_for(mate_name: String) -> String:
	_ensure()
	if not has_tactics():
		return ""
	return str((_data.get("orders", {}) as Dictionary).get(mate_name, "support"))


static func set_order(mate_name: String, order: String) -> void:
	_ensure()
	if not ORDERS.has(order):
		return
	if not _data.has("orders"):
		_data["orders"] = {}
	_data["orders"][mate_name] = order
	save()


## --- Loyalty ---
## Re-signing with the same team counts up your loyalty to it; each step unlocks a perk for as long
## as you're with it (`contracts.loyalty`): a bigger repair share, a discount on part upgrades, and
## then naming your mech.

static func loyalty(team_id: String = "") -> int:
	_ensure()
	return int((_data.get("loyalty", {}) as Dictionary).get(team_id if team_id != "" else my_team_id(), 0))


## The loyalty perks you have with your team now.
static func loyalty_perks(team_id: String = "") -> Array:
	var count := loyalty(team_id)
	var list: Array = []
	for perk: Dictionary in table()["contracts"].get("loyalty", []):
		if count >= int(perk["after"]):
			list.append(perk)
	return list


## A loyalty perk in words.
static func loyalty_text(perk: Dictionary) -> String:
	if perk.has("repair_share"):
		return "+%d%% repair share" % roundi(float(perk["repair_share"]) * 100.0)
	if perk.has("parts_discount"):
		return "%d%% off part upgrades" % roundi(float(perk["parts_discount"]) * 100.0)
	if perk.get("named_mech", false):
		return "name your mech"
	return ""


## The perk the next re-signing with a team would unlock ({} if none).
static func next_loyalty_perk(team_id: String = "") -> Dictionary:
	var count := loyalty(team_id)
	for perk: Dictionary in table()["contracts"].get("loyalty", []):
		if int(perk["after"]) == count + 1:
			return perk
	return {}


static func can_name_mech() -> bool:
	_ensure()
	for perk: Dictionary in loyalty_perks():
		if perk.get("named_mech", false):
			return true
	return str(_data.get("mech_name", "")) != ""


static func mech_name() -> String:
	_ensure()
	return str(_data.get("mech_name", ""))


static func set_mech_name(text: String) -> String:
	_ensure()
	if not can_name_mech():
		return "Naming your mech is a loyalty perk."
	_data["mech_name"] = text.strip_edges().left(24)
	save()
	return ""


## --- Going independent ---
## Once you're a Veteran, your own outfit is among the offers when a contract runs out: no team
## cut and no services, a one-season deal, and two pilots hired for every match (their level and
## fee per match are yours to choose, `contracts.independent.hire`).

static func is_independent() -> bool:
	return my_team_id() == str(table().get("independent_team", {}).get("id", "independent"))


static func hire_options() -> Array:
	var list: Array = []
	for entry: Dictionary in table()["contracts"]["independent"]["hire"]:
		list.append({"level": str(entry["level"]), "fee": int(round(int(league()["prize_win"]) * float(entry["fee_wins"])))})
	return list


static func hire_level() -> String:
	_ensure()
	return str(_data.get("hire_level", "normal"))


static func set_hire_level(level: String) -> void:
	_ensure()
	for entry: Dictionary in hire_options():
		if entry["level"] == level:
			_data["hire_level"] = level
			save()


## What hiring two pilots for a match costs at the chosen level.
static func hire_fee() -> int:
	for entry: Dictionary in hire_options():
		if entry["level"] == hire_level():
			return int(entry["fee"]) * 2
	return 0


## The two hired pilots for the next match: different each match, from the data's pool.
static func _hired_pilots() -> Array:
	var c: Dictionary = table()["contracts"]["independent"]
	var names: Array = c["pilots"]
	var mechs: Array = c["mechs"]
	var index := int(season().get("number", 1)) * 7 + (season().get("played", []) as Array).size() * 3
	var list: Array = []
	for i in 2:
		list.append({"name": str(names[(index + i * 3) % names.size()]), "mech": str(mechs[(index + i) % mechs.size()]), "about": "Hired for this match"})
	return list


static func _independent_offer() -> Dictionary:
	var c: Dictionary = table()["contracts"]["independent"]
	return {
		"team": str(table()["independent_team"]["id"]), "league": str(_data["league"]), "seasons": int(c["seasons"]),
		"team_cut": 0.0, "signing_bonus": 0, "services": {}, "fit": "perfect", "loyal": is_independent(),
		"clause": {}, "extra": {}, "independent": true,
	}


## --- Clause surprises ---
## Some offers come with an extra clause (`contracts.extras`):
##   sponsor   a gun maker gives you a gun and pays a bonus each match you carry it; leaving it
##             at home upsets the team (trust)
##   image     never lose to a named team: a loss costs trust, a win earns some (for a lower cut)
##   no_trade  no poaching offers while it runs (for a lower cut)

static func extra_text(extra: Dictionary) -> String:
	match str(extra.get("kind", "")):
		"sponsor":
			return "Sponsor: %s pays %s a match you carry their %s" % [extra["sponsor"], _credits_text(int(extra["bonus"])), Guns.gun_name(extra["gun"])]
		"image":
			return "Image clause: never lose to %s" % team(str(extra["team"])).get("name", extra["team"])
		"no_trade":
			return "No-trade clause: no offers from other teams until it ends"
	return ""


static func _credits_text(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if amount < 0 else "") + digits + out + " CR"


static func _weapon_name(id: String) -> String:
	return str(GameData.get_entry("weapons", id).get("name", id))


static func _make_extra(team_id: String, league_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var x: Dictionary = table()["contracts"].get("extras", {})
	if x.is_empty() or rng.randf() >= float(x["chance"]):
		return {}
	var kinds := ["sponsor", "image", "no_trade"]
	var kind: String = kinds[rng.randi() % kinds.size()]
	if kind == "sponsor":
		# A gun maker and one of its better guns.
		var sponsored := Guns.roll(league_id, rng, "uncommon")
		return {"kind": "sponsor", "sponsor": str(Guns.maker(str(sponsored["maker"]))["name"]), "gun": sponsored,
			"bonus": int(round(int(leagues()[league_index(league_id)]["prize_win"]) * float(x["sponsor"]["bonus_wins"])))}
	if kind == "image":
		var others: Array = []
		for id in rosters().get(league_id, []):
			if str(id) != team_id and str(id) != my_team_id():
				others.append(str(id))
		if others.is_empty():
			return {}
		return {"kind": "image", "team": others[rng.randi() % others.size()]}
	return {"kind": "no_trade"}


## What the contract's extra clause made of a match: a sponsor's bonus (or its upset), the image
## clause's verdict. Changes `result` and trust.
static func _apply_extra(result: Dictionary, won: bool, forfeit: bool) -> void:
	var extra: Dictionary = _data["contract"].get("extra", {})
	var x: Dictionary = table()["contracts"].get("extras", {})
	match str(extra.get("kind", "")):
		"sponsor":
			if not forfeit and gun_equipped(sponsor_gun()):
				result["sponsor_bonus"] = int(extra["bonus"])
				result["paid"] = int(result["paid"]) + int(extra["bonus"])
			else:
				result["sponsor_missed"] = true
				_change_trust_by(int(x["sponsor"]["missed_trust"]))
		"image":
			if str(result["opponent"]) == str(extra["team"]):
				result["image"] = "kept" if won else "broken"
				_change_trust_by(int(x["image"]["won_trust"] if won else x["image"]["lost_trust"]))


static func _change_trust_by(amount: int) -> void:
	if not _data.has("trust"):
		_data["trust"] = {}
	_data["trust"][my_team_id()] = clampi(trust() + amount, 0, 100)


## Your pilot rank: Contracts.rank_for your points.
static func rank() -> Dictionary:
	_ensure()
	return Contracts.rank_for(int(_data.get("rank_points", 0)))


static func _add_rank_points(points: int) -> int:
	var gained := int(round(points * float(service("fame", 1.0))))
	_data["rank_points"] = int(_data.get("rank_points", 0)) + gained
	return gained


## The role your mech and loadout read as (Contracts.role_of).
static func role() -> String:
	_ensure()
	return Contracts.role_of(str(_data.get("mech", "")), _data.get("loadout", {}))


## How you fit a team (Contracts.fit), as you're built now.
static func fit_with(team_id: String) -> String:
	_ensure()
	return Contracts.fit(team(team_id), str(_data.get("mech", "")), _data.get("loadout", {}))


## A team's two pilots who'd fly with you: your starting team's teammates, or the first two of
## another team's pilots (you take the third seat). [{"name", "mech", "about"}, ...]
static func teammates_of(team_id: String) -> Array:
	var entry := team(team_id)
	var list: Array = []
	var pilots := CareerPilots.lineup(team_id) if _loaded and _data.has("lineups") else entry.get("pilots", []) as Array
	if entry.has("teammates") and pilots.slice(0, 2) == (entry.get("pilots", []) as Array).slice(0, 2):
		return entry["teammates"]
	var mechs: Array = entry.get("mechs", [])
	for i in mini(2, mechs.size()):
		list.append({"name": str(pilots[i]) if i < pilots.size() else "Pilot %d" % (i + 1), "mech": mechs[i], "about": ""})
	return list


static func teammates() -> Array:
	_ensure()
	if is_independent():
		return _hired_pilots()
	var list: Array = []
	for mate: Dictionary in _data.get("crew", []):
		if int(mate.get("injured", 0)) > 0:
			list.append({"name": str(mate.get("stand_in", "Stand-in")), "mech": mate["mech"], "personality": "steady", "skill": -1,
				"chemistry": 0, "seasons": 0, "about": "Standing in for %s (injured, %d more %s)" % [mate["name"], int(mate["injured"]), "match" if int(mate["injured"]) == 1 else "matches"], "stand_in": true})
		else:
			list.append(mate)
	return list


## Your teammates' AI level: the league's, your team's own if higher, or better with the service.
static func teammate_level() -> String:
	_ensure()
	var order: Array = (GameData.ai_table()["levels"] as Dictionary).keys()
	if is_independent():
		return hire_level()
	var best := str(league().get("teammates", {}).get("level", "normal"))
	for level in [str(my_team().get("level", "")), str(service("teammates", ""))]:
		if order.find(level) > order.find(best):
			best = level
	return best


## Your teammates' loadout: your starting team's kit from the league, or your team's own.
static func teammate_loadout() -> Dictionary:
	_ensure()
	if my_team().has("teammates") or is_independent():
		return league().get("teammates", {}).get("loadout", my_team().get("loadout", {}))
	return my_team().get("loadout", {})


## Your mech's upgrade levels for a match: the part upgrades, plus the team's mechanic tuning.
static func mech_upgrades() -> Dictionary:
	var levels := upgrade_levels().duplicate()
	if not (service("tuning", {}) as Dictionary).is_empty():
		levels["tuning"] = (service("tuning", {}) as Dictionary).duplicate()
	if not gun_choice().is_empty():
		levels["guns"] = gun_choice()
	return levels


## The league a team is in this season.
static func league_of(team_id: String) -> String:
	for league_id: String in rosters():
		if (rosters()[league_id] as Array).has(team_id):
			return league_id
	return ""


## The offers on the table: [{"team", "league", "seasons", "team_cut", "signing_bonus",
## "services", "fit", "loyal" (your own team re-signing you)}, ...], yours first. Empty unless
## your contract has run out.
static func offers() -> Array:
	_ensure()
	return _data.get("offers", [])


static func awaiting_offers() -> bool:
	return contract_expired() and not offers().is_empty()


static func _make_offers(include_own: bool = true) -> Array:
	var c: Dictionary = table()["contracts"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 4021 + (_data.get("seasons_done", []) as Array).size() * 17
	var here := league_index()
	var reach: Array = c.get("reach", [0])
	var top := mini(here + int(reach[mini(int(rank()["index"]), reach.size() - 1)]), leagues().size() - 1)
	var scored: Array = []
	for index in range(here, top + 1):
		for id in rosters().get(leagues()[index]["id"], []):
			if str(id) == my_team_id():
				continue
			var score: float = {"perfect": 1.5, "partial": 0.75}.get(fit_with(str(id)), 0.0) + (index - here) * 0.5 + rng.randf() * 2.0
			scored.append([score, str(id)])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var list: Array = [_offer(my_team_id(), true, rng)] if include_own and not is_independent() else []
	for i in mini(int(c["offers"]), scored.size()):
		list.append(_offer(scored[i][1], false, rng))
	if is_independent() or int(rank()["index"]) >= int(c.get("independent", {}).get("min_rank", 99)):
		list.append(_independent_offer())
	return list


static func _offer(team_id: String, loyal: bool, rng: RandomNumberGenerator) -> Dictionary:
	var c: Dictionary = table()["contracts"]
	var entry := team(team_id)
	var prof := Contracts.profile(entry)
	var fit := fit_with(team_id)
	var level := int(rank()["index"])
	var cut := float(prof.get("base_cut", 0.4)) + float(c["fit_cut"].get(fit, 0.0)) + float(c.get("rank_cut", 0.0)) * level
	if loyal:
		cut += float(c.get("loyalty_cut", 0.0))
	# Some teams add a performance clause, and take a little less for it.
	var clause := {}
	var clauses: Dictionary = c.get("clauses", {})
	if not clauses.is_empty() and rng.randf() < float(clauses["chance"]):
		var kinds: Array = clauses["kinds"]
		clause = (kinds[rng.randi() % kinds.size()] as Dictionary).duplicate()
		cut -= float(clauses["cut_off"])
	var league_id := league_of(team_id)
	# And some an extra clause, a few points off the cut.
	var extra := {} if loyal else _make_extra(team_id, league_id, rng)
	cut -= float(c.get("extras", {}).get(str(extra.get("kind", "")), {}).get("cut_off", 0.0))
	cut = snappedf(clampf(cut, float(c["min_cut"]), float(c["max_cut"])), 0.01)
	var prize := int(leagues()[league_index(league_id)]["prize_win"])
	var bonus := prize * (float(c.get("bonus_wins", 0.5)) + float(c.get("bonus_wins_per_rank", 0.0)) * level) * rng.randf_range(0.6, 1.4)
	if loyal:
		bonus *= 0.5
	var lengths: Array = c["seasons"]
	return {
		"team": team_id, "league": league_id, "seasons": rng.randi_range(int(lengths[0]), int(lengths[1])),
		"team_cut": cut, "signing_bonus": int(round(bonus / 100.0)) * 100,
		"services": (prof.get("services", {}) as Dictionary).duplicate(true), "fit": fit, "loyal": loyal,
		"clause": clause, "extra": extra,
	}


## Signs one of the offers. Moving to another team puts you in its league with its pilots, and the
## season starts again there. Returns why not ("" when signed).
static func sign(index: int) -> String:
	_ensure()
	if not awaiting_offers():
		return "There are no offers to sign."
	if index < 0 or index >= offers().size():
		return "There's no such offer."
	if not (season().get("played", []) as Array).is_empty():
		return "Offers are signed between seasons."
	var offer: Dictionary = offers()[index]
	if bool(offer.get("loyal", false)):
		_change_trust("resign")
		if not _data.has("loyalty"):
			_data["loyalty"] = {}
		_data["loyalty"][my_team_id()] = loyalty() + 1
	_take(offer)
	_data["offers"] = []
	_data["released"] = false
	_data["asked"] = true
	save()
	return ""


## Puts an offer's contract in place: its terms, its bonus, and a move if it's another team's.
static func _take(offer: Dictionary) -> void:
	var before := my_team_id()
	_data["contract"] = {
		"team": str(offer["team"]), "seasons": int(offer["seasons"]), "seasons_left": int(offer["seasons"]),
		"team_cut": float(offer["team_cut"]), "signing_bonus": int(offer["signing_bonus"]),
		"services": (offer["services"] as Dictionary).duplicate(true),
		"clause": (offer.get("clause", {}) as Dictionary).duplicate(),
		"extra": (offer.get("extra", {}) as Dictionary).duplicate(),
	}
	# A sponsor hands over its gun.
	var extra: Dictionary = offer.get("extra", {})
	if str(extra.get("kind", "")) == "sponsor" and gun(str(extra["gun"]["uid"])).is_empty():
		if not _data.has("guns"):
			_data["guns"] = []
		(_data["guns"] as Array).append((extra["gun"] as Dictionary).duplicate(true))
	# Your own outfit joins the league you're in; leaving it, it's gone.
	var own_id := str(table().get("independent_team", {}).get("id", "independent"))
	if bool(offer.get("independent", false)) and league_of(own_id) == "":
		(rosters()[str(_data["league"])] as Array).append(own_id)
	elif not bool(offer.get("independent", false)) and before == own_id:
		for league_id: String in rosters():
			(rosters()[league_id] as Array).erase(own_id)
	_data["credits"] = int(_data["credits"]) + int(offer["signing_bonus"])
	_data["bonuses"] = int(_data.get("bonuses", 0)) + int(offer["signing_bonus"])
	_data["poach"] = {}
	if str(offer["team"]) != before:
		_data["moved"] = {"from": before, "league": str(_data["league"])}
		_data["league"] = league_of(str(offer["team"]))
		_data["joined"] = []
		CareerPilots.changed_team(before, _data.get("crew", []))
		_data["crew"] = []
		if not bool(offer.get("independent", false)):
			_data["crew"] = _crew_for(str(offer["team"]))
		CareerPilots.ensure()
		_data["season"] = _new_season(int(season().get("number", 1)))


## --- Trust, renegotiating, poaching, rivals and clauses ---
## Each team you play for has a trust in you (0 to 100, from `contracts.trust.start`): good
## seasons, promotion, titles, re-signing, turning down other teams and meeting your clause raise
## it; bad seasons, missing your clause and pushy asks lower it. A performance clause (a top-N
## finish or a win rate) is checked every season: missing it costs trust and raises the team's
## cut, or, with trust too low, the team releases you and you're back to offers (without its own).
## Between seasons you can ask for a lower cut once: the team agrees after a winning season if its
## trust is high. Teams from higher leagues sometimes try to poach a ranked pilot at a season's
## start: taking the offer means paying your team a buyout, and your old team becomes a rival
## (beating it pays a bonus).

static func trust(team_id: String = "") -> int:
	_ensure()
	if team_id == "":
		team_id = my_team_id()
	return int((_data.get("trust", {}) as Dictionary).get(team_id, int(table()["contracts"]["trust"]["start"])))


static func _change_trust(event: String) -> void:
	var now := clampi(trust() + int(table()["contracts"]["trust"].get(event, 0)), 0, 100)
	if not _data.has("trust"):
		_data["trust"] = {}
	_data["trust"][my_team_id()] = now


static func trust_name(value: int) -> String:
	if value >= 75:
		return "High"
	if value >= 50:
		return "Steady"
	if value >= 30:
		return "Shaky"
	return "Low"


## Whether a clause was met by a place in the table and a win rate.
static func clause_met(clause: Dictionary, place: int, rate: float) -> bool:
	if str(clause.get("kind", "")) == "top":
		return place <= int(clause["value"])
	if str(clause.get("kind", "")) == "win_rate":
		return rate >= float(clause["value"]) - 0.0001
	return true


## A clause in words, e.g. "Finish in the top 4" or "Win 60% of league matches".
static func clause_text(clause: Dictionary) -> String:
	match str(clause.get("kind", "")):
		"top":
			return "Finish in the top %d" % int(clause["value"])
		"win_rate":
			return "Win %d%% of league matches" % roundi(float(clause["value"]) * 100.0)
	return ""


static func rivals() -> Array:
	_ensure()
	return _data.get("rivals", [])


static func is_rival(team_id: String) -> bool:
	return rivals().has(team_id)


## Whether you can ask for a lower cut now: between seasons (none played yet), not in your first
## season with the team, and not asked already.
static func can_ask() -> bool:
	_ensure()
	return (season().get("played", []) as Array).is_empty() and not bool(_data.get("asked", false)) and moved().is_empty() and not (_data.get("seasons_done", []) as Array).is_empty() and not awaiting_offers()


## Asks your team for a lower cut. It agrees if its trust is high enough and you won enough of
## last season's league matches. Returns what it said.
static func ask_for_lower_cut() -> String:
	if not can_ask():
		return "You can only ask between seasons, once."
	var r: Dictionary = table()["contracts"]["renegotiate"]
	var last: Dictionary = (_data["seasons_done"] as Array)[-1]
	var games := int(last["w"]) + int(last["l"])
	var rate := float(last["w"]) / games if games > 0 else 0.0
	_data["asked"] = true
	var contract: Dictionary = _data["contract"]
	if trust() >= int(r["min_trust"]) and rate >= float(r["min_win_rate"]) and float(contract["team_cut"]) > float(table()["contracts"]["min_cut"]):
		contract["team_cut"] = snappedf(maxf(float(contract["team_cut"]) - float(r["cut_drop"]), float(table()["contracts"]["min_cut"])), 0.01)
		_change_trust("ask_granted")
		save()
		return "%s agreed: your cut is now %d%%." % [my_team()["name"], roundi(float(contract["team_cut"]) * 100.0)]
	_change_trust("ask_refused")
	save()
	return "%s said no, and trusts you a little less." % my_team()["name"]


## A poaching offer on the table this season ({} if none): an offer as `offers` has, plus
## "buyout", what you'd pay your team to leave.
static func poach() -> Dictionary:
	_ensure()
	return _data.get("poach", {})


## At a season's start: a team from a higher league (or a stronger one in yours) may try to buy
## out a ranked pilot's contract. Likelier the higher your rank, and certain when you've just
## gone up a rank.
static func _roll_poach(ranked_up: bool) -> void:
	if str(_data["contract"].get("extra", {}).get("kind", "")) == "no_trade":
		return
	var c: Dictionary = table()["contracts"]
	var chances: Array = c["poaching"]["chance"]
	var level := int(rank()["index"])
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 6151 + (_data.get("seasons_done", []) as Array).size() * 29
	var chance := float(chances[mini(level, chances.size() - 1)])
	if (level == 0 and not ranked_up) or (not ranked_up and rng.randf() >= chance):
		return
	var here := league_index()
	var mine := float(my_team().get("strength", 0.5))
	var picks: Array = []
	for index in range(here, mini(here + 1, leagues().size() - 1) + 1):
		for id in rosters().get(leagues()[index]["id"], []):
			if str(id) != my_team_id() and not is_rival(str(id)) and (index > here or float(team(str(id)).get("strength", 0.5)) > mine):
				picks.append(str(id))
	if picks.is_empty():
		return
	var offer := _offer(picks[rng.randi() % picks.size()], false, rng)
	var p: Dictionary = c["poaching"]
	var base := maxi(int(_data["contract"].get("signing_bonus", 0)) * int(p["buyout_bonus_mult"]), int(league()["prize_win"]) * int(p["buyout_wins"]))
	offer["buyout"] = base * maxi(1, int(_data["contract"]["seasons_left"]))
	_data["poach"] = offer


## Takes the poaching offer: pays the buyout (the new team's signing bonus comes first), moves you,
## and makes your old team a rival. Returns why not ("" when done).
static func accept_poach() -> String:
	_ensure()
	var offer := poach()
	if offer.is_empty():
		return "There's no offer to take."
	if not (season().get("played", []) as Array).is_empty():
		return "The offer has lapsed."
	var cost := int(offer["buyout"]) - int(offer["signing_bonus"])
	if int(_data["credits"]) < cost:
		return "You need %d more CR for the buyout." % (cost - int(_data["credits"]))
	var old := my_team_id()
	_data["credits"] = int(_data["credits"]) - int(offer["buyout"])
	_data["buyouts"] = int(_data.get("buyouts", 0)) + int(offer["buyout"])
	_take(offer)
	if not (_data.get("rivals", []) as Array).has(old):
		if not _data.has("rivals"):
			_data["rivals"] = []
		(_data["rivals"] as Array).append(old)
	save()
	return ""


## Turns the poaching offer down: your team notices.
static func decline_poach() -> void:
	_ensure()
	if poach().is_empty():
		return
	_data["poach"] = {}
	_change_trust("turn_down")
	save()


## Where you moved from at the start of this season ({"from" (team), "league"}), or {}.
static func moved() -> Dictionary:
	_ensure()
	return _data.get("moved", {})


## --- The shop ---

const KINDS: Array[String] = ["weapon", "equipment", "perk"]


## The gear in a loadout, as owned items: {"weapon": [...], "equipment": [...], "perk": [...]}.
static func _gear_of(loadout: Dictionary) -> Dictionary:
	var gear := {"weapon": [], "equipment": [], "perk": []}
	for slot in ["primary", "secondary"]:
		var id := str(loadout.get(slot, ""))
		if id != "" and not Guns.is_factory(id) and not (gear["weapon"] as Array).has(id):
			gear["weapon"].append(id)
	for kind in ["equipment", "perk"]:
		var id := str(loadout.get(kind, "none"))
		if id != "none" and id != "":
			gear[kind].append(id)
	return gear


static func owns(kind: String, id: String) -> bool:
	_ensure()
	if id == "none" and kind != "weapon":
		return true
	return (_data.get("owned", {}).get(kind, []) as Array).has(id)


## The shop's entry for an item: {"kind", "id", "price", "league"}, or empty if it isn't sold.
static func shop_entry(kind: String, id: String) -> Dictionary:
	for entry: Dictionary in table()["shop"]["items"]:
		if entry["kind"] == kind and entry["id"] == id:
			return entry
	return {}


## Where a league comes in the shop's order (Scrap League first).
static func league_rank(league_id: String) -> int:
	return (table()["shop"]["leagues"] as Dictionary).keys().find(league_id)


static func league_name(league_id: String) -> String:
	return str(table()["shop"]["leagues"].get(league_id, league_id))


static func _data_entry(kind: String, id: String) -> Dictionary:
	match kind:
		"weapon":
			return GameData.get_entry("weapons", id)
		"equipment":
			return GameData.get_entry("equipment", id)
		"perk":
			return GameData.get_entry("perks", id)
	return {}


## Whether your mech can carry an item at all (some are for one mech only).
static func usable(kind: String, id: String) -> bool:
	_ensure()
	var mech_id := str(_data.get("mech", ""))
	match kind:
		"weapon":
			return Loadout.options("primary", mech_id).has(id)
		"equipment":
			return Loadout.options("equipment", mech_id).has(id)
	return true


static func equipped(kind: String, id: String) -> bool:
	_ensure()
	var loadout: Dictionary = _data.get("loadout", {})
	if kind == "weapon":
		return loadout.get("primary") == id or loadout.get("secondary") == id
	return loadout.get(kind) == id


static func sell_price(kind: String, id: String) -> int:
	return int(floor(int(shop_entry(kind, id).get("price", 0)) * float(table()["shop"]["sell_back"])))


## Every item in the shop with where it stands for you, in the shop's order:
## [{"kind", "id", "name", "description", "weight", "price", "league", "league_name", "unlocked",
##   "owned", "usable", "equipped", "sell_price"}, ...]
static func shop_items() -> Array:
	_ensure()
	var here := league_rank(str(_data.get("league", "")))
	var items: Array = []
	for entry: Dictionary in table()["shop"]["items"]:
		var info := _data_entry(entry["kind"], entry["id"])
		items.append({
			"kind": entry["kind"], "id": entry["id"],
			"name": str(info.get("name", entry["id"])), "description": str(info.get("description", "")),
			"weight": float(info.get("weight", 0.0)), "price": int(entry["price"]),
			"league": entry["league"], "league_name": league_name(entry["league"]),
			"unlocked": league_rank(entry["league"]) <= here,
			"owned": owns(entry["kind"], entry["id"]), "usable": usable(entry["kind"], entry["id"]),
			"equipped": equipped(entry["kind"], entry["id"]), "sell_price": sell_price(entry["kind"], entry["id"]),
		})
	return items


## Buys an item. Returns why not ("" when bought): not sold, already owned, not unlocked in your
## league yet, or not enough credits.
static func buy(kind: String, id: String) -> String:
	_ensure()
	var entry := shop_entry(kind, id)
	if entry.is_empty():
		return "That isn't sold here."
	if owns(kind, id):
		return "You already own it."
	if league_rank(entry["league"]) > league_rank(str(_data.get("league", ""))):
		return "Unlocks in the %s." % league_name(entry["league"])
	var price := int(entry["price"])
	if int(_data["credits"]) < price:
		return "You need %d more CR." % (price - int(_data["credits"]))
	_data["credits"] = int(_data["credits"]) - price
	_data["spent"] = int(_data.get("spent", 0)) + price
	(_data["owned"][kind] as Array).append(id)
	save()
	return ""


## Sells an item back for part of its price. Returns why not ("" when sold): not yours, not a shop
## item, or still on your mech.
static func sell(kind: String, id: String) -> String:
	_ensure()
	if not owns(kind, id) or id == "none":
		return "You don't own it."
	if shop_entry(kind, id).is_empty() or (_data.get("hot", []) as Array).has(id):
		return "That can't be sold."
	if equipped(kind, id):
		return "Take it off your mech first."
	_data["credits"] = int(_data["credits"]) + sell_price(kind, id)
	(_data["owned"][kind] as Array).erase(id)
	save()
	return ""


## Changes your mech's loadout. Returns why not ("" when changed): something you don't own or
## your mech can't use, or too heavy to carry. A slot keeps its gun unless something else goes
## in it (blades or a shield). `fitting` is a gun going in: {slot: uid}.
static func set_loadout(choice: Dictionary, fitting: Dictionary = {}) -> String:
	_ensure()
	var mech_id := str(_data["mech"])
	var made := Loadout.complete(choice, mech_id)
	var slots := {}
	for slot in Loadout.SLOTS:
		var uid := str(fitting.get(slot, gun_in(slot).get("uid", "")))
		if uid != "" and not gun(uid).is_empty() and Guns.fits_slot(gun(uid), slot, made):
			slots[slot] = uid
	for slot in Loadout.SLOTS:
		if slots.has(slot):
			continue
		var kind := "weapon" if slot == "primary" or slot == "secondary" else ("perk" if slot == "perk" else "equipment")
		if made[slot] != choice.get(slot, made[slot]) or not owns(kind, str(made[slot])):
			return "You don't own %s." % str(_data_entry(kind, str(choice.get(slot, ""))).get("name", choice.get(slot, "that")))
	var mech := GameData.get_entry("mechs", mech_id)
	if not Loadout.fits(mech, made):
		return "Too heavy: %d of %d carried." % [roundi(Loadout.weight(mech, made)), roundi(Points.carry_capacity(mech))]
	_data["loadout"] = made
	_data["gun_slots"] = slots
	save()
	return ""


## --- Generated guns ---
## Guns found after matches or bought from the gun market (Guns), and the two you start with. They
## fit either gun slot: the loadout then names the factory gun of its type (Guns.carrier_of), and
## `gun_slots` the gun itself.

## Every generated gun you own.
static func guns() -> Array:
	_ensure()
	return (_data.get("guns", []) as Array).filter(func(g: Variant) -> bool: return Guns.valid(g))


static func gun(uid: String) -> Dictionary:
	for g: Dictionary in guns():
		if g["uid"] == uid:
			return g
	return {}


## The found gun, equipment or perk in a slot, or empty for a standard one (or blades or a shield).
static func gun_in(slot: String) -> Dictionary:
	_ensure()
	var g := gun(str((_data.get("gun_slots", {}) as Dictionary).get(slot, "")))
	return g if not g.is_empty() and Guns.fits_slot(g, slot, _data.get("loadout", {})) else {}


## The uid of the gun your sponsor gave you ("" without one).
static func sponsor_gun() -> String:
	var extra: Dictionary = _data.get("contract", {}).get("extra", {})
	return str(extra["gun"]["uid"]) if extra.has("gun") else ""


static func gun_choice() -> Dictionary:
	var choice := {}
	for slot in Loadout.SLOTS:
		if not gun_in(slot).is_empty():
			choice[slot] = gun_in(slot)
	return choice


static func gun_equipped(uid: String) -> bool:
	for slot in Loadout.SLOTS:
		if gun_in(slot).get("uid", "") == uid:
			return true
	return false


## Puts a generated gun in a slot. Returns why not ("" when fitted).
static func fit_gun(uid: String, slot: String) -> String:
	var g := gun(uid)
	if Gear.is_gear(g):
		slot = str(g["type"])
		if not usable(slot, str(g["base"])):
			return "Your mech can't use that."
		var gear_choice: Dictionary = (_data["loadout"] as Dictionary).duplicate()
		gear_choice[slot] = str(g["base"])
		return set_loadout(gear_choice, {slot: uid})
	if g.is_empty() or not ["primary", "secondary"].has(slot):
		return "You don't own it."
	var other := "secondary" if slot == "primary" else "primary"
	if gun_in(other).get("uid", "") == uid:
		return "It's already in your other gun slot."
	var choice: Dictionary = (_data["loadout"] as Dictionary).duplicate()
	choice[slot] = Guns.carrier_of(g)
	return set_loadout(choice, {slot: uid})


## Swaps the guns in your two gun slots. Returns why not ("" when swapped).
static func swap_guns() -> String:
	_ensure()
	var choice: Dictionary = (_data["loadout"] as Dictionary).duplicate()
	var uids := {"primary": str(gun_in("secondary").get("uid", "")), "secondary": str(gun_in("primary").get("uid", ""))}
	var first: String = choice["primary"]
	choice["primary"] = choice["secondary"]
	choice["secondary"] = first
	return set_loadout(choice, uids)


static func _gun_rng(what: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s %s" % [int(_data.get("seed", 0)), what])
	return rng


## Changes with every match played, so the market restocks after each one.
static func _match_key() -> String:
	return "%d-%d" % [int(season().get("number", 0)), (season().get("played", []) as Array).size()]


## What you find after a match: more for a win, and something special for the title. Guns that
## don't fit in the locker are sold. Adds "loot" and "loot_sold" (credits) to the result.
static func _drop_loot(result: Dictionary, won: bool, forfeit: bool, stage: String) -> void:
	result["loot"] = []
	result["loot_sold"] = 0
	if forfeit:
		return
	var drops: Dictionary = Guns.table()["drops"]
	var title := stage == "final" and won
	var rng := _gun_rng("loot " + _match_key())
	if not _data.has("guns"):
		_data["guns"] = []
	for i in int(drops["title" if title else ("win" if won else "loss")]):
		# The title's first find is always a gun.
		var g := Guns.roll(str(_data["league"]), rng, str(drops["title_floor"])) if title and i == 0 else Gear.roll_find(str(_data["league"]), rng)
		(result["loot"] as Array).append(g)
		if guns().size() < int(Guns.table()["locker"]):
			(_data["guns"] as Array).append(g)
		else:
			result["loot_sold"] = int(result["loot_sold"]) + Guns.sell_price(g)
	_data["credits"] = int(_data["credits"]) + int(result["loot_sold"])


## The gun market's guns, each shown exactly as it is sold. New ones come in after every match.
static func gun_stock() -> Array:
	_ensure()
	var key := "%s %s" % [_data.get("league", ""), _match_key()]
	var stock: Dictionary = _data.get("gun_stock", {})
	if str(stock.get("key", "")) != key:
		var rng := _gun_rng("market " + key)
		var list: Array = []
		for i in int(Guns.table()["stock"]):
			var g := Gear.roll_find(str(_data["league"]), rng)
			# No more than two from one maker or of one type, so there's a choice.
			for attempt in 20:
				if list.filter(func(e: Dictionary) -> bool: return e["maker"] == g["maker"]).size() < 2 and list.filter(func(e: Dictionary) -> bool: return e["type"] == g["type"]).size() < 2:
					break
				g = Gear.roll_find(str(_data["league"]), rng)
			list.append(g)
		stock = {"key": key, "guns": list}
		_data["gun_stock"] = stock
	return (stock["guns"] as Array).filter(func(g: Variant) -> bool: return Guns.valid(g))


## Buys a gun from the market. Returns why not ("" when bought).
static func buy_gun(uid: String) -> String:
	for g: Dictionary in gun_stock():
		if g["uid"] != uid:
			continue
		var cost := Guns.price(g)
		if int(_data["credits"]) < cost:
			return "You need %d more CR." % (cost - int(_data["credits"]))
		if guns().size() >= int(Guns.table()["locker"]):
			return "Your inventory is full: sell something first."
		_data["credits"] = int(_data["credits"]) - cost
		_data["spent"] = int(_data.get("spent", 0)) + cost
		if not _data.has("guns"):
			_data["guns"] = []
		(_data["guns"] as Array).append(g)
		(_data["gun_stock"]["guns"] as Array).erase(g)
		save()
		return ""
	return "That gun has gone."


static func sell_gun(uid: String) -> String:
	var g := gun(uid)
	if g.is_empty():
		return "You don't own it."
	if gun_equipped(uid):
		return "Take it off your mech first."
	if (_data.get("hot", []) as Array).has(uid):
		return "Nobody will buy a black-market gun."
	if sponsor_gun() == uid:
		return "That's your sponsor's gun: it stays while the contract runs."
	_data["credits"] = int(_data["credits"]) + Guns.sell_price(g)
	(_data["guns"] as Array).erase(g)
	save()
	return ""


## Gives a computer pilot its generated guns for a match (the same ones each time it is asked).
static func _bring_guns(levels: Dictionary, loadout: Dictionary, fixture: Dictionary, who: String) -> void:
	var choice := Guns.for_bot(loadout, str(_data.get("league", "")), _gun_rng("%s %s %s" % [who, fixture.get("opponent", ""), _match_key()]))
	if not choice.is_empty():
		levels["guns"] = choice


## --- Damage and repairs ---

## Your mech's parts that take damage: [{"id", "name", "fatal", "health"}, ...], in its data's order.
static func parts() -> Array:
	_ensure()
	var list: Array = []
	for part: Dictionary in GameData.get_entry("mechs", str(_data.get("mech", ""))).get("parts", []):
		if part.has("health") and not part.has("damage_to"):
			list.append({"id": part["id"], "name": str(part.get("name", part["id"])), "fatal": bool(part.get("fatal", false)), "health": float(part["health"])})
	return list


## A part's health now, as a share of full (1 = like new, 0 = destroyed).
static func condition_of(part_id: String) -> float:
	_ensure()
	return float(_data.get("condition", {}).get(part_id, 1.0))


## Your whole mech's health now, weighted by each part's size, as a share of full.
static func overall_condition() -> float:
	var now := 0.0
	var full := 0.0
	for part: Dictionary in parts():
		now += condition_of(part["id"]) * float(part["health"])
		full += float(part["health"])
	return now / full if full > 0.0 else 1.0


## The parts that were destroyed: they must be rebuilt or replaced before your next match.
static func destroyed_parts() -> Array:
	var list: Array = []
	for part: Dictionary in parts():
		if condition_of(part["id"]) <= 0.0:
			list.append(part["id"])
	return list


static func can_play() -> bool:
	return destroyed_parts().is_empty()


## Damage from a match: each part keeps the lowest it got to.
static func _add_wear(wear: Dictionary) -> void:
	var condition: Dictionary = _data["condition"]
	for part_id: String in wear:
		var ratio := clampf(snappedf(float(wear[part_id]), 0.01), 0.0, 1.0)
		if ratio < condition_of(part_id):
			condition[part_id] = ratio


## What fixing a part costs: {"full" (the whole bill), "team" (your team's share), "you" (your
## share), "replace" (a new part instead, all yours; destroyed parts only, else 0)}. The bill
## climbs with the damage: cost_per_health x the part's health x (damage ^ curve), times the
## league's price level.
static func repair_cost(part_id: String) -> Dictionary:
	_ensure()
	var r: Dictionary = table()["repairs"]
	var size := 0.0
	for part: Dictionary in parts():
		if part["id"] == part_id:
			size = float(part["health"])
	var prices := float(r["league_mult"].get(str(_data.get("league", "")), 1.0))
	var wrecked := float(r["cost_per_health"]) * size * prices
	var damage := 1.0 - condition_of(part_id)
	var full := int(round(wrecked * pow(damage, float(r["curve"]))))
	var team := int(round(full * float(service("repair_share", 0.0))))
	var replace := int(round(wrecked * float(r["replace_mult"]))) if damage >= 1.0 else 0
	# Insurance pays part of your bill for a destroyed part.
	var insured := 0
	if damage >= 1.0:
		var cover := clampf(float(service("insurance", 0.0)), 0.0, 1.0)
		insured = int(round((full - team) * cover))
		team += insured
		replace = int(round(replace * (1.0 - cover)))
	return {"full": full, "team": team, "you": full - team, "replace": replace, "insured": insured}


## Repairs a part to 100%. Returns why not ("" when done): nothing to fix, or not enough credits.
## A destroyed part is fixed even on credit (the team lends it; you pay it back from prizes).
static func repair(part_id: String) -> String:
	_ensure()
	if condition_of(part_id) >= 1.0:
		return "It doesn't need repairing."
	var cost := repair_cost(part_id)
	if int(_data["credits"]) < int(cost["you"]) and condition_of(part_id) > 0.0:
		return "You need %d more CR." % (int(cost["you"]) - int(_data["credits"]))
	_pay_repair(part_id, int(cost["you"]))
	return ""


## Replaces a destroyed part with a new one, all at your cost (on credit if you're short).
static func replace(part_id: String) -> String:
	_ensure()
	if condition_of(part_id) > 0.0:
		return "Only destroyed parts are replaced."
	_pay_repair(part_id, int(repair_cost(part_id)["replace"]))
	return ""


static func _pay_repair(part_id: String, amount: int) -> void:
	_data["credits"] = int(_data["credits"]) - amount
	_data["repairs_paid"] = int(_data.get("repairs_paid", 0)) + amount
	(_data["condition"] as Dictionary).erase(part_id)
	save()


## Your share of repairing everything (destroyed parts rebuilt).
static func repair_all_cost() -> int:
	var total := 0
	for part: Dictionary in parts():
		if condition_of(part["id"]) < 1.0:
			total += int(repair_cost(part["id"])["you"])
	return total


## Repairs every damaged part you can: destroyed parts first (on credit if need be), then the rest
## while your credits last, worst first. Returns how many parts were repaired.
static func repair_all() -> int:
	var count := 0
	for part_id in destroyed_parts():
		if repair(part_id) == "":
			count += 1
	var damaged: Array = []
	for part: Dictionary in parts():
		if condition_of(part["id"]) < 1.0:
			damaged.append(part["id"])
	damaged.sort_custom(func(a: String, b: String) -> bool: return condition_of(a) < condition_of(b))
	for part_id: String in damaged:
		if repair(part_id) == "":
			count += 1
	return count


## --- Part upgrades ---

## Your mech's part upgrade levels: {"armour": 2, ...} (a track not listed is at 0).
static func upgrade_levels() -> Dictionary:
	_ensure()
	return _data.get("upgrades", {})


static func upgrade_level(track_id: String) -> int:
	return int(upgrade_levels().get(track_id, 0))


## Each upgrade track with where it stands for you: [{"id", "name", "description", "level", "max",
## "now" (what your level does), "next" (what the next does), "price" (the next level's, 0 at the
## top), "league" and "league_name" (where it's sold), "unlocked"}, ...]
static func upgrade_tracks() -> Array:
	_ensure()
	var here := league_rank(str(_data.get("league", "")))
	var list: Array = []
	for entry: Dictionary in PartUpgrades.tracks():
		var id := str(entry["id"])
		var level := upgrade_level(id)
		var top := PartUpgrades.max_level(id)
		var next: Dictionary = entry["levels"][level] if level < top else {}
		var discount := Contracts.parts_discount(services(), id)
		list.append({
			"id": id, "name": str(entry.get("name", id)), "description": str(entry.get("description", "")),
			"level": level, "max": top,
			"now": PartUpgrades.describe(id, level), "next": PartUpgrades.describe(id, level + 1) if level < top else "",
			"price": int(round(int(next.get("price", 0)) * (1.0 - discount))), "full_price": int(next.get("price", 0)), "discount": discount,
			"league": str(next.get("league", "")),
			"league_name": league_name(str(next.get("league", ""))) if not next.is_empty() else "",
			"unlocked": not next.is_empty() and league_rank(str(next["league"])) <= here,
		})
	return list


## Buys a track's next level. Returns why not ("" when bought): unknown, already at the top, not
## unlocked in your league yet, or not enough credits.
static func buy_upgrade(track_id: String) -> String:
	_ensure()
	for info: Dictionary in upgrade_tracks():
		if info["id"] != track_id:
			continue
		if int(info["level"]) >= int(info["max"]):
			return "%s is fully upgraded." % info["name"]
		if not info["unlocked"]:
			return "The next level unlocks in the %s." % info["league_name"]
		var price := int(info["price"])
		if int(_data["credits"]) < price:
			return "You need %d more CR." % (price - int(_data["credits"]))
		_data["credits"] = int(_data["credits"]) - price
		_data["spent"] = int(_data.get("spent", 0)) + price
		if not _data.has("upgrades"):
			_data["upgrades"] = {}
		_data["upgrades"][track_id] = int(info["level"]) + 1
		save()
		return ""
	return "There's no such upgrade."


## Checks data/career.json. Returns a list of problems, empty if it's fine.
static func validate() -> Array[String]:
	var p: Array[String] = []
	var t := table()
	if t.is_empty():
		return ["career.json: missing or not a JSON object"]
	if int(t.get("season_matches", 0)) < 1:
		p.append("career.json: season_matches must be at least 1")
	for map_id in t.get("maps", []):
		if GameData.get_entry("maps", str(map_id)).is_empty():
			p.append("career.json: unknown map '%s'" % map_id)
	if GameData.get_entry("rulesets", str(t.get("ruleset", ""))).is_empty():
		p.append("career.json: unknown ruleset '%s'" % t.get("ruleset", ""))
	for mech_id: String in t.get("starters", {}):
		var mech := GameData.get_entry("mechs", mech_id)
		if mech.is_empty():
			p.append("career.json: unknown starter mech '%s'" % mech_id)
			continue
		var wanted: Dictionary = t["starters"][mech_id].get("loadout", {})
		var made := Loadout.complete(wanted, mech_id)
		for slot in Loadout.SLOTS:
			if made[slot] != wanted.get(slot):
				p.append("career.json: starter %s can't use %s '%s'" % [mech_id, slot, wanted.get(slot)])
		if not Loadout.fits(mech, made):
			p.append("career.json: starter %s's loadout is too heavy" % mech_id)
	var repairs: Dictionary = t.get("repairs", {})
	for key in ["cost_per_health", "curve", "replace_mult", "league_mult"]:
		if not repairs.has(key):
			p.append("career.json: repairs needs %s" % key)
	for entry: Dictionary in t.get("leagues", []):
		if not (repairs.get("league_mult", {}) as Dictionary).has(str(entry.get("id", ""))):
			p.append("career.json: repairs.league_mult has no price level for league %s" % entry.get("id", "?"))
	var shop: Dictionary = t.get("shop", {})
	p.append_array(PartUpgrades.validate(t.get("leagues", []), shop.get("leagues", {})))
	p.append_array(Contracts.validate())
	p.append_array(Guns.validate((shop.get("leagues", {}) as Dictionary).keys()))
	if not shop.has("items") or not shop.has("leagues") or not (shop.get("sell_back", -1.0) is float):
		p.append("career.json: shop needs sell_back, leagues and items")
	else:
		var seen_items := {}
		for entry: Dictionary in shop["items"]:
			var key := "%s/%s" % [entry.get("kind", "?"), entry.get("id", "?")]
			if seen_items.has(key):
				p.append("career.json: shop sells %s twice" % key)
			seen_items[key] = true
			if not KINDS.has(str(entry.get("kind", ""))) or _data_entry(str(entry.get("kind", "")), str(entry.get("id", ""))).is_empty():
				p.append("career.json: shop item %s doesn't exist" % key)
			elif entry["kind"] == "weapon" and not Loadout.options("primary").has(entry["id"]):
				p.append("career.json: shop weapon %s can't go in a gun slot" % key)
			if not (shop["leagues"] as Dictionary).has(str(entry.get("league", ""))):
				p.append("career.json: shop item %s has unknown league '%s'" % [key, entry.get("league", "")])
			if int(entry.get("price", 0)) <= 0:
				p.append("career.json: shop item %s needs a price" % key)
		for entry: Dictionary in t.get("leagues", []):
			if not (shop["leagues"] as Dictionary).has(str(entry.get("id", ""))):
				p.append("career.json: league %s isn't in the shop's league order" % entry.get("id", "?"))
	var teams: Array = [t.get("player_team", {})]
	for entry: Dictionary in t.get("leagues", []):
		teams.append_array(entry.get("teams", []))
		# Your team starts in the first league, so every league's line-up (with you in it or not)
		# is an even number of teams that pair up each round.
		var size := (entry.get("teams", []) as Array).size() + (1 if entry == t["leagues"][0] else 0)
		if size % 2 != 0 or size < int(t.get("playoffs", {}).get("teams", 4)):
			p.append("career.json: league %s needs an even number of teams (yours counted in the first), at least the playoff places" % entry.get("id", "?"))
		if int(t.get("promotion", 0)) + int(t.get("relegation", 0)) > size:
			p.append("career.json: league %s is too small for its promotion and relegation places" % entry.get("id", "?"))
		if not (GameData.ai_table()["levels"] as Dictionary).has(str(entry.get("level", ""))):
			p.append("career.json: league %s has unknown level '%s'" % [entry.get("id", "?"), entry.get("level", "")])
	var seen := {}
	for entry: Dictionary in teams:
		var id := str(entry.get("id", ""))
		if id == "" or seen.has(id):
			p.append("career.json: team ids must be set and different ('%s')" % id)
		seen[id] = true
		var mechs: Array = (entry.get("mechs", []) as Array).duplicate()
		for mate: Dictionary in entry.get("teammates", []):
			mechs.append(mate.get("mech", ""))
		for mech_id in mechs:
			if GameData.get_entry("mechs", str(mech_id)).is_empty():
				p.append("career.json: team %s uses unknown mech '%s'" % [id, mech_id])
		if not (GameData.ai_table()["levels"] as Dictionary).has(str(entry.get("level", ""))):
			p.append("career.json: team %s has unknown level '%s'" % [id, entry.get("level", "")])
		for mech_id in mechs:
			p.append_array(_check_loadout("team %s" % id, str(mech_id), entry.get("loadout", {})))
	var mates: Array = t.get("player_team", {}).get("teammates", [])
	for entry: Dictionary in t.get("leagues", []):
		var support: Dictionary = entry.get("teammates", {})
		if support.is_empty():
			continue
		if not (GameData.ai_table()["levels"] as Dictionary).has(str(support.get("level", ""))):
			p.append("career.json: league %s teammates have unknown level '%s'" % [entry.get("id", "?"), support.get("level", "")])
		for mate: Dictionary in mates:
			p.append_array(_check_loadout("league %s teammates" % entry.get("id", "?"), str(mate.get("mech", "")), support.get("loadout", {})))
	p.append_array(CareerPilots.validate())
	return p


## Problems with a loadout on a mech: a slot it can't take, or too heavy.
static func _check_loadout(what: String, mech_id: String, wanted: Dictionary) -> Array[String]:
	var p: Array[String] = []
	var mech := GameData.get_entry("mechs", mech_id)
	if mech.is_empty():
		return p
	var made := Loadout.complete(wanted, mech_id)
	for slot in Loadout.SLOTS:
		if made[slot] != wanted.get(slot):
			p.append("career.json: %s: the %s can't use %s '%s'" % [what, mech_id, slot, wanted.get(slot)])
	if not Loadout.fits(mech, made):
		p.append("career.json: %s: too heavy for the %s" % [what, mech_id])
	return p
