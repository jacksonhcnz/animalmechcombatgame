class_name PilotMind
extends RefCounted
## A computer pilot's head: what it knows, how good it is and what sort of pilot it is. AiPilot
## drives the mech; the mind tells it where the enemy is *as far as this pilot knows* and what to do
## about it. (An AiPilot without a mind, as the map checks use, is simply told where everyone is.)
##
## Knowledge. Nobody tells a pilot where the other team is. It learns from what it sees (in front of
## its guns, near enough, with nothing in the way: `sees`), what it hears (the sounds a player's
## radar shows), being shot, and what teammates say on the radio (TeamComms). It remembers where an
## enemy was last, for a while, and goes to look there.
##
## Traits (0 to 100, data/ai.json `traits`): aim, reactions, smarts, awareness, teamwork and nerve.
## Style (`styles`): charger, anchor, flanker, marksman, scout or wingman. Morale (-1 to 1) goes up
## with kills and won rounds and down with losses: a pilot on a roll presses harder and shoots a
## little straighter, a shaken one hangs back. A clever pilot that keeps losing changes its style.

const LOOK_EVERY := 0.15
## Seen again within this long of losing sight: no need to notice it all over again.
const KEEP_TRACK := 3.0
## How long after the last look a sighting still counts as seeing (a little over LOOK_EVERY).
const FRESH := 0.35
const DEFAULT_TRAIT := 50.0

var name: String = ""
var traits: Dictionary = {}
var style: String = "wingman"
var morale: float = 0.0
var mech: Mech
var comms: TeamComms
## The other team's mechs, as far as this pilot knows: {Mech: {"pos", "vel", "at" (when), "how"
## ("seen", "heard", "hit" or "told"), "by"}}.
var known: Dictionary = {}
var clock: float = 0.0
## What it's doing about it: {"do": "cover", "flank" or "help", "spot", "left"}, or {} to just fight.
var plan: Dictionary = {}
## Who it is helping.
var mate: PilotMind
var rounds_lost: int = 0

var _rng := RandomNumberGenerator.new()
var _look_left: float = 0.0
var _noticing: Dictionary = {}
var _heard_id: int = 0
var _health: float = 1.0
var _decide_left: float = 0.0
var _hit_at: float = -99.0
var _search := Vector3.INF
var _search_left: float = 0.0
var _searches: int = 0
var _home := Vector3.INF
var _said: Dictionary = {}


static func table() -> Dictionary:
	return GameData.ai_table()


static func trait_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry: Dictionary in table()["traits"]["list"]:
		ids.append(str(entry["id"]))
	return ids


static func style_info(id: String) -> Dictionary:
	return table()["styles"].get(id, {})


## Traits for a pilot of a level, each a little above or below it (`rng` decides which).
static func roll_traits(level_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var t: Dictionary = table()["traits"]
	var centre := float(t["centre"].get(level_id, t["centre"][table()["default_level"]]))
	var made := {}
	for id in trait_ids():
		made[id] = int(clampf(rng.randfn(centre, float(t["spread"])), 1.0, 99.0))
	return made


static func roll_style(rng: RandomNumberGenerator) -> String:
	var ids: Array = (table()["styles"] as Dictionary).keys()
	return str(ids[rng.randi() % ids.size()])


## A pilot's all-round rating (0 to 100): the traits averaged, aim and smarts counting double.
static func rating(of: Dictionary) -> int:
	var sum := 0.0
	var weight := 0.0
	for id in trait_ids():
		var w := 2.0 if id == "aim" or id == "smarts" else 1.0
		sum += float(of.get(id, DEFAULT_TRAIT)) * w
		weight += w
	return roundi(sum / weight)


## One of the level numbers (aim_error_deg and so on) for a trait value, read off between the
## levels, and a little beyond them at the ends.
static func level_value(key: String, value: float) -> float:
	var levels: Dictionary = table()["levels"]
	var centre: Dictionary = table()["traits"]["centre"]
	var ids: Array = centre.keys()
	var a := 0
	for i in range(1, ids.size() - 1):
		if value > float(centre[ids[i]]):
			a = i
	var low := float(centre[ids[a]])
	var high := float(centre[ids[a + 1]])
	var t := clampf((value - low) / (high - low), -0.6, 1.4)
	return lerpf(float(levels[ids[a]][key]), float(levels[ids[a + 1]][key]), t)


## The numbers AiPilot flies by just now, from the traits and morale.
func level() -> Dictionary:
	var steady := 1.0 - 0.15 * morale
	return {
		"aim_error_deg": maxf(0.3, level_value("aim_error_deg", trait_value("aim")) * steady),
		"lead": clampf(level_value("lead", trait_value("aim")), 0.0, 1.0),
		"aim_rate_deg": maxf(35.0, level_value("aim_rate_deg", trait_value("reactions"))),
		"reaction": maxf(0.1, level_value("reaction", trait_value("reactions")) * steady),
		"fire_range": clampf(level_value("fire_range", trait_value("smarts")), 0.5, 1.0),
		"dodge": clampf(level_value("dodge", trait_value("smarts")), 0.1, 1.0),
	}


func _init(pilot_name: String = "", given: Dictionary = {}, style_id: String = "") -> void:
	_rng.randomize()
	name = pilot_name
	traits = given.duplicate()
	if not style_info(style_id).is_empty():
		style = style_id


func trait_value(id: String) -> float:
	return float(traits.get(id, DEFAULT_TRAIT))


## A trait as 0 to 1.
func part(id: String) -> float:
	return clampf(trait_value(id) / 100.0, 0.0, 1.0)


func _between(key: String, trait_id: String) -> float:
	var ends: Array = table()["senses"][key]
	return lerpf(float(ends[0]), float(ends[1]), part(trait_id))


func info() -> Dictionary:
	return style_info(style)


func alive() -> bool:
	return mech != null and is_instance_valid(mech) and not mech.is_dead()


# ---------------------------------------------------------------- what it knows

## A fresh mech (a new round, or back from being destroyed): what it knew is out of date.
func on_spawn(fresh: Mech = null) -> void:
	if fresh != null:
		mech = fresh
	known.clear()
	_noticing.clear()
	plan = {}
	mate = null
	_search = Vector3.INF
	_searches = 0
	_home = Vector3.INF
	_health = 1.0
	_hit_at = -99.0
	_said.clear()
	_decide_left = _rng.randf_range(0.5, 2.0)
	_heard_id = int(Sfx.events[-1]["id"]) if not Sfx.events.is_empty() else 0


## Looks and listens. `enemies` is only used to test what can be seen and heard, and to know who is
## out of the fight (everyone sees that on the kill feed).
func sense(me: Mech, enemies: Array[Mech], delta: float) -> void:
	mech = me
	clock += delta
	if _home == Vector3.INF:
		_home = me.global_position
		_health = me.damage.total_ratio()
	for enemy: Variant in known.keys():
		if not is_instance_valid(enemy) or not enemies.has(enemy):
			known.erase(enemy)
	_feel(me, enemies)
	_look_left -= delta
	if _look_left > 0.0:
		return
	_look_left = LOOK_EVERY
	_listen(me, enemies)
	for enemy in enemies:
		if not sees(me, enemy, is_tracking(enemy)):
			_noticing[enemy] = maxf(0.0, float(_noticing.get(enemy, 0.0)) - LOOK_EVERY)
			continue
		if not is_tracking(enemy):
			# It takes a moment to notice something, longer the further off it is.
			var far := clampf(me.global_position.distance_to(enemy.global_position) / _between("sight_range", "awareness"), 0.1, 1.0)
			_noticing[enemy] = float(_noticing.get(enemy, 0.0)) + LOOK_EVERY
			if float(_noticing[enemy]) < _between("notice_time", "awareness") * (0.4 + far):
				continue
		var news := not known.has(enemy) or clock - float(known[enemy]["at"]) > 8.0 or not ["seen", "told"].has(known[enemy]["how"])
		known[enemy] = {"pos": enemy.global_position, "vel": enemy.velocity, "at": clock, "how": "seen", "by": name}
		_call_out(enemy, news)


## Watching an enemy: seen now, or so lately that it would be picked out again at once.
func is_tracking(enemy: Mech) -> bool:
	return known.has(enemy) and known[enemy]["how"] == "seen" and clock - float(known[enemy]["at"]) < KEEP_TRACK


## Whether this pilot could see an enemy from here: close enough, in front of its guns (or anywhere
## near, if it is right on top of it), with no ground or smoke in the way.
func sees(me: Mech, enemy: Mech, watched: bool = false) -> bool:
	var eye := me.aim_origin()
	var point := Targeting.target_point(enemy)
	var offset := point - eye
	var distance := offset.length()
	if distance > _between("sight_range", "awareness"):
		return false
	if distance > float(table()["senses"]["close_range"]):
		var view := deg_to_rad(_between("view_deg", "awareness") * (1.4 if watched else 1.0)) * 0.5
		if me.aim_direction().angle_to(offset) > view:
			return false
	if Countermeasures.smoke_blocks(eye, point):
		return false
	var query := PhysicsRayQueryParameters3D.create(eye, point, Mech.LAYER_WORLD)
	return me.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Sounds the other team makes, as far as a player's radar would show them. They only give a rough
## idea of where.
func _listen(me: Mech, enemies: Array[Mech]) -> void:
	var ears := _between("hearing", "awareness")
	for event: Dictionary in Sfx.events:
		if int(event["id"]) <= _heard_id:
			continue
		_heard_id = int(event["id"])
		if int(event["team"]) < 0 or int(event["team"]) == me.team:
			continue
		var at: Vector3 = event["pos"]
		var distance := me.global_position.distance_to(at)
		if distance > float(event["range"]) * ears:
			continue
		var who := _closest(enemies, at)
		if who == null or who.team != int(event["team"]):
			continue
		if known.has(who) and known[who]["how"] != "heard" and clock - float(known[who]["at"]) < 2.5:
			continue
		var news := not known.has(who) or clock - float(known[who]["at"]) > 10.0
		known[who] = {"pos": _roughly(at, distance * 0.12), "vel": Vector3.ZERO, "at": clock, "how": "heard", "by": name}
		if news:
			_speak("heard", {"mech": who, "pos": known[who]["pos"]}, 12.0)


## Being shot gives away roughly where the shooter is.
func _feel(me: Mech, enemies: Array[Mech]) -> void:
	var health := me.damage.total_ratio()
	if health < _health - 0.004:
		_hit_at = clock
		var by := me.last_attacker
		if by != null and is_instance_valid(by) and enemies.has(by) and not is_tracking(by):
			known[by] = {"pos": _roughly(by.global_position, me.global_position.distance_to(by.global_position) * 0.08), "vel": Vector3.ZERO, "at": clock, "how": "hit", "by": name}
			_speak("hit", {"mech": by, "pos": known[by]["pos"]}, 9.0)
		if health < 0.4 and _health >= 0.4:
			_speak("hurt", {"pos": me.global_position, "help": true}, 20.0)
	_health = health


func _roughly(at: Vector3, error: float) -> Vector3:
	var angle := _rng.randf() * TAU
	return at + Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf() * error


static func _closest(mechs: Array[Mech], at: Vector3) -> Mech:
	var best: Mech
	var gap := INF
	for other in mechs:
		var d := other.global_position.distance_to(at)
		if d < gap:
			gap = d
			best = other
	return best


## A teammate's report over the radio: as good as it was when they said it (`age` seconds ago).
func told(enemy: Mech, pos: Vector3, vel: Vector3, age: float, by: String) -> void:
	if not is_instance_valid(enemy) or enemy.is_dead() or in_sight(enemy):
		return
	if known.has(enemy) and known[enemy]["how"] != "heard" and clock - float(known[enemy]["at"]) < age:
		return
	known[enemy] = {"pos": pos, "vel": vel, "at": clock - age, "how": "told", "by": by}


## Whether it can see this enemy at this moment.
func in_sight(enemy: Mech) -> bool:
	return known.has(enemy) and known[enemy]["how"] == "seen" and clock - float(known[enemy]["at"]) <= FRESH


## Where it thinks an enemy is: the truth while it can see it, otherwise where it was last, carried
## on a moment the way it was going. INF if it has no idea.
func where(enemy: Mech) -> Vector3:
	if in_sight(enemy):
		return enemy.global_position
	if not known.has(enemy):
		return Vector3.INF
	var memory: Dictionary = known[enemy]
	var vel: Vector3 = memory["vel"]
	return (memory["pos"] as Vector3) + Vector3(vel.x, 0.0, vel.z) * minf(1.2, clock - float(memory["at"]))


## The enemy to go for, or null when it knows of none worth chasing: the nearest, with more weight
## for one it can see, one that is nearly done for, and one a teammate is already fighting.
func pick_target(from: Vector3) -> Mech:
	var best: Mech
	var best_score := INF
	var memory := _between("memory", "smarts")
	for enemy: Mech in known:
		var age := clock - float(known[enemy]["at"])
		if age > memory:
			continue
		var score := from.distance_to(where(enemy)) + age * 8.0
		if in_sight(enemy):
			score -= 70.0 + (1.0 - enemy.damage.total_ratio()) * 80.0 * part("smarts")
		if comms != null:
			score -= float(comms.fighting(enemy, self)) * 45.0 * part("teamwork")
		if score < best_score:
			best_score = score
			best = enemy
	return best


# ---------------------------------------------------------------- what it does about it

## Decides now and then what to do about `target` (null when it has none): take cover, go round the
## side, or just fight. Going to help a teammate starts with a call on the radio (asked_for_help).
## The pilot asks `goal` where to go.
func decide(me: Mech, target: Mech, delta: float, pilot: AiPilot) -> void:
	if not plan.is_empty():
		plan["left"] = float(plan["left"]) - delta
		if plan["do"] == "help" and (mate == null or not mate.alive()):
			plan = {}
		elif plan["do"] == "help":
			plan["spot"] = mate.mech.global_position
		if not plan.is_empty() and float(plan["left"]) <= 0.0:
			plan = {}
	_decide_left -= delta
	if _decide_left > 0.0 or me.is_flying():
		return
	_decide_left = lerpf(3.2, 1.2, part("smarts")) * _rng.randf_range(0.8, 1.2)
	if target == null or not plan.is_empty():
		return
	var threat := where(target)
	if threat == Vector3.INF:
		return
	var type := info()
	# How worn it lets itself get before it looks for cover: less with nerve and when on a roll.
	var limit := float(type.get("retreat", 0.35)) * (1.35 - 0.7 * part("nerve")) - 0.12 * morale
	var shot_at := clock - _hit_at < 2.0
	var wants := 0.0
	if me.damage.total_ratio() < limit:
		wants += 0.6
	if shot_at:
		wants += 0.25
	if pilot.is_reloading(me):
		wants += 0.35
	wants *= lerpf(0.4, 1.3, float(type.get("cover", 0.3))) * lerpf(0.5, 1.15, part("smarts"))
	if _rng.randf() < wants:
		var spot := pilot.cover_from(me, threat)
		if spot != Vector3.INF:
			plan = {"do": "cover", "spot": spot, "left": _rng.randf_range(3.5, 6.5)}
			_speak("cover", {}, 18.0)
			return
	var distance := AiPilot._across(me.global_position, threat)
	if distance > 35.0 and distance < 220.0 and _rng.randf() < float(type.get("flank", 0.0)) * lerpf(0.3, 0.7, part("smarts")) * (0.5 if shot_at else 1.0):
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		plan = {"do": "flank", "spot": _beside(me, threat, side), "left": 12.0}
		_speak("flank", {"mech": target}, 20.0)


## Out to the side of where the enemy seems to be, square to the way there.
func _beside(me: Mech, threat: Vector3, side: float) -> Vector3:
	var line := threat - me.global_position
	line.y = 0.0
	line = line.normalized() if line.length() > 1.0 else Vector3.FORWARD
	return threat + Vector3(-line.z, 0.0, line.x) * side * AiPilot.FLANK_WIDTH


## Where the plan takes it, or INF when it's free to fight where it stands.
func goal(me: Mech) -> Vector3:
	if plan.is_empty():
		return Vector3.INF
	var near: float = {"cover": 5.0, "flank": 16.0}.get(plan["do"], 28.0)
	if me.is_flying():
		near += AiPilot.FLYER_SLACK
	if AiPilot._across(me.global_position, plan["spot"]) < near:
		if plan["do"] != "cover":
			plan = {}
		return Vector3.INF  # behind cover it stays put (see `sheltering`)
	return plan["spot"]


## Standing behind cover, waiting for a better moment.
func sheltering(me: Mech) -> bool:
	return not plan.is_empty() and plan["do"] == "cover" and AiPilot._across(me.global_position, plan["spot"]) < 5.0


## How far off it likes to fight, as a share of what suits its guns.
func range_mult() -> float:
	return float(info().get("range", 1.0)) * (1.0 - 0.2 * morale * part("nerve"))


## A call for help from a teammate. Answers by going, if it's that sort of pilot.
func asked_for_help(who: PilotMind) -> bool:
	if not alive() or not who.alive() or AiPilot._across(mech.global_position, who.mech.global_position) < 30.0:
		return false
	if _rng.randf() > part("teamwork") * (0.6 + 0.6 * float(info().get("stick", 0.0))):
		return false
	mate = who
	plan = {"do": "help", "spot": who.mech.global_position, "left": 14.0}
	return true


## A person on the team calls for help. `must`: it's the nearest, so it goes whatever its nature.
func called_to(who: String, where_from: Mech, must: bool) -> bool:
	var caller := PilotMind.new(who)
	caller.mech = where_from
	if not must:
		return asked_for_help(caller)
	mate = caller
	plan = {"do": "help", "spot": where_from.global_position, "left": 14.0}
	return true


## Where to look when it doesn't know where anyone is: the last place it knew of, then wherever
## suits its style. `half` is half the size of the map (x, z).
func search_point(me: Mech, half: Vector2, delta: float) -> Vector3:
	var slack := AiPilot.FLYER_SLACK if me.is_flying() else 0.0
	_search_left -= delta
	# Somebody's last known spot, if it isn't too old a story.
	var lead: Mech
	for enemy: Mech in known:
		if lead == null or float(known[enemy]["at"]) > float(known[lead]["at"]):
			lead = enemy
	if lead != null:
		var spot: Vector3 = known[lead]["pos"]
		if AiPilot._across(me.global_position, spot) > 20.0 + slack and clock - float(known[lead]["at"]) < 45.0:
			return spot
		_speak("clear", {"pos": spot}, 14.0)
		known.erase(lead)
	if str(info().get("search", "")) == "stick" and comms != null:
		# A wingman goes where a teammate goes (unless that one is following it).
		var friend := comms.leading_mate(self)
		if friend != null:
			return friend.mech.global_position + (me.global_position - friend.mech.global_position).limit_length(14.0)
	if _search == Vector3.INF or _search_left <= 0.0 or AiPilot._across(me.global_position, _search) < 20.0 + slack:
		_search = _next_search(half)
		_search_left = 28.0
	return _search


## The first places to look are toward where the other team must have started, across the map; each
## style goes its own way. After that, anywhere not too near the edge.
func _next_search(half: Vector2) -> Vector3:
	_searches += 1
	var reach := half * 0.62
	var home := Vector2(_home.x, _home.z)
	var side := Vector2(-home.y, home.x).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0) if home.length() > 1.0 else Vector2.RIGHT
	var spot := Vector2(_rng.randf_range(-reach.x, reach.x), _rng.randf_range(-reach.y, reach.y))
	if _searches <= 2:
		var first := _searches == 1
		match str(info().get("search", "")):
			"rush":
				spot = -home * (0.2 if first else 0.85)
			"hold":
				spot = home * (0.45 if first else 0.0)
			"wide":
				spot = side * maxf(home.length(), 60.0) * 0.8 - home * (0.0 if first else 0.7)
			"roam":
				spot = side * maxf(home.length(), 60.0) * 0.4 - home * (0.1 if first else 0.8)
			_:
				spot = -home * (0.1 if first else 0.6)
		spot += Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-14.0, 14.0))
	spot = spot.clamp(-reach, reach)
	return Vector3(spot.x, 0.0, spot.y)


# ---------------------------------------------------------------- how it's going

func on_round_start(number: int) -> void:
	if number > 1 and rounds_lost >= 2 and _rng.randf() < part("smarts") * 1.2:
		# What it's doing isn't working.
		var other := str(table()["adapt"].get(style, style))
		if other != style and not style_info(other).is_empty():
			style = other
			rounds_lost = 0
			_speak("adapt", {}, 0.0)
			return
	_speak("start", {}, 0.0)


func on_round_over(won: bool) -> void:
	rounds_lost = 0 if won else rounds_lost + 1
	_cheer(0.25 if won else -0.25)
	_speak("won" if won else "lost_round", {}, 0.0)


func on_kill(enemy: Mech) -> void:
	_cheer(0.2)
	_speak("kill", {"mech": enemy}, 0.0)


func on_death() -> void:
	_cheer(-0.15)


func on_mate_down(who: String, alone: bool) -> void:
	_cheer(-0.1)
	_speak("last" if alone else "mate_down", {"mate": who}, 0.0)


## Nerve keeps the lows from going too low.
func _cheer(amount: float) -> void:
	if amount < 0.0:
		amount *= 1.4 - part("nerve")
	morale = clampf(morale + amount, -1.0, 1.0)


# ---------------------------------------------------------------- the radio

## Tells the team about an enemy in sight: a new one at once, and one it is still watching now and
## then, so their picture doesn't go stale.
func _call_out(enemy: Mech, news: bool) -> void:
	var about := {"mech": enemy, "pos": enemy.global_position, "vel": enemy.velocity}
	if news:
		_speak("contact", about, 6.0, enemy)
	elif comms != null and comms.age_of(enemy) > lerpf(14.0, 6.0, part("teamwork")):
		_speak("moving" if Vector2(enemy.velocity.x, enemy.velocity.z).length() > 5.0 else "contact", about, 6.0, enemy)


## Says something to the team, at most once in `every` seconds for each kind (and subject). Pilots
## with little teamwork keep more to themselves.
func _speak(kind: String, about: Dictionary, every: float, subject: Mech = null) -> void:
	if comms == null:
		return
	var key := kind if subject == null else "%s %d" % [kind, subject.get_instance_id()]
	if clock - float(_said.get(key, -999.0)) < every:
		return
	_said[key] = clock
	var talkative := 0.35 + 0.65 * part("teamwork") + (0.3 if style == "scout" and subject != null else 0.0)
	if _rng.randf() <= talkative:
		comms.say(self, kind, about)
