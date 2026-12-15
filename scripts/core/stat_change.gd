class_name StatChange
extends RefCounted
## A change to one of a weapon's numbers, as gun parts and makers write them (data/guns.json):
## {"stat": "magazine", "add": 10}, {"stat": "reload_time", "mult": 0.8} or {"stat": "pellets",
## "set": 1}. A stat inside a block is written with a dot ("projectile.speed", "guidance.lock_time").

## Stats that are whole numbers.
const WHOLE: Array[String] = ["magazine", "ammo", "pellets"]


static func apply(def: Dictionary, change: Dictionary) -> void:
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
static func value(def: Dictionary, stat: String) -> float:
	if "." in stat:
		var block: Variant = def.get(stat.get_slice(".", 0))
		return float(block.get(stat.get_slice(".", 1), 0.0)) if block is Dictionary else 0.0
	return float(def.get(stat, 0.0))
