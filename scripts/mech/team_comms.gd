class_name TeamComms
extends RefCounted
## One team's radio. Computer pilots (PilotMind) say things here; each line goes out when the
## channel is free, and only then do teammates learn what it says, so what they know is what was
## said. `said` carries every line, for the HUD (your own team's) and the match's chat log.
##
## Lines are in data/ai.json `radio`: {enemy} is the kind of mech, {place} where on the map, {way}
## which way it's heading and {mate} a teammate.

signal said(line: Dictionary)

## Seconds the channel is busy after a line, and how long a line may wait before it's old news.
const AIR_TIME := 1.5
const STALE := 4.0
## What goes first when several want to talk (the rest come after).
const FIRST := {"hurt": 0, "order": 0, "hit": 1, "contact": 1, "kill": 1, "coming": 2, "last": 2, "adapt": 2, "copy": 3, "moving": 3, "heard": 3, "flank": 3, "mate_down": 3}

var team: int = 1
var members: Array[PilotMind] = []
## People on the team, who can hear the radio too.
var people: int = 0
## Half the map's size across (x, z), for naming places.
var half := Vector2(200, 200)
var clock: float = 0.0

var _rng := RandomNumberGenerator.new()
var _busy: float = 0.0
var _waiting: Array[Dictionary] = []
var _reported: Dictionary = {}
var _last_text: Dictionary = {}


func _init(team_id: int = 1) -> void:
	team = team_id
	_rng.randomize()


## Starts a round with a clear channel.
func clear() -> void:
	_waiting.clear()
	_reported.clear()


## Wants to say something, in `delay` seconds. A pilot on its own has nobody to tell.
func say(who: PilotMind, kind: String, about: Dictionary = {}, delay: float = 0.0) -> void:
	if members.size() + people >= 2:
		if is_instance_valid(about.get("mech")):
			about["enemy"] = str((about["mech"] as Mech).def.get("name", "mech"))
		_waiting.append({"who": who, "kind": kind, "about": about, "at": clock + delay})


## How long since the team was last told about an enemy (seconds).
func age_of(enemy: Mech) -> float:
	return clock - float(_reported.get(enemy, -999.0))


func step(delta: float) -> void:
	clock += delta
	_busy -= delta
	if _busy > 0.0 or _waiting.is_empty():
		return
	_waiting = _waiting.filter(func(l: Dictionary) -> bool: return clock - float(l["at"]) <= STALE and _still_true(l))
	var next := {}
	for line in _waiting:
		if clock >= float(line["at"]) and (next.is_empty() or int(FIRST.get(line["kind"], 5)) < int(FIRST.get(next["kind"], 5))):
			next = line
	if not next.is_empty():
		_waiting.erase(next)
		_send(next)


func _still_true(line: Dictionary) -> bool:
	var about: Dictionary = line["about"]
	if ["won", "lost_round", "kill"].has(line["kind"]):
		return true
	if not (line["who"] as PilotMind).alive():
		return false
	if about.has("mech") and (not is_instance_valid(about["mech"]) or (about["mech"] as Mech).is_dead()):
		return false
	# Two pilots see the same mech: one of them says so.
	return not (line["kind"] == "contact" and age_of(about["mech"]) < 4.0)


func _send(line: Dictionary) -> void:
	var who: PilotMind = line["who"]
	var about: Dictionary = line["about"]
	var kind := str(line["kind"])
	_busy = AIR_TIME
	var out := {"team": team, "name": who.name, "kind": kind, "text": _words(who, kind, about)}
	if about.has("mech") and about.has("pos"):
		out["enemy_at"] = about["pos"]
		_reported[about["mech"]] = clock
		for other in members:
			if other != who:
				other.told(about["mech"], about["pos"], about.get("vel", Vector3.ZERO), clock - float(line["at"]), who.name)
		if kind == "contact":
			_acknowledge(who, about)
	if bool(about.get("help", false)):
		for other in members:
			if other != who and other.asked_for_help(who):
				say(other, "coming", {"mate": who.name}, _rng.randf_range(0.8, 1.6))
				break
	said.emit(out)


## Now and then somebody answers a report.
func _acknowledge(who: PilotMind, about: Dictionary) -> void:
	for other in members:
		if other != who and other.alive() and not other.in_sight(about["mech"]) and _rng.randf() < other.part("teamwork") * 0.45:
			say(other, "copy", {"mate": who.name, "mech": about["mech"]}, _rng.randf_range(0.8, 1.8))
			return


## A person on the team says one of the voice menu's calls (data/ai.json `radio.voice`) right away.
## Returns the line as `said` carries it; teammates now know about the enemy it names, if any.
func person_says(who: String, id: String, about: Dictionary) -> Dictionary:
	_busy = AIR_TIME * 0.5
	var lines: Array = PilotMind.table()["radio"]["voice"].get(id, [id])
	var out := {"team": team, "name": who, "kind": "voice", "text": _fill(str(lines[_rng.randi() % lines.size()]), about, "")}
	if about.has("mech"):
		out["enemy_at"] = about["pos"]
		_reported[about["mech"]] = clock
		for other in members:
			other.told(about["mech"], about["pos"], about.get("vel", Vector3.ZERO), 0.0, who)
	return out


func _words(who: PilotMind, kind: String, about: Dictionary) -> String:
	var lines: Variant = PilotMind.table()["radio"].get(kind, [])
	if lines is Dictionary:
		lines = lines.get(who.style, [])
	var list: Array = lines
	if list.is_empty():
		return kind
	var index := _rng.randi() % list.size()
	if str(list[index]) == str(_last_text.get(kind, "")):
		index = (index + 1) % list.size()
	_last_text[kind] = str(list[index])
	var friend := str(about.get("mate", ""))
	if friend == "":
		var near := nearest_mate(who)
		friend = near.name if near != null else "you"
	return _fill(str(list[index]), about, friend)


func _fill(line: String, about: Dictionary, friend: String) -> String:
	var text := line.format({
		"enemy": str(about.get("enemy", "mech")),
		"place": place(about["pos"]) if about.has("pos") else "somewhere",
		"way": compass(Vector2(about["vel"].x, about["vel"].z)) if about.has("vel") else "off",
		"mate": friend.trim_prefix("Bot "),
	})
	return text.left(1).to_upper() + text.substr(1)


## A place on the map in words: "in the middle", "on the north side", "just east of the middle".
func place(at: Vector3) -> String:
	var flat := Vector2(at.x / maxf(half.x, 1.0), at.z / maxf(half.y, 1.0))
	var where := "in the middle"
	if flat.length() > 0.4:
		where = "on the %s side" % compass(flat)
	elif flat.length() > 0.15:
		where = "just %s of the middle" % compass(flat)
	return where + (", up high" if at.y > 24.0 else "")


## North is the top of the map (-Z).
static func compass(flat: Vector2) -> String:
	const NAMES: Array[String] = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	return NAMES[posmod(roundi(atan2(flat.x, -flat.y) / (PI / 4.0)), 8)]


func nearest_mate(who: PilotMind) -> PilotMind:
	var best: PilotMind
	var gap := INF
	for other in members:
		if other == who or not other.alive() or not who.alive():
			continue
		var d := who.mech.global_position.distance_to(other.mech.global_position)
		if d < gap:
			gap = d
			best = other
	return best


## The teammate for a wingman to follow: the nearest that isn't a wingman too, or one that comes
## before it in the team, so two wingmen don't follow each other in circles.
func leading_mate(who: PilotMind) -> PilotMind:
	var best: PilotMind
	var gap := INF
	for other in members:
		if other == who or not other.alive() or not who.alive():
			continue
		if other.info().get("search", "") == "stick" and members.find(other) > members.find(who):
			continue
		var d := who.mech.global_position.distance_to(other.mech.global_position)
		if d < gap:
			gap = d
			best = other
	return best


## How many teammates of `who` can see this enemy now.
func fighting(enemy: Mech, who: PilotMind) -> int:
	var count := 0
	for other in members:
		if other != who and other.alive() and other.in_sight(enemy):
			count += 1
	return count
