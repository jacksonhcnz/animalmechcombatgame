class_name CareerPilots
extends RefCounted
## Story mode's computer pilots as people: every pilot in every league has a record that lasts the
## whole career. It holds their traits (data/ai.json "traits") and fighting style, how they're doing
## (form, wins and losses, kills and deaths) and who they fly for. Each match moves them: pilots who
## win and do well sharpen up, ones on a losing run go off the boil and may change how they fight.
##
## Every team has a manager (data/career.json "managers"), yours included. On a losing run the
## manager looks for the pilot who is costing them games, and may drop them for a free agent. The
## dropped pilot becomes a free agent and can turn up on another team later.
##
## It's all in the career save: "pilots" {name: record}, "lineups" {team id: [names]} for the other
## teams (your own team's is "crew"), "free_agents" [names], "runs" {team id: losses in a row} and
## "pilot_news", newest first.

const NEWS_KEPT := 30


static func rules() -> Dictionary:
	return Career.table()["managers"]


static func _data() -> Dictionary:
	return Career.current()


static func _rng(what: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d %s" % [int(_data().get("seed", 0)), what])
	return rng


static func _when() -> String:
	var season: Dictionary = _data().get("season", {})
	return "%d %d" % [int(season.get("number", 1)), (season.get("played", []) as Array).size()]


## Fills in whatever a save is missing: line-ups, free agents and a record for everyone.
static func ensure() -> void:
	var d := _data()
	for key in ["pilots", "lineups", "runs"]:
		if not d.has(key):
			d[key] = {}
	if not d.has("pilot_news"):
		d["pilot_news"] = []
	if not d.has("free_agents"):
		d["free_agents"] = (rules()["free_agents"] as Array).duplicate()
	for mate: Dictionary in d.get("crew", []):
		record(str(mate["name"]), Career.mate_level(mate), str(mate.get("personality", "")))
	for league_id: String in d.get("rosters", {}):
		for id: Variant in d["rosters"][league_id]:
			var entry := Career.team(str(id))
			if entry.has("pilots") and not d["lineups"].has(str(id)):
				d["lineups"][str(id)] = (entry["pilots"] as Array).duplicate()
				settle(str(id), league_id)


## A pilot's record, made (the same way every time for this career) if they're new.
static func record(name: String, level: String = "normal", personality: String = "") -> Dictionary:
	var all: Dictionary = _data().get_or_add("pilots", {})
	if not all.has(name):
		var rng := _rng("pilot " + name)
		var style := str(GameData.ai_table()["personality_styles"].get(personality, PilotMind.roll_style(rng)))
		all[name] = {"traits": PilotMind.roll_traits(level, rng), "style": style, "form": 0.0, "w": 0, "l": 0, "kills": 0, "deaths": 0, "run": 0}
	return all[name]


static func rating(name: String) -> int:
	return PilotMind.rating(record(name)["traits"])


static func style_name(name: String) -> String:
	return str(PilotMind.style_info(str(record(name)["style"])).get("name", ""))


static func form_word(form: float) -> String:
	if form >= 0.5:
		return "on fire"
	if form >= 0.15:
		return "in form"
	if form > -0.15:
		return "steady"
	return "struggling" if form > -0.5 else "in a slump"


## The three pilots of a computer team, as they stand now.
static func lineup(team_id: String) -> Array:
	var held: Dictionary = _data().get("lineups", {})
	return held[team_id] if held.has(team_id) else Career.team(team_id).get("pilots", [])


## What a match needs to know to fly a pilot (NetSession's roster entry).
static func for_match(name: String, level: String, personality: String = "") -> Dictionary:
	var r := record(name, level, personality)
	return {"traits": (r["traits"] as Dictionary).duplicate(), "style": r["style"], "morale": float(r["form"]) * 0.5}


## A computer team's strength in a worked-out match: its own, moved by how good its pilots have
## become and how they're doing.
static func strength(entry: Dictionary) -> float:
	var id := str(entry.get("id", ""))
	var names := lineup(id)
	if names.is_empty():
		return float(entry.get("strength", 0.5))
	var centre := float(GameData.ai_table()["traits"]["centre"].get(Career.team_level(entry, Career.league_of(id)), 50.0))
	var sum := 0.0
	for name: Variant in names:
		sum += (rating(str(name)) - centre) / 120.0 + float(record(str(name))["form"]) * 0.08
	return float(entry.get("strength", 0.5)) + sum / names.size()


## Brings a team's pilots up to what its league flies at (when it's new there, having gone up).
static func settle(team_id: String, league_id: String) -> void:
	var entry := Career.team(team_id)
	var level := Career.team_level(entry, league_id)
	for name: Variant in lineup(team_id):
		_lift(str(name), level)


static func _lift(name: String, level: String) -> void:
	var r := record(name, level)
	var gap := float(GameData.ai_table()["traits"]["centre"].get(level, 50.0)) - 12.0 - rating(name)
	if gap > 0.0:
		sharpen(r, gap)


## Moves every trait by `amount`.
static func sharpen(r: Dictionary, amount: float) -> void:
	for id: String in r["traits"]:
		_move(r, id, amount)


static func _move(r: Dictionary, id: String, amount: float) -> void:
	r["traits"][id] = snappedf(clampf(float(r["traits"][id]) + amount, 5.0, 97.0), 0.01)


# ---------------------------------------------------------------- after a match

## One pilot's match: their record, form and traits. `kills` and `deaths` are theirs in it.
static func played(name: String, won: bool, kills: int, deaths: int, rng: RandomNumberGenerator) -> void:
	var r := record(name)
	r["w" if won else "l"] = int(r["w" if won else "l"]) + 1
	r["kills"] = int(r["kills"]) + kills
	r["deaths"] = int(r["deaths"]) + deaths
	r["run"] = 0 if won else int(r["run"]) + 1
	var showing := clampf((kills - deaths) / 3.0, -1.0, 1.0)
	r["form"] = snappedf(clampf(float(r["form"]) * 0.75 + (0.18 if won else -0.18) + showing * 0.22, -1.0, 1.0), 0.001)
	var g: Dictionary = rules()["growth"]
	# Their own shooting shows in aim and reactions, the result in nerve and teamwork, and everyone
	# learns a little about fighting from any match.
	_grow(r, "aim", showing * float(g["showing"]), rng)
	_grow(r, "reactions", showing * float(g["showing"]), rng)
	_grow(r, "nerve", float(g["win"]) if won else -float(g["loss"]), rng)
	_grow(r, "teamwork", float(g["win"]) if won else -float(g["loss"]), rng)
	_grow(r, "smarts", float(g["lesson"]), rng)
	_grow(r, "awareness", float(g["lesson"]), rng)
	# Keep losing and a thinking pilot tries something else.
	if int(r["run"]) >= int(rules()["style_change_after"]) and rng.randf() < 0.25 + float(r["traits"]["smarts"]) / 200.0:
		var next := str(GameData.ai_table()["adapt"].get(str(r["style"]), ""))
		if next != "":
			r["style"] = next
			r["run"] = 0
			news({"kind": "style", "name": name, "style": next})


## Getting better is harder the better you are; getting worse, the worse you are.
static func _grow(r: Dictionary, id: String, amount: float, rng: RandomNumberGenerator) -> void:
	var now := float(r["traits"][id])
	var room := (100.0 - now) / 50.0 if amount > 0.0 else now / 50.0
	_move(r, id, amount * clampf(room, 0.1, 1.6) * rng.randf_range(0.5, 1.5))


## A computer team's match against another, worked out rather than played: everybody's numbers are
## made up to fit the result.
static func worked_out(team_id: String, won: bool) -> void:
	var rng := _rng("match %s %s" % [team_id, _when()])
	for name: Variant in lineup(team_id):
		var good := (rating(str(name)) - 50.0) / 50.0
		played(str(name), won, clampi(roundi(rng.randfn((3.4 if won else 2.0) + good, 1.2)), 0, 8), clampi(roundi(rng.randfn((2.0 if won else 3.2) - good, 0.9)), 0, 5), rng)
	_review(team_id, won)


## The match you played: `results` is {name: {"kills", "deaths"}} for the computer pilots in it
## (empty if it was forfeited, or worked out).
static func after_yours(opponent: String, won: bool, results: Dictionary) -> void:
	var rng := _rng("yours " + _when())
	var mine := Career.my_team_id()
	for mate: Dictionary in Career.teammates():
		if not mate.get("stand_in", false) and results.has(str(mate["name"])):
			var row: Dictionary = results[str(mate["name"])]
			played(str(mate["name"]), won, int(row["kills"]), int(row["deaths"]), rng)
	if results.is_empty():
		worked_out(opponent, not won)
	else:
		for name: Variant in lineup(opponent):
			var row: Dictionary = results.get(str(name), {"kills": 0, "deaths": 0})
			played(str(name), not won, int(row["kills"]), int(row["deaths"]), rng)
		_review(opponent, not won)
	if not Career.is_independent():
		_review(mine, won)


# ---------------------------------------------------------------- managers

## How many losses in a row a team's manager puts up with before looking for someone to blame.
static func patience(team_id: String) -> int:
	var span: Array = rules()["patience"]
	return _rng("manager " + team_id).randi_range(int(span[0]), int(span[1]))


static func manager_word(team_id: String) -> String:
	var span: Array = rules()["patience"]
	if int(span[0]) == int(span[1]):
		return ""  # they're all the same
	var p := patience(team_id)
	return "ruthless" if p <= int(span[0]) else ("patient" if p >= int(span[1]) else "fair")


## The manager after a match: counts the losing run, and on a long one drops whoever is costing
## them games, if anyone clearly is.
static func _review(team_id: String, won: bool) -> void:
	var runs: Dictionary = _data().get_or_add("runs", {})
	runs[team_id] = 0 if won else int(runs.get(team_id, 0)) + 1
	if int(runs[team_id]) < patience(team_id):
		return
	var worst := costing(team_id)
	if worst != "" and _rng("review %s %s" % [team_id, _when()]).randf() < float(rules()["drop_chance"]):
		drop(team_id, worst)
		runs[team_id] = 0


## The pilot costing a team its games: the one in the worst form, if it's bad ("" if nobody's is).
static func costing(team_id: String) -> String:
	var worst := ""
	var low := float(rules()["drop_form"])
	for name in _staff(team_id):
		var form := float(record(name)["form"])
		if form < low:
			low = form
			worst = name
	return worst


## Who a manager can drop: your teammates (not an injured one) on your team, or a team's line-up.
static func _staff(team_id: String) -> Array[String]:
	var names: Array[String] = []
	if team_id == Career.my_team_id():
		for mate: Dictionary in _data().get("crew", []):
			if int(mate.get("injured", 0)) <= 0:
				names.append(str(mate["name"]))
	else:
		for name: Variant in lineup(team_id):
			names.append(str(name))
	return names


## Drops a pilot from a team for the best free agent going. Returns the new pilot's name ("" if
## there's nobody to sign, and they stay).
static func drop(team_id: String, name: String) -> String:
	var level := Career.teammate_level() if team_id == Career.my_team_id() else Career.team_level(Career.team(team_id), Career.league_of(team_id))
	var fresh := sign_free_agent(level, "sign %s %s" % [team_id, _when()])
	if fresh == "":
		return ""
	_swap(team_id, name, fresh)
	(_data()["free_agents"] as Array).append(name)
	record(name)["form"] = 0.0
	record(name)["run"] = 0
	for gone: Dictionary in _data().get("former", []):
		if str(gone["name"]) == name:
			gone["team"] = ""
	news({"kind": "dropped", "name": name, "new": fresh, "team": team_id})
	return fresh


static func _swap(team_id: String, out: String, fresh: String) -> void:
	if team_id == Career.my_team_id():
		var crew: Array = _data()["crew"]
		for i in crew.size():
			if str(crew[i]["name"]) == out:
				crew[i] = Career._new_mate(fresh, str(crew[i]["mech"]), personality_for(fresh))
	else:
		var names := lineup(team_id)
		var at := names.find(out)
		if at >= 0:
			names[at] = fresh
	for gone: Dictionary in _data().get("former", []):
		if str(gone["name"]) == fresh:
			gone["team"] = team_id


## A pilot's personality, for one joining your team: what the data says, or whatever suits how
## they fly.
static func personality_for(name: String) -> String:
	for entry: Dictionary in Career.table()["crew"]["pool"]:
		if entry["name"] == name:
			return str(entry["personality"])
	var styles: Dictionary = GameData.ai_table()["personality_styles"]
	for kind: String in styles:
		if styles[kind] == record(name)["style"]:
			return kind
	return styles.keys()[absi(hash(name)) % styles.size()]


## Takes the best of a few free agents off the list, brought up to `level` if they're short of it.
static func sign_free_agent(level: String, what: String) -> String:
	var agents: Array = _data()["free_agents"]
	if agents.is_empty():
		return ""
	var rng := _rng(what)
	var best := ""
	for i in 3:
		var name := str(agents[rng.randi() % agents.size()])
		record(name, level)
		if best == "" or rating(name) > rating(best):
			best = name
	agents.erase(best)
	_lift(best, level)
	return best


## You've changed teams: your old one keeps its pilots, with someone new in the seat you left if
## it's short, and your new teammates come off your new team's line-up.
static func changed_team(before: String, old_crew: Array) -> void:
	var entry := Career.team(before)
	if not entry.has("pilots"):
		return
	var names: Array = []
	for mate: Dictionary in old_crew:
		names.append(str(mate["name"]))
	for name: Variant in lineup(before):
		if names.size() < (entry["mechs"] as Array).size() and not names.has(str(name)) and not (_data()["free_agents"] as Array).has(str(name)):
			names.append(str(name))
	_data()["lineups"][before] = names


## A teammate who left yours takes a seat on another team; whoever had it is let go.
static func joined_team(name: String, team_id: String) -> void:
	var names := lineup(team_id)
	if names.is_empty() or names.has(name):
		return
	(_data()["free_agents"] as Array).append(str(names[0]))
	names[0] = name


## The end of a season in a league you weren't in: everyone has had a season's worth of results,
## and the bottom teams' managers have had enough of somebody.
static func season_elsewhere(rows: Array) -> void:
	for place in rows.size():
		var id := str(rows[place]["team"])
		var won := place < rows.size() / 2
		for i in 3:
			var rng := _rng("season %s %s %d" % [id, _when(), i])
			for name: Variant in lineup(id):
				played(str(name), won, rng.randi_range(1, 4) if won else rng.randi_range(0, 3), rng.randi_range(0, 3) if won else rng.randi_range(1, 4), rng)
		if place >= rows.size() - 2:
			var worst := costing(id)
			if worst != "":
				drop(id, worst)


## A new season: teams that have come up bring their pilots up to it.
static func new_season() -> void:
	for league_id: String in Career.rosters():
		for id: Variant in Career.rosters()[league_id]:
			settle(str(id), league_id)
	for mate: Dictionary in _data().get("crew", []):
		_lift(str(mate["name"]), Career.mate_level(mate))


# ---------------------------------------------------------------- news

static func news(item: Dictionary) -> void:
	var list: Array = _data().get_or_add("pilot_news", [])
	item["season"] = int((_data().get("season", {}) as Dictionary).get("number", 1))
	list.push_front(item)
	while list.size() > NEWS_KEPT:
		list.pop_back()


static func news_text(item: Dictionary) -> String:
	match str(item["kind"]):
		"dropped":
			var team := str(item["team"])
			var who := "Your manager" if team == Career.my_team_id() else str(Career.team(team).get("name", team))
			return "%s dropped %s after a losing run and signed %s." % [who, item["name"], item["new"]]
		"style":
			return "%s has changed how they fight: now a %s." % [item["name"], str(PilotMind.style_info(str(item["style"])).get("name", "")).to_lower()]
	return ""


## The news worth a line in the garage: what managers did, and your own teammates' changes.
static func headlines(count: int) -> Array[String]:
	var mine: Array[String] = []
	for mate: Dictionary in _data().get("crew", []):
		mine.append(str(mate["name"]))
	var lines: Array[String] = []
	for item: Dictionary in _data().get("pilot_news", []):
		if lines.size() >= count:
			break
		if str(item["kind"]) == "dropped" or mine.has(str(item["name"])):
			lines.append(news_text(item))
	return lines


static func validate() -> Array[String]:
	var p: Array[String] = []
	var t := Career.table()
	if not t.has("managers"):
		return ["career.json: managers is required"]
	var m: Dictionary = t["managers"]
	var span: Variant = m.get("patience")
	if not span is Array or (span as Array).size() != 2 or int(span[0]) < 1 or int(span[1]) < int(span[0]):
		p.append("career.json: managers.patience must be [fewest, most] losses")
	for key in ["drop_chance", "drop_form", "style_change_after"]:
		if not (m.get(key) is float or m.get(key) is int):
			p.append("career.json: managers.%s must be a number" % key)
	for key in ["win", "loss", "showing", "lesson"]:
		if not (m.get("growth", {}) as Dictionary).has(key):
			p.append("career.json: managers.growth.%s is required" % key)
	# Records go by name, so nobody can share one.
	var seen := {}
	var names: Array = (m.get("free_agents", []) as Array) + (t["player_team"]["pilots"] as Array)
	for entry: Dictionary in t["leagues"]:
		for other: Dictionary in entry["teams"]:
			names += other.get("pilots", [])
	for entry: Dictionary in t["crew"]["pool"]:
		names.append(entry["name"])
	for name: Variant in names:
		if seen.has(name):
			p.append("career.json: two pilots are called %s" % name)
		seen[name] = true
	return p
