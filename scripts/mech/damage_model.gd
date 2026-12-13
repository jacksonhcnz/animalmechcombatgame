class_name DamageModel
extends RefCounted
## Tracks the health of each part of one mech and what its damage does.
##
## Reads the active Ruleset, so each system can be switched off by a game mode:
## - location_damage off: all damage goes to one shared pool, no parts are lost.
## - joint_criticals off: hits on a joint count as ordinary damage to its parent part.
## - equipment_knockout off: weapons stay online whatever happens to their part.

signal part_disabled(part_id: String)
signal destroyed

var health: Dictionary = {}
var max_health: Dictionary = {}

var _parts: Dictionary = {}
var _mounts: Dictionary = {}
var _disabled: Dictionary = {}
## is_crippled answers, remembered until a part is disabled (it is asked about every tick).
var _crippled_cache: Dictionary = {}
var _rules: Ruleset
var _armor: float = 1.0
var _pool: float = 0.0
var _pool_max: float = 0.0
var _destroyed: bool = false
## Below 1 while a cryo hit slows the mech (Mech.chill).
var chill_mult: float = 1.0


func _init(mech_def: Dictionary, rules: Ruleset) -> void:
	_rules = rules
	_armor = maxf(0.01, float(mech_def.get("base", {}).get("armor", 1.0)))
	for part in mech_def.get("parts", []):
		_parts[part["id"]] = part
		# A part with "damage_to" is only a visible piece of another part (a forearm, a paw):
		# it has no health of its own, and hits on it count against that part.
		if part.has("damage_to"):
			continue
		var hp := float(part["health"]) * rules.durability_mult
		health[part["id"]] = hp
		max_health[part["id"]] = hp
		_pool_max += hp
	_pool = _pool_max
	for mount in mech_def.get("mounts", []):
		_mounts[mount["id"]] = mount["part"]


## Applies damage to a part. Returns what happened:
## { part, applied, disabled, destroyed }. "part" is the part that really took the damage.
func apply_damage(part_id: String, amount: float) -> Dictionary:
	part_id = resolve(part_id)
	var result := {"part": part_id, "applied": 0.0, "disabled": false, "destroyed": false}
	if _destroyed or amount <= 0.0 or not _parts.has(part_id):
		return result

	var dmg := amount / _armor

	if not _rules.location_damage:
		var before_pool := _pool
		_pool = maxf(0.0, _pool - dmg)
		result["applied"] = before_pool - _pool
		if _pool <= 0.0:
			_destroy()
			result["destroyed"] = true
		return result

	var target := part_id
	if _parts[target].get("joint", false) and not _rules.joint_criticals:
		target = _parts[target].get("parent", "torso")
	result["part"] = target

	# Damage a part has no health left to take (it was already destroyed, or this hit was more
	# than it had left) spills on up the body to its parent, and on to the torso, so no hit is
	# wasted. damage_spill sets how much of it carries on.
	var spill := clampf(_rules.damage_spill, 0.0, 1.0)
	var seen := {}
	while dmg > 0.0 and target != "" and not seen.has(target):
		seen[target] = true
		var before: float = health[target]
		health[target] = maxf(0.0, before - dmg)
		var taken: float = before - health[target]
		result["applied"] = float(result["applied"]) + taken
		dmg = (dmg - taken) * spill
		if before > 0.0 and health[target] <= 0.0:
			_disabled[target] = true
			_crippled_cache.clear()
			result["disabled"] = true
			part_disabled.emit(target)
			if _parts[target].get("fatal", false):
				_destroy()
				result["destroyed"] = true
				return result
		target = _spill_target(target)
	return result


## The part that takes damage spilling over from `part_id`: its parent (skipping visible pieces
## that have no health of their own), or the torso for a part with no parent. "" for the torso
## itself, or a fatal part (losing one already destroyed the mech).
func _spill_target(part_id: String) -> String:
	if _parts[part_id].get("fatal", false) and not _parts[part_id].has("parent"):
		return ""
	var next: String = _parts[part_id].get("parent", "torso")
	var hops := 0
	while _parts.has(next) and not health.has(next) and hops < 16:
		next = _parts[next].get("parent", "torso")
		hops += 1
	if not health.has(next) or next == part_id:
		return ""
	return next


## Destroys the mech outright (an ion cannon hit): every fatal part goes out at once.
func kill() -> Dictionary:
	var result := {"part": "", "applied": 0.0, "disabled": false, "destroyed": false}
	if _destroyed:
		return result
	for part_id in health:
		if _parts[part_id].get("fatal", false) and health[part_id] > 0.0:
			result["applied"] = float(result["applied"]) + float(health[part_id])
			health[part_id] = 0.0
			_disabled[part_id] = true
			_crippled_cache.clear()
			if result["part"] == "":
				result["part"] = part_id
			part_disabled.emit(part_id)
	_pool = 0.0
	_destroy()
	result["disabled"] = true
	result["destroyed"] = true
	return result


## How much damage it takes to put a part out in one hit (the sniper's "knockout" shot), or
## a negative number when a knockout does not apply and the shot should do its normal damage.
## A head is a knockout: the pilot is out. Torso and hindquarters are fatal parts too, but
## are too big for one shot, so they take ordinary damage. Any limb, joint or mount is put out.
func knockout_amount(part_id: String) -> float:
	part_id = resolve(part_id)
	if not _rules.location_damage or not _parts.has(part_id):
		return -1.0
	var part: Dictionary = _parts[part_id]
	if _parts[part_id].get("joint", false) and not _rules.joint_criticals:
		part_id = part.get("parent", "torso")
		part = _parts.get(part_id, part)
	if part.get("fatal", false) and part.get("kind", "") != "head":
		return -1.0
	return float(health.get(part_id, 0.0)) * _armor + 1.0


## The part that really owns a piece of the body: itself, or the part it stands in for.
func resolve(part_id: String) -> String:
	return _parts.get(part_id, {}).get("damage_to", part_id)


## True for a visible piece that has no health of its own (see "damage_to").
func is_cosmetic(part_id: String) -> bool:
	return _parts.get(part_id, {}).has("damage_to")


## The whole damage state as plain data, so a server can send it to a client.
func export_state() -> Dictionary:
	return {"health": health.duplicate(), "disabled": _disabled.keys(), "destroyed": _destroyed, "pool": _pool}


func import_state(state: Dictionary) -> void:
	for part_id in state.get("health", {}):
		if health.has(part_id):
			health[part_id] = float(state["health"][part_id])
	_disabled.clear()
	_crippled_cache.clear()
	for part_id in state.get("disabled", []):
		_disabled[part_id] = true
	_destroyed = bool(state.get("destroyed", false))
	_pool = float(state.get("pool", _pool))


## The armour rating damage is divided by (higher is tougher).
func armor() -> float:
	return _armor


func is_destroyed() -> bool:
	return _destroyed


## True if the part has no health left.
func is_part_disabled(part_id: String) -> bool:
	return _disabled.has(resolve(part_id))


## True if the part is disabled, one of its joints is, or a part it hangs from is. A crippled limb cannot
## use anything mounted on it.
func is_crippled(part_id: String) -> bool:
	part_id = resolve(part_id)
	if _crippled_cache.has(part_id):
		return _crippled_cache[part_id]
	var answer := _work_out_crippled(part_id)
	_crippled_cache[part_id] = answer
	return answer


func _work_out_crippled(part_id: String) -> bool:
	if _disabled.has(part_id):
		return true
	# A part hanging from a destroyed part (guns on a gimbal bar on a mast) goes down with it.
	var ancestor: String = _parts.get(part_id, {}).get("parent", "")
	var steps := 0
	while ancestor != "" and steps < _parts.size():
		if _disabled.has(ancestor):
			return true
		ancestor = _parts.get(ancestor, {}).get("parent", "")
		steps += 1
	for other_id in _parts:
		var other: Dictionary = _parts[other_id]
		if other.get("joint", false) and other.get("parent", "") == part_id and _disabled.has(other_id):
			return true
	return false


## Remaining health of a part from 0 to 1. With location damage off this is the shared pool.
func part_ratio(part_id: String) -> float:
	part_id = resolve(part_id)
	if not _rules.location_damage:
		return total_ratio()
	if not health.has(part_id):
		return 0.0
	return float(health[part_id]) / float(max_health[part_id])


## Overall remaining health from 0 to 1.
func total_ratio() -> float:
	if not _rules.location_damage:
		return _pool / _pool_max if _pool_max > 0.0 else 0.0
	var now := 0.0
	var full := 0.0
	for part_id in health:
		now += health[part_id]
		full += max_health[part_id]
	return now / full if full > 0.0 else 0.0


## True if the weapon on this mount can be used.
func mount_online(mount_id: String) -> bool:
	if _destroyed or not _mounts.has(mount_id):
		return false
	if not _rules.equipment_knockout:
		return true
	return not is_crippled(_mounts[mount_id])


func speed_mult() -> float:
	return _effect_product("speed_mult") * chill_mult


func turn_mult() -> float:
	return _effect_product("turn_mult")


## Below 0.5 a flying mech cannot hold its altitude.
func lift_mult() -> float:
	return _effect_product("lift_mult")


func _effect_product(key: String) -> float:
	var product := 1.0
	for part_id in _disabled:
		product *= float(_parts[part_id].get("on_disabled", {}).get(key, 1.0))
	return product


func _destroy() -> void:
	if _destroyed:
		return
	_destroyed = true
	destroyed.emit()
