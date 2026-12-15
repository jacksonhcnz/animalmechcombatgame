class_name PartUpgrades
extends RefCounted
## Story mode's part upgrades: five tracks (armour, actuators, servos, reactor, fire control), each
## with a few levels bought in the garage. The tracks are set out in data/career.json
## ("part_upgrades"); a mech's levels ({"armour": 2, ...}) change its stats when it's built
## (Mech.setup), on top of its loadout. Online, pilots buy the same levels with scrap (LockerStore),
## and they count for less there (online()).

## The stat multipliers a track can change, and what each does to the mech's data:
## armor_mult (base armour: every hit does less damage), speed_mult (walk, sprint, jump, climb
## and flying speed), turn_mult (turn rate), aim_mult (how fast a computer pilot swings its aim),
## energy_mult (a flyer's boost tank), recharge_mult (how fast jumps and boost come back),
## spread_mult (gun spread) and lock_mult (lock-on time).
const STATS: Array[String] = ["armor_mult", "speed_mult", "turn_mult", "aim_mult", "energy_mult", "recharge_mult", "spread_mult", "lock_mult"]


static func table() -> Dictionary:
	return Career.table().get("part_upgrades", {})


static func tracks() -> Array:
	return table().get("tracks", [])


static func track(id: String) -> Dictionary:
	for entry: Dictionary in tracks():
		if entry["id"] == id:
			return entry
	return {}


static func max_level(id: String) -> int:
	return (track(id).get("levels", []) as Array).size()


## The multipliers a set of levels gives: each track adds its per_level change once per level.
static func mults(levels: Dictionary) -> Dictionary:
	var result := {}
	for key in STATS:
		result[key] = 1.0
	for entry: Dictionary in tracks():
		var level := clampi(int(levels.get(entry["id"], 0)), 0, max_level(entry["id"]))
		for key: String in entry.get("per_level", {}):
			result[key] = float(result.get(key, 1.0)) + float(entry["per_level"][key]) * level
	# A team's mechanic tuning comes as {"tuning": {stat: change}} alongside the levels.
	var tuning: Variant = levels.get("tuning", {})
	if tuning is Dictionary:
		for key: String in tuning:
			if result.has(key):
				result[key] = float(result[key]) + float(tuning[key])
	for key in result:
		result[key] = maxf(0.1, float(result[key]))
	return result


## Online levels as the server builds a mech with them: each track's change times its level, times
## the online strength (guns.json online.mech_upgrades), as tuning.
static func online(levels: Dictionary) -> Dictionary:
	var strength := float(Guns.table()["online"]["mech_upgrades"]["strength"])
	var tuning := {}
	for entry: Dictionary in tracks():
		var level := clampi(int(levels.get(entry["id"], 0)), 0, max_level(entry["id"]))
		for key: String in entry.get("per_level", {}):
			tuning[key] = float(tuning.get(key, 0.0)) + float(entry["per_level"][key]) * level * strength
	return {} if tuning.is_empty() or level_total(levels) == 0 else {"tuning": tuning}


static func level_total(levels: Dictionary) -> int:
	var total := 0
	for entry: Dictionary in tracks():
		total += clampi(int(levels.get(entry["id"], 0)), 0, max_level(entry["id"]))
	return total


## A mech's data with its upgrade levels applied (a copy; with no levels, the same data back).
static func apply(def: Dictionary, levels: Dictionary) -> Dictionary:
	if levels.is_empty():
		return def
	var m := mults(levels)
	var result := def.duplicate(true)
	var base: Dictionary = result["base"]
	base["armor"] = float(base.get("armor", 1.0)) * m["armor_mult"]
	base["turn_rate"] = float(base.get("turn_rate", 1.0)) * m["turn_mult"]
	for key in ["speed", "jump_speed", "climb_speed"]:
		if base.has(key):
			base[key] = float(base[key]) * m["speed_mult"]
	if base.has("jump_cooldown"):
		base["jump_cooldown"] = float(base["jump_cooldown"]) / m["recharge_mult"]
	result["aim_mult"] = m["aim_mult"]
	result["energy_mult"] = m["energy_mult"]
	result["recharge_mult"] = m["recharge_mult"]
	result["spread_mult"] = m["spread_mult"]
	result["lock_mult"] = m["lock_mult"]
	result["part_upgrades"] = levels.duplicate()
	return result


## Every track at one level (capped at each track's top), as computer teams get by league.
static func all_at(level: int) -> Dictionary:
	var levels := {}
	if level <= 0:
		return levels
	for entry: Dictionary in tracks():
		levels[entry["id"]] = mini(level, max_level(entry["id"]))
	return levels


## The level every track of a league's computer teams (and your teammates) has.
static func league_level(league_id: String) -> int:
	return int(table().get("league_levels", {}).get(league_id, 0))


## One line on what a track's level does, e.g. "+16% armour" ("Stock" at level 0).
static func describe(id: String, level: int, strength: float = 1.0) -> String:
	var entry := track(id)
	if level <= 0:
		return "Stock"
	var bits: Array[String] = []
	var names := {"armor_mult": "armour", "speed_mult": "speed", "turn_mult": "turning", "aim_mult": "aim speed",
			"energy_mult": "boost", "recharge_mult": "recharge", "spread_mult": "spread", "lock_mult": "lock-on time"}
	for key: String in entry.get("per_level", {}):
		var change := roundi(float(entry["per_level"][key]) * level * strength * 100.0)
		bits.append("%s%d%% %s" % ["+" if change > 0 else "", change, names.get(key, key)])
	return ", ".join(bits)


static func validate(leagues: Array, shop_leagues: Dictionary) -> Array[String]:
	var p: Array[String] = []
	var t := table()
	if t.is_empty():
		return ["career.json: part_upgrades is missing"]
	var seen := {}
	for entry: Dictionary in tracks():
		var id := str(entry.get("id", ""))
		if id == "" or seen.has(id):
			p.append("career.json: part_upgrades track ids must be set and different ('%s')" % id)
		seen[id] = true
		var levels: Array = entry.get("levels", [])
		if levels.is_empty():
			p.append("career.json: part_upgrades track %s has no levels" % id)
		var last_rank := -1
		for level: Dictionary in levels:
			if int(level.get("price", 0)) <= 0:
				p.append("career.json: part_upgrades track %s needs a price for every level" % id)
			if not shop_leagues.has(str(level.get("league", ""))):
				p.append("career.json: part_upgrades track %s has unknown league '%s'" % [id, level.get("league", "")])
			var rank := shop_leagues.keys().find(str(level.get("league", "")))
			if rank < last_rank:
				p.append("career.json: part_upgrades track %s's levels must unlock in league order" % id)
			last_rank = rank
		var per: Dictionary = entry.get("per_level", {})
		if per.is_empty():
			p.append("career.json: part_upgrades track %s changes nothing" % id)
		for key: String in per:
			if not STATS.has(key):
				p.append("career.json: part_upgrades track %s has unknown stat '%s'" % [id, key])
			elif 1.0 + float(per[key]) * levels.size() < 0.2:
				p.append("career.json: part_upgrades track %s takes %s too low at its top level" % [id, key])
	for entry: Dictionary in leagues:
		if not (t.get("league_levels", {}) as Dictionary).has(str(entry.get("id", ""))):
			p.append("career.json: part_upgrades.league_levels has no level for league %s" % entry.get("id", "?"))
	return p
