class_name WeaponUpgrades
extends RefCounted
## Weapon XP and upgrades. A gun earns XP for kills and assists made with it (the server awards it,
## see NetSession); at the XP totals in data/xp.json "levels" it gains a level, and each level lets
## the pilot pick one of two upgrades from the weapon's "upgrades" list.
##
## A weapon's "upgrades" is a list with one entry per level; each entry is a pair of options
## {id, name, changes}. A change is {"stat": "magazine", "add": 10}, {"stat": "reload_time",
## "mult": 0.8} or {"stat": "pellets", "set": 1}; a stat inside a block is written with a dot
## ("projectile.speed", "guidance.lock_time", "charge.max_time").
##
## A pilot's picks for one weapon are a list, one number per level: 0 or 1 for the option taken,
## -1 for none yet. The server only lets picks through for levels the weapon has really reached.

const DATA := "res://data/xp.json"
const STATS: Array[String] = [
	"damage", "fire_interval", "spread_deg", "range", "magazine", "reload_time", "ammo", "pellets", "penetration",
	"projectile.speed", "projectile.splash_radius", "projectile.splash_damage", "projectile.proximity",
	"guidance.turn_deg", "guidance.lock_time", "guidance.lock_cone_deg", "guidance.lock_range",
	"charge.max_time", "charge.max_height",
]
## Stats that are whole numbers.
const WHOLE: Array[String] = ["magazine", "ammo", "pellets"]
## How each stat reads in the game, and whether a smaller number is the better one.
const LABELS := {
	"damage": "Damage", "fire_interval": "Time between shots", "spread_deg": "Spread", "range": "Range",
	"magazine": "Clip", "reload_time": "Reload", "ammo": "Ammo", "pellets": "Pellets", "penetration": "Armour piercing",
	"projectile.speed": "Shot speed", "projectile.splash_radius": "Blast radius", "projectile.splash_damage": "Blast damage",
	"projectile.proximity": "Proximity fuse", "guidance.turn_deg": "Turn rate", "guidance.lock_time": "Lock time",
	"guidance.lock_cone_deg": "Lock cone", "guidance.lock_range": "Lock range", "charge.max_time": "Charge time",
	"charge.max_height": "Burst height",
}


static func table() -> Dictionary:
	return GameData.read_json(DATA)


static func number(key: String, fallback: float) -> float:
	return float(table().get(key, fallback))


## The XP totals for levels 1, 2, 3...
static func thresholds() -> Array[int]:
	var out: Array[int] = []
	for n in table().get("levels", []):
		out.append(int(n))
	return out


static func max_level() -> int:
	return thresholds().size()


## The level a weapon with this much XP has reached (0 before the first).
static func level_for(xp: int) -> int:
	var level := 0
	for need in thresholds():
		if xp >= need:
			level += 1
	return level


## XP needed for the next level, or -1 at the top level.
static func next_threshold(xp: int) -> int:
	for need in thresholds():
		if xp < need:
			return need
	return -1


## Whether a weapon earns XP and has upgrades: every gun (melee strikes do not).
static func has_tree(weapon_id: String) -> bool:
	return not tree(weapon_id).is_empty()


## The weapon's upgrade levels: [[option, option], ...].
static func tree(weapon_id: String) -> Array:
	var list: Variant = GameData.get_entry("weapons", weapon_id).get("upgrades", [])
	return list if list is Array else []


## Weapons that have upgrades, in name order.
static func weapon_ids() -> Array[String]:
	var out: Array[String] = []
	for id in GameData.ids("weapons"):
		if has_tree(id) and not bool(GameData.get_entry("weapons", id).get("frame", false)):
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool:
		return str(GameData.get_entry("weapons", a).get("name", a)) < str(GameData.get_entry("weapons", b).get("name", b)))
	return out


## Picks cleaned up: one entry per level (0, 1 or -1), only for the first `level` levels.
static func clamp_picks(weapon_id: String, picks: Variant, level: int = 99) -> Array:
	var out: Array = []
	var levels := tree(weapon_id).size()
	for i in levels:
		var pick := -1
		if picks is Array and i < (picks as Array).size() and (picks[i] is int or picks[i] is float):
			pick = int(picks[i])
		if pick != 0 and pick != 1 or i >= level:
			pick = -1
		out.append(pick)
	return out


## The upgrades part of a loadout, cleaned: {weapon_id: picks} for weapons with upgrades.
static func clean(upgrades: Variant) -> Dictionary:
	var out := {}
	if upgrades is Dictionary:
		for id in upgrades:
			if has_tree(str(id)):
				var picks := clamp_picks(str(id), upgrades[id])
				if picks.has(0) or picks.has(1):
					out[str(id)] = picks
	return out


## The options taken: [{id, name, changes}, ...] in level order.
static func chosen(weapon_id: String, picks: Variant) -> Array:
	var out: Array = []
	var levels := tree(weapon_id)
	var clean_picks := clamp_picks(weapon_id, picks)
	for i in levels.size():
		if int(clean_picks[i]) >= 0 and levels[i] is Array and int(clean_picks[i]) < (levels[i] as Array).size():
			out.append(levels[i][int(clean_picks[i])])
	return out


## A copy of a weapon's data with the picked upgrades applied.
static func apply(weapon_def: Dictionary, picks: Variant) -> Dictionary:
	var result := weapon_def.duplicate(true)
	for option: Dictionary in chosen(str(weapon_def.get("id", "")), picks):
		for change: Dictionary in option.get("changes", []):
			_apply_change(result, change)
	return result


static func _apply_change(def: Dictionary, change: Dictionary) -> void:
	var stat := str(change.get("stat", ""))
	var holder := def
	var key := stat
	if "." in stat:
		var block := stat.get_slice(".", 0)
		key = stat.get_slice(".", 1)
		if not def.get(block) is Dictionary:
			return
		holder = def[block]
	var value := float(holder.get(key, 0.0))
	if change.has("set"):
		value = float(change["set"])
	elif change.has("add"):
		value += float(change["add"])
	elif change.has("mult"):
		value *= float(change["mult"])
	holder[key] = int(round(value)) if WHOLE.has(stat) else value


## The value of a stat in a weapon's data (0 if it has none).
static func stat_value(def: Dictionary, stat: String) -> float:
	if "." in stat:
		var block: Variant = def.get(stat.get_slice(".", 0))
		return float(block.get(stat.get_slice(".", 1), 0.0)) if block is Dictionary else 0.0
	return float(def.get(stat, 0.0))


## What an option does to a weapon, in words: "Clip 40 → 50, Reload 2.5 s → 2 s".
static func describe(weapon_id: String, option: Dictionary) -> String:
	var def := GameData.get_entry("weapons", weapon_id)
	var parts: Array[String] = []
	var after := def.duplicate(true)
	for change: Dictionary in option.get("changes", []):
		var stat := str(change.get("stat", ""))
		var before := stat_value(after, stat)
		_apply_change(after, change)
		parts.append("%s %s → %s" % [LABELS.get(stat, stat), _fmt(stat, before), _fmt(stat, stat_value(after, stat))])
	return ", ".join(parts)


static func _fmt(stat: String, value: float) -> String:
	var unit := ""
	if stat in ["reload_time", "fire_interval", "guidance.lock_time", "charge.max_time"]:
		unit = " s"
	elif stat in ["spread_deg", "guidance.lock_cone_deg"]:
		unit = "°"
	elif stat in ["range", "guidance.lock_range", "projectile.splash_radius", "projectile.proximity", "charge.max_height"]:
		unit = " m"
	elif stat == "guidance.turn_deg":
		unit = "°/s"
	elif stat == "projectile.speed":
		unit = " m/s"
	if WHOLE.has(stat):
		return "%d%s" % [int(round(value)), unit]
	var text := ("%.3f" % value).rstrip("0").rstrip(".")
	return text + unit


static func validate() -> Array[String]:
	var p: Array[String] = []
	var levels := thresholds()
	if levels.is_empty():
		p.append("xp.json: levels must list the XP for each level")
	for i in levels.size():
		if levels[i] <= 0 or (i > 0 and levels[i] <= levels[i - 1]):
			p.append("xp.json: levels must be positive and go up")
	for key in ["kill", "assist", "assist_window", "assist_share", "bot_mult"]:
		if not table().has(key) or float(table()[key]) < 0.0:
			p.append("xp.json: %s must be a number of 0 or more" % key)
	for id in GameData.ids("weapons"):
		var w := GameData.get_entry("weapons", id)
		var tag := "weapons/%s" % id
		if not w.has("upgrades"):
			if w.get("kind", "") == "ranged":
				p.append("%s: a gun needs an upgrades list (one pair of options per level)" % tag)
			continue
		var tree_list: Variant = w["upgrades"]
		if not tree_list is Array or (tree_list as Array).size() != levels.size():
			p.append("%s: upgrades needs %d levels" % [tag, levels.size()])
			continue
		for level in tree_list:
			if not level is Array or (level as Array).size() != 2:
				p.append("%s: every upgrade level is a pair of options" % tag)
				continue
			for option in level:
				if not option is Dictionary or str(option.get("id", "")) == "" or str(option.get("name", "")) == "" \
						or not option.get("changes") is Array or (option["changes"] as Array).is_empty():
					p.append("%s: an upgrade option needs an id, a name and changes" % tag)
					continue
				for change in option["changes"]:
					var stat := str(change.get("stat", "")) if change is Dictionary else ""
					if not STATS.has(stat):
						p.append("%s: upgrade %s changes an unknown stat '%s'" % [tag, option["id"], stat])
					elif not (change.has("add") or change.has("mult") or change.has("set")):
						p.append("%s: upgrade %s needs add, mult or set" % [tag, option["id"]])
					elif "." in stat and not w.get(stat.get_slice(".", 0)) is Dictionary:
						p.append("%s: upgrade %s changes %s, but the weapon has no %s block" % [tag, option["id"], stat, stat.get_slice(".", 0)])
	return p
