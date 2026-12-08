class_name Career
extends RefCounted
## Story mode: your career as a pilot on a three-pilot team, kept on this PC in
## user://career.json and separate from online play (no weapon XP, online stats or loadouts cross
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
## {"version", "pilot", "mech", "loadout", "owned": {"weapon", "equipment", "perk"}, "credits",
##  "earned", "paid_to_team", "spent", "seed",
##  "contract": {"team", "seasons", "seasons_left", "team_cut", "signing_bonus", "services"},
##  "league", "season": {"number", "schedule": [{"opponent", "map"}], "played": [result...],
##  "standings": {team: {"w", "l"}}}, "seasons_done": [{"number", "position", "w", "l", "earned"}],
##  "last": result}

const VERSION := 1
const TABLE_PATH := "res://data/career.json"

static var path: String = "user://career.json"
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


static func has_career() -> bool:
	_ensure()
	return not _data.is_empty()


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
			"services": rookie.get("services", []),
		},
		"league": str(t["leagues"][0]["id"]),
		"seasons_done": [],
		"last": {},
	}
	_data["season"] = _new_season(1)
	save()


static func league() -> Dictionary:
	_ensure()
	for entry: Dictionary in table()["leagues"]:
		if entry["id"] == _data.get("league", ""):
			return entry
	return table()["leagues"][0]


## A team by id: the player's team or one in the league.
static func team(id: String) -> Dictionary:
	var t := table()
	if t["player_team"]["id"] == id:
		return t["player_team"]
	for entry: Dictionary in t["leagues"]:
		for other: Dictionary in entry["teams"]:
			if other["id"] == id:
				return other
	return {}


static func my_team() -> Dictionary:
	_ensure()
	return team(str(_data.get("contract", {}).get("team", "")))


## A season's fixtures: every team in the league once, then rematches up to `season_matches`,
## shuffled, with the maps in turn.
static func _new_season(number: int) -> Dictionary:
	var t := table()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 31 + number
	var opponents: Array = []
	for entry: Dictionary in league()["teams"]:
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
	return {"number": number, "schedule": schedule, "played": [], "standings": standings}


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


static func season_over() -> bool:
	var s := season()
	return s.is_empty() or (s["played"] as Array).size() >= (s["schedule"] as Array).size()


## The next match: {"index", "opponent", "map"}, or empty when the season is over.
static func next_fixture() -> Dictionary:
	if season_over():
		return {}
	var s := season()
	var index := (s["played"] as Array).size()
	var fixture: Dictionary = (s["schedule"][index] as Dictionary).duplicate()
	fixture["index"] = index
	return fixture


## The computer pilots for a fixture, for NetSession.start_offline: your two teammates on team 1
## and the opposing team on team 2. [{"name", "mech", "team", "level", "loadout"}, ...]
static func match_roster(fixture: Dictionary) -> Array:
	var mine := my_team()
	# Your teammates fly and are kitted out for the league you're in.
	var support: Dictionary = league().get("teammates", {})
	var roster: Array = []
	for mate: Dictionary in mine.get("teammates", []):
		roster.append({"name": mate["name"], "mech": mate["mech"], "team": 1, "level": str(support.get("level", mine.get("level", "normal"))), "loadout": support.get("loadout", mine.get("loadout", {}))})
	var them := team(str(fixture.get("opponent", "")))
	var mechs: Array = them.get("mechs", [])
	var pilots: Array = them.get("pilots", [])
	for i in mechs.size():
		roster.append({"name": str(pilots[i]) if i < pilots.size() else "Pilot %d" % (i + 1), "mech": mechs[i], "team": 2, "level": str(them.get("level", "easy")), "loadout": them.get("loadout", {})})
	return roster


## What a match pays: the prize for a win or a loss (nothing for a forfeit), the team's cut and
## the rest, which is yours. {"prize", "team_cut", "paid"}
static func payout(won: bool, forfeit: bool = false) -> Dictionary:
	_ensure()
	var l := league()
	var prize := 0 if forfeit else int(l["prize_win"] if won else l["prize_loss"])
	var cut := int(round(prize * float(_data["contract"]["team_cut"])))
	return {"prize": prize, "team_cut": cut, "paid": prize - cut}


## Records the next fixture's result, pays out, plays the league's other matches that round, and
## saves. Returns the result: {"opponent", "map", "won", "rounds": [ours, theirs], "kills",
## "deaths", "forfeit", "prize", "team_cut", "paid"}.
static func record_result(won: bool, rounds: Array, kills: int, deaths: int, forfeit: bool = false) -> Dictionary:
	var fixture := next_fixture()
	if fixture.is_empty():
		return {}
	if forfeit:
		won = false
	var result := {
		"opponent": fixture["opponent"], "map": fixture["map"], "won": won,
		"rounds": [int(rounds[0]), int(rounds[1])] if rounds.size() == 2 else [0, 0],
		"kills": kills, "deaths": deaths, "forfeit": forfeit,
	}
	result.merge(payout(won, forfeit))
	_data["credits"] = int(_data["credits"]) + int(result["paid"])
	_data["earned"] = int(_data["earned"]) + int(result["paid"])
	_data["paid_to_team"] = int(_data["paid_to_team"]) + int(result["team_cut"])
	var s: Dictionary = _data["season"]
	var standings: Dictionary = s["standings"]
	_tally(standings, my_team_id(), won)
	_tally(standings, str(fixture["opponent"]), not won)
	_play_other_matches(standings, str(fixture["opponent"]), int(fixture["index"]))
	(s["played"] as Array).append(result)
	_data["last"] = result
	save()
	return result


static func _tally(standings: Dictionary, id: String, won: bool) -> void:
	var row: Dictionary = standings.get(id, {"w": 0, "l": 0})
	row["w" if won else "l"] = int(row["w" if won else "l"]) + 1
	standings[id] = row


## The rest of the league plays the same round: the teams not facing you pair up, and the stronger
## team is likelier to win.
static func _play_other_matches(standings: Dictionary, busy: String, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_data.get("seed", 0)) * 7919 + int(season().get("number", 1)) * 101 + index
	var free: Array = []
	for entry: Dictionary in league()["teams"]:
		if entry["id"] != busy:
			free.append(entry)
	_shuffle(free, rng)
	for i in range(0, free.size() - 1, 2):
		var a: Dictionary = free[i]
		var b: Dictionary = free[i + 1]
		var chance := clampf(0.5 + (float(a.get("strength", 0.5)) - float(b.get("strength", 0.5))) * 0.8, 0.1, 0.9)
		var a_wins := rng.randf() < chance
		_tally(standings, a["id"], a_wins)
		_tally(standings, b["id"], not a_wins)


## The league table, best first: [{"team", "name", "w", "l", "mine"}, ...]. Ties go to fewer
## losses, then the name.
static func standings() -> Array:
	var rows: Array = []
	var table_now: Dictionary = season().get("standings", {})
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


## Where a place in the table leaves your team: "up" (promoted), "down" (relegated) or "stay".
## The top league has no promotion and the bottom one no relegation.
static func outcome_for(place: int) -> String:
	var t := table()
	var index := league_index()
	var teams := (league()["teams"] as Array).size() + 1
	if place <= int(t.get("promotion", 0)) and index < leagues().size() - 1:
		return "up"
	if place > teams - int(t.get("relegation", 0)) and index > 0:
		return "down"
	return "stay"


## Where the season (as the table stands) leaves your team, as outcome_for.
static func season_outcome() -> String:
	return outcome_for(position())


## After the last match of a season: files the season's summary, moves your team up or down a
## league by its place in the table, counts down the contract and starts the next season.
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
	(_data["seasons_done"] as Array).append({"number": int(s["number"]), "league": from, "position": position(), "w": int(mine["w"]), "l": int(mine["l"]), "earned": earned, "moved": moved})
	if moved != "stay":
		_data["league"] = str(leagues()[league_index() + (1 if moved == "up" else -1)]["id"])
	var contract: Dictionary = _data["contract"]
	contract["seasons_left"] = maxi(0, int(contract["seasons_left"]) - 1)
	_data["season"] = _new_season(int(s["number"]) + 1)
	_data["last"] = {}
	save()


## Signs on again for another rookie-length contract with the same terms (until contract offers
## from other teams arrive in a later version).
static func renew() -> void:
	_ensure()
	var rookie: Dictionary = table()["rookie_contract"]
	var contract: Dictionary = _data["contract"]
	contract["seasons"] = int(rookie["seasons"])
	contract["seasons_left"] = int(rookie["seasons"])
	save()


## --- The shop ---

const KINDS: Array[String] = ["weapon", "equipment", "perk"]


## The gear in a loadout, as owned items: {"weapon": [...], "equipment": [...], "perk": [...]}.
static func _gear_of(loadout: Dictionary) -> Dictionary:
	var gear := {"weapon": [], "equipment": [], "perk": []}
	for slot in ["primary", "secondary"]:
		var id := str(loadout.get(slot, ""))
		if id != "" and not (gear["weapon"] as Array).has(id):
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
	if shop_entry(kind, id).is_empty():
		return "That can't be sold."
	if equipped(kind, id):
		return "Take it off your mech first."
	_data["credits"] = int(_data["credits"]) + sell_price(kind, id)
	(_data["owned"][kind] as Array).erase(id)
	save()
	return ""


## Changes your mech's loadout. Returns why not ("" when changed): something you don't own or
## your mech can't use, or too heavy to carry.
static func set_loadout(choice: Dictionary) -> String:
	_ensure()
	var mech_id := str(_data["mech"])
	var made := Loadout.complete(choice, mech_id)
	for slot in Loadout.SLOTS:
		var kind := "weapon" if slot == "primary" or slot == "secondary" else ("perk" if slot == "perk" else "equipment")
		if made[slot] != choice.get(slot, made[slot]) or not owns(kind, str(made[slot])):
			return "You don't own %s." % str(_data_entry(kind, str(choice.get(slot, ""))).get("name", choice.get(slot, "that")))
	var mech := GameData.get_entry("mechs", mech_id)
	if not Loadout.fits(mech, made):
		return "Too heavy: %d of %d carried." % [roundi(Loadout.weight(mech, made)), roundi(Points.carry_capacity(mech))]
	_data["loadout"] = made
	save()
	return ""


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
	var shop: Dictionary = t.get("shop", {})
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
		if (entry.get("teams", []) as Array).size() % 2 == 0:
			p.append("career.json: league %s needs an odd number of other teams, so the rest pair up each round" % entry.get("id", "?"))
	var seen := {}
	for entry: Dictionary in teams:
		var id := str(entry.get("id", ""))
		if id == "" or seen.has(id):
			p.append("career.json: team ids must be set and different ('%s')" % id)
		seen[id] = true
		var mechs: Array = entry.get("mechs", [])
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
