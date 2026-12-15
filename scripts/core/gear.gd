class_name Gear
extends RefCounted
## Found equipment and perks (data/gear.json): a standard item (Flares, Sprinter...) with tweaks
## rolled into it, found and kept just like generated guns (Guns) in story mode and online loot. A
## piece is kept as a record beside the guns, in the same lists:
##   {"uid", "type" ("equipment" or "perk"), "base" (the item's id), "maker", "rarity", "level",
##    "tweaks": {stat path: amount added}, "element": "", "parts": {}, "fixed": "", ["online": true]}
## In a loadout the slot names the base item, and `guns` names the piece by its uid (as for guns).
## Guns' record functions (valid, gun_name, summary, details, price...) pass gear on to this class.

const PATH := "res://data/gear.json"
const SLOTS: Array[String] = ["equipment", "perk"]


static func table() -> Dictionary:
	return GameData.read_json(PATH)


static func is_gear(record: Variant) -> bool:
	return record is Dictionary and record.has("base")


## The standard item a piece is built on, from data/equipment or data/perks.
static func item(base: String) -> Dictionary:
	var e := GameData.get_entry("equipment", base)
	return e if not e.is_empty() else GameData.get_entry("perks", base)


static func slot_of(base: String) -> String:
	return "equipment" if not GameData.get_entry("equipment", base).is_empty() else ("perk" if not GameData.get_entry("perks", base).is_empty() else "")


## The items that can be found, for a slot ("" for both).
static func bases(slot: String = "") -> Array[String]:
	var out: Array[String] = []
	for id: String in table().get("items", {}):
		if slot == "" or slot_of(id) == slot:
			out.append(id)
	return out


static func _stat(base: String, path: String) -> Dictionary:
	for s: Dictionary in table()["items"].get(base, {}).get("stats", []):
		if s["path"] == path:
			return s
	return {}


## How big a tweak can ever be (for checking saved and sent records).
static func _most(s: Dictionary) -> float:
	var t := table()
	var top := 0.0
	for r: Dictionary in t["rarities"].values():
		top = maxf(top, float(r["count"]) * float(r["strength"]))
	return absf(float(s["step"])) * top * (1.0 + float(t["per_level"]) * 19.0) + 1.0


static func valid(record: Variant) -> bool:
	if not is_gear(record) or not record.get("tweaks") is Dictionary:
		return false
	var base := str(record["base"])
	if not table()["items"].has(base) or slot_of(base) != str(record.get("type", "")):
		return false
	if Guns.rarity(str(record.get("rarity", ""))).is_empty() or Guns.maker(str(record.get("maker", ""))).is_empty():
		return false
	for path: Variant in record["tweaks"]:
		var s := _stat(base, str(path))
		var amount: Variant = record["tweaks"][path]
		if s.is_empty() or not (amount is float or amount is int) or absf(float(amount)) > _most(s):
			return false
	return true


# ------------------------------------------------------------------ rolling

## A find after a match or in a shop: a gun, a piece of equipment or a perk, by `finds`.
static func roll_find(league_id: String, rng: RandomNumberGenerator, floor_id: String = "") -> Dictionary:
	var finds: Dictionary = table()["finds"]
	var at := rng.randf() * (float(finds["gun"]) + float(finds["equipment"]) + float(finds["perk"]))
	if at < float(finds["gun"]):
		return Guns.roll(league_id, rng, floor_id)
	return roll(league_id, rng, floor_id, "equipment" if at < float(finds["gun"]) + float(finds["equipment"]) else "perk")


## A random piece of equipment or perk from a league, or online loot ("online"). `slot` and `only`
## (base ids) narrow what it can be.
static func roll(league_id: String, rng: RandomNumberGenerator, floor_id: String = "", slot: String = "", only: Array = []) -> Dictionary:
	var choices := bases(slot).filter(func(id: String) -> bool: return only.is_empty() or only.has(id))
	if choices.is_empty():
		choices = bases(slot)
	var base := str(choices[rng.randi() % choices.size()])
	var grade := Guns.roll_rarity(league_id, rng, floor_id)
	var levels: Array = Guns._odds(league_id)["levels"]
	var level := rng.randi_range(int(levels[0]), int(levels[1]))
	var online := league_id == "online"
	var rarity: Dictionary = table()["rarities"][grade]
	var strength := float(rarity["strength"]) * (float(table()["online_strength"]) if online else 1.0 + float(table()["per_level"]) * (level - 1))
	var stats: Array = table()["items"][base]["stats"]
	var tweaks := {}
	for i in int(rarity["count"]):
		var s: Dictionary = stats[rng.randi() % stats.size()]
		tweaks[s["path"]] = float(tweaks.get(s["path"], 0.0)) + float(s["step"]) * strength
	for path: String in tweaks:
		if str(_stat(base, path).get("show", "")) == "whole":
			var whole := roundi(float(tweaks[path]))
			tweaks[path] = whole if whole != 0 else int(signf(float(tweaks[path])))
		else:
			tweaks[path] = snappedf(float(tweaks[path]), 0.001)
	var maker: Dictionary = (Guns.table()["makers"] as Array)[rng.randi() % (Guns.table()["makers"] as Array).size()]
	var made := {"uid": "%08x%08x" % [rng.randi(), rng.randi()], "type": slot_of(base), "base": base, "maker": str(maker["id"]),
		"rarity": grade, "level": 1 if online else level, "tweaks": tweaks, "element": "", "parts": {}, "fixed": ""}
	if online:
		made["online"] = true
	return made


## Computer pilots' found equipment and perks: {slot: record}, each with chance `chance`.
static func for_bot(loadout: Dictionary, league_id: String, rng: RandomNumberGenerator, chance: float) -> Dictionary:
	var out := {}
	for slot in SLOTS:
		var base := str(loadout.get(slot, "none"))
		if table()["items"].has(base) and rng.randf() < chance:
			out[slot] = roll(league_id, rng, "", slot, [base])
	return out


# ------------------------------------------------------------------ what a piece is

## The item as the loadout reads it: the standard item with the tweaks added.
static func build(record: Dictionary) -> Dictionary:
	var made := item(str(record["base"])).duplicate(true)
	made["name"] = gear_name(record)
	for path: String in record["tweaks"]:
		var s := _stat(str(record["base"]), path)
		var head := path.get_slice(".", 0)
		var key := path.get_slice(".", 1)
		if not made.get(head) is Dictionary:
			made[head] = {}
		var was := float(made[head].get(key, 1.0 if head == "mods" else 0.0))
		var now := maxf(float(s.get("min", -INF)), was + float(record["tweaks"][path]))
		made[head][key] = roundi(now) if str(s.get("show", "")) == "whole" else now
	return made


## "Quick Flares", or the item's own name for a legendary.
static func gear_name(record: Dictionary) -> String:
	var entry: Dictionary = table()["items"].get(str(record["base"]), {})
	var base_name := str(item(str(record["base"])).get("name", record["base"]))
	if str(record["rarity"]) == "legendary" and entry.has("legendary"):
		return str(entry["legendary"])
	var best := ""
	var most := 0.0
	for path: String in record["tweaks"]:
		var s := _stat(str(record["base"]), path)
		var size := absf(float(record["tweaks"][path]) / maxf(0.001, absf(float(s.get("step", 1.0)))))
		if size > most:
			most = size
			best = str(s.get("prefix", ""))
	return ("%s %s" % [best, base_name]).strip_edges()


## "Level 3 Rare Equipment by Hornet Works: Flares"
static func summary(record: Dictionary) -> String:
	var kind := "Equipment" if record["type"] == "equipment" else "Perk"
	var base_name := str(item(str(record["base"])).get("name", record["base"]))
	var by := str(Guns.maker(str(record["maker"])).get("name", ""))
	if Guns.is_online(record):
		return "%s %s by %s: %s" % [Guns.rarity(str(record["rarity"]))["name"], kind, by, base_name]
	return "Level %d %s %s by %s: %s" % [int(record["level"]), Guns.rarity(str(record["rarity"]))["name"], kind, by, base_name]


## Each tweak against the standard item: "Charges 4 > 5".
static func details(record: Dictionary) -> Array[String]:
	var plain := item(str(record["base"]))
	var made := build(record)
	var lines: Array[String] = []
	lines.append(str(plain.get("description", "")).get_slice(". ", 0).trim_suffix(".") + ".")
	for path: String in record["tweaks"]:
		var s := _stat(str(record["base"]), path)
		var head := path.get_slice(".", 0)
		var key := path.get_slice(".", 1)
		var was := float(plain.get(head, {}).get(key, 1.0 if head == "mods" else 0.0))
		var now := float(made[head][key])
		lines.append("%s %s > %s" % [s.get("label", key), _show(was, s), _show(now, s)])
	return lines


static func _show(value: float, s: Dictionary) -> String:
	match str(s.get("show", "")):
		"percent":
			var p := roundi((value - 1.0) * 100.0)
			return "%+d%%" % p if p != 0 else "0%"
		"whole":
			return str(roundi(value))
	return Guns._short(value)


static func price(record: Dictionary) -> int:
	var p: Dictionary = Guns.table()["price"]
	return int(round(float(p["base"]) * float(table()["price_mult"]) * (1.0 + float(p["per_level"]) * (int(record["level"]) - 1)) * float(Guns.rarity(str(record["rarity"]))["price"]) / 10.0)) * 10


static func validate() -> Array[String]:
	var p: Array[String] = []
	var t := table()
	if t.is_empty():
		p.append("gear.json: missing")
		return p
	for id: String in t["items"]:
		if slot_of(id) == "":
			p.append("gear.json: '%s' is not equipment or a perk" % id)
		if (t["items"][id].get("stats", []) as Array).is_empty():
			p.append("gear.json: '%s' has no stats to tweak" % id)
	for id: String in t["rarities"]:
		if Guns.rarity(id).is_empty():
			p.append("gear.json: unknown rarity '%s'" % id)
	var rng := RandomNumberGenerator.new()
	for i in 200:
		var g := roll("online" if i % 2 == 0 else "championship", rng)
		if not valid(g):
			p.append("gear.json: a rolled %s is not valid" % g["base"])
			break
	return p
