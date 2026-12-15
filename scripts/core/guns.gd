class_name Guns
extends RefCounted
## Story mode's generated guns (data/guns.json). A gun is type + maker + rarity + level + parts +
## element, and its name is a prefix (from its accessory, grip or barrel) and a title (from its
## barrel and maker, or its element). Legendaries and a few rare uniques have fixed names and parts.
##
## A gun is kept as a small record, and everything else is worked out from it:
##   {"uid", "type", "maker", "rarity", "level", "element" ("" for none),
##    "parts": {"body", "barrel", "grip", "sight", "stock", "accessory" ("" for none)},
##    "fixed" (the id of a fixed-name gun, or "")}
## Each type is built on a frame (its "base", a weapon file marked `frame`), which gives its model,
## sound and weight; a frame can't be carried as it is.
##
## `factory` in the data is a range of ready-made common guns with ids of their own. Everywhere a
## weapon id is used (loadouts online and in practice, the computer teams' guns, weapon XP) these are
## weapons like any other. In story mode a slot names the factory gun of the right type, and the
## generated gun itself goes on top of it.
##
## New weapon stats a built gun can have, read by WeaponState, Mech and Projectile:
##   burst       shots fired for each pull (finishes by itself)
##   steady      spread tightens while it keeps firing
##   semi        each press fires as soon as it can; holding fires slower
##   burn_dps, acid_time, acid_dps, chill_time   elements

const PATH := "res://data/guns.json"
const PARTS: Array[String] = ["body", "barrel", "grip", "sight", "stock", "accessory"]


static func table() -> Dictionary:
	return GameData.read_json(PATH)


static func _find(list: Array, id: String) -> Dictionary:
	for entry: Dictionary in list:
		if entry["id"] == id:
			return entry
	return {}


## A gun type; found equipment and perks (Gear) count as the types "equipment" and "perk".
static func type(id: String) -> Dictionary:
	if Gear.SLOTS.has(id):
		return {"id": id, "name": "Equipment" if id == "equipment" else "Perk"}
	return _find(table()["types"], id)


static func maker(id: String) -> Dictionary:
	return _find(table()["makers"], id)


static func rarity(id: String) -> Dictionary:
	return _find(table()["rarities"], id)


static func element(id: String) -> Dictionary:
	return _find(table()["elements"], id)


static func fixed(id: String) -> Dictionary:
	return _find(table()["fixed"], id)


static func rarity_rank(id: String) -> int:
	return (table()["rarities"] as Array).find(rarity(id))


static func rarity_color(record: Dictionary) -> Color:
	return Color.html(str(rarity(str(record["rarity"])).get("color", "#ffffff")))


## The barrels a type can have: lasers have their own, which set how they fire.
static func part_list(kind: String, type_id: String) -> Array:
	return table()["parts"]["laser_barrel" if kind == "barrel" and type_id == "laser" else kind]


static func part(record: Dictionary, kind: String) -> Dictionary:
	return _find(part_list(kind, str(record["type"])), str(record["parts"].get(kind, "")))


static func makes(maker_entry: Dictionary, type_id: String) -> bool:
	if type_id == "laser":
		return maker_entry.has("laser_word")
	if bool(maker_entry.get("element_titles", false)):
		return ["pistol", "smg", "sniper", "launcher", "homing"].has(type_id)
	return (maker_entry["titles"] as Dictionary).has(type_id)


static func makers_of(type_id: String) -> Array:
	return (table()["makers"] as Array).filter(func(e: Dictionary) -> bool: return makes(e, type_id))


static func base_of(record: Dictionary) -> String:
	return str(type(str(record.get("type", ""))).get("base", ""))


## --- Factory guns ---

static func factory(id: String) -> Dictionary:
	return _find(table().get("factory", []), id)


static func is_factory(id: String) -> bool:
	return not factory(id).is_empty()


static func factory_ids() -> Array[String]:
	var list: Array[String] = []
	for entry: Dictionary in table().get("factory", []):
		list.append(str(entry["id"]))
	return list


## The gun type of a weapon id ("" for blades, shields and the mechs' own claws).
static func type_of(weapon_id: String) -> String:
	return str(factory(weapon_id).get("type", ""))


## The weapon id that stands for a generated gun in a loadout: the first factory gun of its type.
static func carrier_of(record: Dictionary) -> String:
	if Gear.is_gear(record):
		return str(record["base"])
	for entry: Dictionary in table().get("factory", []):
		if entry["type"] == record.get("type", ""):
			return str(entry["id"])
	return ""


## What an old standard gun's id became (a loadout or XP saved before they went); other ids as they are.
static func current_id(id: String) -> String:
	if (GameData.test_entries.get("weapons", {}) as Dictionary).has(id):
		return id
	for entry: Dictionary in table().get("factory", []):
		if (entry.get("replaces", []) as Array).has(id):
			return str(entry["id"])
	return id


## Weapon XP or upgrade picks kept by weapon id, with the old guns' moved to the guns that replaced
## them (the most XP wins where two became one).
static func moved(by_id: Dictionary) -> Dictionary:
	var out := {}
	for id in by_id:
		var now := current_id(str(id))
		var value: Variant = by_id[id]
		if not out.has(now) or (value is float or value is int) and float(value) > float(out[now]):
			out[now] = value
	return out


static func factory_record(id: String) -> Dictionary:
	var entry := factory(id)
	return {"uid": id, "type": entry["type"], "maker": entry["maker"], "rarity": "common", "level": 1, "element": entry["element"], "parts": (entry["parts"] as Dictionary).duplicate(), "fixed": ""}


## A factory gun as weapon data, with its frame's upgrades (they earn weapon XP). An upgrade that
## adds rounds or the like adds in proportion to the gun; one for a part the gun doesn't have (a
## laser has no shot speed) gives a little damage instead.
static func factory_def(id: String) -> Dictionary:
	var record := factory_record(id)
	var made := build(record)
	var frame := GameData.get_entry("weapons", base_of(record))
	made["id"] = id
	made["description"] = factory(id)["description"]
	made.erase("frame")
	made["upgrades"] = _scaled_upgrades(made, frame)
	return made


## A frame's upgrades as they are for a gun built on it.
static func _scaled_upgrades(made: Dictionary, frame: Dictionary) -> Array:
	var tree: Array = (frame.get("upgrades", []) as Array).duplicate(true)
	for level: Array in tree:
		for option: Dictionary in level:
			for change: Dictionary in option["changes"]:
				var stat := str(change["stat"])
				if "." in stat and not made.get(stat.get_slice(".", 0)) is Dictionary:
					option["name"] = "Bright lens"
					option["id"] = "bright_lens"
					change.clear()
					change["stat"] = "damage"
					change["mult"] = 1.08
				elif change.has("add"):
					var scale := WeaponUpgrades.stat_value(made, stat) / maxf(0.001, WeaponUpgrades.stat_value(frame, stat))
					change["add"] = maxi(1, roundi(float(change["add"]) * scale)) if WeaponUpgrades.WHOLE.has(stat) else float(change["add"]) * scale
	return tree


## Whether everything a saved record names still exists.
static func valid(record: Variant) -> bool:
	if Gear.is_gear(record):
		return Gear.valid(record)
	if not record is Dictionary or not record.get("parts") is Dictionary:
		return false
	if type(str(record.get("type", ""))).is_empty() or maker(str(record.get("maker", ""))).is_empty() or rarity(str(record.get("rarity", ""))).is_empty():
		return false
	if str(record.get("element", "")) != "" and element(str(record["element"])).is_empty():
		return false
	if str(record.get("fixed", "")) != "" and fixed(str(record["fixed"])).is_empty():
		return false
	for kind in PARTS:
		if part(record, kind).is_empty() and (kind != "accessory" or str(record["parts"].get(kind, "")) != ""):
			return false
	return true


## --- Rolling ---

static func _pick(list: Array, rng: RandomNumberGenerator) -> Variant:
	return list[rng.randi() % list.size()]


## A league's odds and levels, or online loot's ("online").
static func _odds(league_id: String) -> Dictionary:
	return table()["online"] if league_id == "online" else table()["leagues"][league_id]


## A rarity by a league's odds, never below `floor_id`.
static func roll_rarity(league_id: String, rng: RandomNumberGenerator, floor_id: String = "") -> String:
	var odds: Dictionary = _odds(league_id)["rarity"]
	var total := 0.0
	for id: String in odds:
		total += float(odds[id])
	var at := rng.randf() * total
	var got := str(odds.keys()[0])
	for id: String in odds:
		got = id
		at -= float(odds[id])
		if at < 0.0:
			break
	return floor_id if floor_id != "" and rarity_rank(got) < rarity_rank(floor_id) else got


## A random gun from a league, or of online loot ("online"). `types` limits what kind of gun it can be (empty: any).
static func roll(league_id: String, rng: RandomNumberGenerator, floor_id: String = "", types: Array = []) -> Dictionary:
	var made := _roll(league_id, rng, floor_id, types)
	if league_id == "online":
		made["online"] = true
	return made


static func _roll(league_id: String, rng: RandomNumberGenerator, floor_id: String, types: Array) -> Dictionary:
	var grade := roll_rarity(league_id, rng, floor_id)
	var levels: Array = _odds(league_id)["levels"]
	var level := rng.randi_range(int(levels[0]), int(levels[1]))
	# Legendaries all have fixed names; a few rares do too.
	if grade == "legendary" or (grade == "rare" and rng.randf() < float(table()["unique_chance"])):
		var named := (table()["fixed"] as Array).filter(func(e: Dictionary) -> bool: return e["rarity"] == grade and (types.is_empty() or types.has(e["type"])))
		if not named.is_empty():
			return make_fixed(str(_pick(named, rng)["id"]), level, rng)
		if grade == "legendary":
			grade = "epic"
	var type_id := str(_pick(types, rng)) if not types.is_empty() else str(_pick(table()["types"], rng)["id"])
	var by: Dictionary = _pick(makers_of(type_id), rng)
	var parts := {}
	for kind in PARTS:
		parts[kind] = str(_pick(part_list(kind, type_id), rng)["id"])
	if rng.randf() >= float(rarity(grade)["accessory"]):
		parts["accessory"] = ""
	# A maker's lasers mostly use its own style of barrel (the splitter is nobody's own).
	if type_id == "laser" and rng.randf() < 0.7:
		for barrel: Dictionary in part_list("barrel", "laser"):
			if barrel.get("maker", "") == by["id"]:
				parts["barrel"] = barrel["id"]
	return {"uid": _uid(rng), "type": type_id, "maker": str(by["id"]), "rarity": grade, "level": level, "element": _roll_element(by, type_id, grade, rng), "parts": parts, "fixed": ""}


static func _roll_element(by: Dictionary, type_id: String, grade: String, rng: RandomNumberGenerator) -> String:
	if bool(by.get("no_element", false)):
		return ""
	if by.has("force_element"):
		return str(by["force_element"])
	if not bool(by.get("always_element", false)) and rng.randf() >= float(rarity(grade)["element"]):
		return ""
	# A laser has no round to burst.
	var choices := (table()["elements"] as Array).filter(func(e: Dictionary) -> bool: return type_id != "laser" or e["id"] != "explosive")
	return str(_pick(choices, rng)["id"])


static func make_fixed(id: String, level: int, rng: RandomNumberGenerator) -> Dictionary:
	var e := fixed(id)
	return {"uid": _uid(rng), "type": e["type"], "maker": e["maker"], "rarity": e["rarity"], "level": level, "element": e["element"], "parts": (e["parts"] as Dictionary).duplicate(), "fixed": id}


static func _uid(rng: RandomNumberGenerator) -> String:
	return "%08x%08x" % [rng.randi(), rng.randi()]


## --- What a gun is ---

static func gun_name(record: Dictionary) -> String:
	if Gear.is_gear(record):
		return Gear.gear_name(record)
	if str(record.get("fixed", "")) != "":
		return str(fixed(str(record["fixed"]))["name"])
	var barrel := part(record, "barrel")
	var by := maker(str(record["maker"]))
	var index := part_list("barrel", str(record["type"])).find(barrel)
	var title := ""
	if record["type"] == "laser":
		title = "%s %s" % [by["laser_word"], barrel["title"]]
	elif bool(by.get("element_titles", false)):
		title = str(element(str(record["element"]))["titles"][index])
	else:
		title = str(by["titles"][record["type"]][index])
	var prefix := str(part(record, "accessory").get("prefix", ""))
	if prefix == "":
		prefix = str(part(record, "grip").get("prefix", ""))
	if prefix == "":
		prefix = str(barrel.get("prefix", ""))
	return ("%s %s" % [prefix, title]).strip_edges()


## The gun as weapon data: its type's base weapon with everything it is made of applied.
static func build(record: Dictionary) -> Dictionary:
	var kind := type(str(record["type"]))
	var by := maker(str(record["maker"]))
	var made := GameData.get_entry("weapons", str(kind["base"])).duplicate(true)
	made["name"] = gun_name(record)
	made.erase("upgrades")
	if kind.has("sound"):
		made["sound"] = kind["sound"]
	_change(made, kind["stats"])
	_change(made, by["changes"])
	for slot in PARTS:
		_change(made, part(record, slot).get("changes", []))
	# Online loot gets nothing for rarity or level: a rare gun is different, not stronger.
	var boost := 1.0 if is_online(record) else float(rarity(str(record["rarity"]))["damage"]) * (1.0 + float(table()["level_damage"]) * (int(record["level"]) - 1))
	_change(made, [{"stat": "damage", "mult": boost}, {"stat": "projectile.splash_damage", "mult": boost}])
	if bool(kind.get("hitscan", false)):
		made.erase("projectile")
		made["beam"] = (part(record, "barrel")["beam"] as Dictionary).duplicate()
	match str(by["trait"]):
		"burst":
			made["burst"] = 3
		"steady":
			made["steady"] = true
		"semi":
			made["semi"] = true
		"gyrojet":
			if made.has("projectile"):
				made["projectile"]["model"] = "rocket"
	var el := element(str(record["element"]))
	if not el.is_empty():
		_change(made, el["changes"])
		made["tracer_color"] = el["color"]
		for key: String in el["effect"]:
			made[key] = float(el["effect"][key]) * (1.4 if by["trait"] == "elemental" and key != "he" else 1.0)
	if str(record.get("fixed", "")) != "":
		_change(made, fixed(str(record["fixed"]))["changes"])
	made["magazine"] = maxi(1, int(made["magazine"]))
	made["ammo"] = maxi(int(made["magazine"]), int(made["ammo"]))
	if made.has("he"):
		made.erase("he")
		add_blast(made)
	if is_online(record):
		_even_out(made, record)
	# Fire and acid burn for a share of the gun's damage a second, so slow and fast guns are even.
	var dps := damage_per_second(made)
	if made.has("burn_time"):
		made["burn_dps"] = dps * 0.14
	if made.has("acid_time"):
		made["acid_dps"] = dps * 0.09
	return made


static func is_online(record: Dictionary) -> bool:
	return bool(record.get("online", false))


## Holds an online gun's damage to at most `power_cap` times what a plain gun of the same type,
## maker and barrel does, so no find (the legendaries' own bonuses included) outguns the rest.
static func _even_out(made: Dictionary, record: Dictionary) -> void:
	var over := firepower(made) / maxf(0.001, firepower(build(plain(record)))) / float(table()["online"]["power_cap"])
	if over > 1.0:
		_change(made, [{"stat": "damage", "mult": 1.0 / over}, {"stat": "projectile.splash_damage", "mult": 1.0 / over}])


## The plain gun a record is measured against: its type, maker and barrel, standard otherwise. (A maker
## that names its guns by element always has one: fire, which changes no numbers.)
static func plain(record: Dictionary) -> Dictionary:
	var element_id := "fire" if bool(maker(str(record["maker"])).get("element_titles", false)) else ""
	return {"uid": "", "type": record["type"], "maker": record["maker"], "rarity": "common", "level": 1, "element": element_id, "fixed": "",
		"parts": {"body": "standard", "barrel": record["parts"]["barrel"], "grip": "rubber", "sight": "iron", "stock": "frame", "accessory": ""}}


## Damage a second while firing, with a share of the blast (which only ever catches others nearby).
static func firepower(def: Dictionary) -> float:
	var cfg: Variant = def.get("projectile")
	var blast := float(cfg.get("splash_damage", 0.0)) if cfg is Dictionary else 0.0
	return (float(def["damage"]) * int(def.get("pellets", 1)) + blast * 0.5) / maxf(0.01, float(def["fire_interval"]))


## An online gun as the weapon of the standard gun it goes on (`weapon_id`): it earns that gun's
## weapon XP, and the upgrades picked for it apply.
static func online_def(record: Dictionary, weapon_id: String, picks: Variant = []) -> Dictionary:
	var made := build(record)
	made["id"] = weapon_id
	made["upgrades"] = _scaled_upgrades(made, GameData.get_entry("weapons", base_of(record)))
	var levels: Array = made["upgrades"]
	var clean := WeaponUpgrades.clamp_picks(weapon_id, picks)
	for i in mini(levels.size(), clean.size()):
		if int(clean[i]) >= 0 and int(clean[i]) < (levels[i] as Array).size():
			_change(made, levels[i][int(clean[i])].get("changes", []))
	return made


## The standard gun an online gun goes on: its maker's own of that type, or the first of the type.
static func online_carrier(record: Dictionary) -> String:
	if Gear.is_gear(record):
		return str(record["base"])
	for entry: Dictionary in table().get("factory", []):
		if entry["type"] == record["type"] and entry["maker"] == record["maker"]:
			return str(entry["id"])
	return carrier_of(record)


## Makes a gun's rounds burst on impact, or burst wider if they already do (the explosive element).
static func add_blast(weapon_def: Dictionary) -> void:
	var cfg: Variant = weapon_def.get("projectile")
	if not cfg is Dictionary:
		return
	if float(cfg.get("splash_radius", 0.0)) > 0.0:
		cfg["splash_radius"] = float(cfg["splash_radius"]) * 1.3
	else:
		cfg["splash_radius"] = 3.0
		cfg["splash_damage"] = float(weapon_def["damage"]) * 0.6


static func _change(def: Dictionary, changes: Array) -> void:
	for change: Dictionary in changes:
		WeaponUpgrades._apply_change(def, change)


static func damage_per_second(def: Dictionary) -> float:
	return float(def["damage"]) * int(def.get("pellets", 1)) / maxf(0.01, float(def["fire_interval"]))


## An epic or legendary gun's own colours ({"name", "primary", "accent", "dark", "metal"}), or {}.
static func paint_of(record: Dictionary) -> Dictionary:
	if Gear.is_gear(record):
		return {}
	var paint: Dictionary = table().get("paint", {})
	var fixed_id := str(record.get("fixed", ""))
	if str(record.get("rarity", "")) == "legendary" and (paint.get("legendary", {}) as Dictionary).has(fixed_id):
		return paint["legendary"][fixed_id]
	var epic: Array = paint.get("epic", [])
	if str(record.get("rarity", "")) == "epic" and not epic.is_empty():
		return epic[absi(hash(str(record.get("uid", "")))) % epic.size()]
	return {}


## Whether a found gun or piece of gear can go in a loadout's slot: a gun on a gun slot carrying a gun
## of its type, a piece of gear on its own slot carrying its item.
static func fits_slot(record: Dictionary, slot: String, loadout: Dictionary) -> bool:
	if Gear.is_gear(record):
		return slot == str(record["type"]) and str(loadout.get(slot, "")) == str(record["base"])
	return (slot == "primary" or slot == "secondary") and str(record.get("type", "")) == type_of(str(loadout.get(slot, "")))


## Puts generated guns on a mech: `choice` is {slot: record}. An online gun keeps the weapon upgrades in
## the mech's loadout. A gun only goes on a mount that
## carries a gun of its type.
static func apply(def: Dictionary, choice: Dictionary) -> void:
	for mount: Dictionary in def.get("mounts", []):
		var record: Variant = choice.get(str(mount.get("slot", "")))
		if valid(record) and str(record["type"]) == type_of(str(mount.get("weapon", ""))):
			var weapon_id := str(mount["weapon"])
			mount["weapon_def"] = online_def(record, weapon_id, def.get("loadout", {}).get("upgrades", {}).get(weapon_id, [])) if is_online(record) else build(record)
			if not paint_of(record).is_empty():
				mount["gun_paint"] = paint_of(record)


static func price(record: Dictionary) -> int:
	if Gear.is_gear(record):
		return Gear.price(record)
	var p: Dictionary = table()["price"]
	return int(round(float(p["base"]) * (1.0 + float(p["per_level"]) * (int(record["level"]) - 1)) * float(rarity(str(record["rarity"]))["price"]) / 10.0)) * 10


static func sell_price(record: Dictionary) -> int:
	return int(floor(price(record) * float(table()["price"]["sell_back"])))


## "Level 3 Rare SMG by Hornet Works"
static func summary(record: Dictionary) -> String:
	if Gear.is_gear(record):
		return Gear.summary(record)
	if is_online(record):
		return "%s %s by %s" % [rarity(str(record["rarity"]))["name"], type(str(record["type"]))["name"], maker(str(record["maker"]))["name"]]
	return "Level %d %s %s by %s" % [int(record["level"]), rarity(str(record["rarity"]))["name"], type(str(record["type"]))["name"], maker(str(record["maker"]))["name"]]


## What to read on its card: stats, what its maker and element do, and its parts.
static func details(record: Dictionary) -> Array[String]:
	if Gear.is_gear(record):
		return Gear.details(record)
	var def := build(record)
	var pellets := int(def.get("pellets", 1))
	var lines: Array[String] = []
	lines.append("Damage %s%s   Shots/s %s" % [_short(float(def["damage"])), " x%d" % pellets if pellets > 1 else "", _short(1.0 / float(def["fire_interval"]))])
	lines.append("Clip %d   Reload %s s   Ammo %d" % [int(def["magazine"]), _short(float(def["reload_time"])), int(def["ammo"])])
	lines.append("Spread %s°   Range %d m" % [_short(float(def["spread_deg"])), roundi(float(def["range"]))])
	lines.append(str(maker(str(record["maker"]))["trait_text"]) + ".")
	var el := element(str(record["element"]))
	if not el.is_empty():
		lines.append("%s: %s." % [el["name"], str(el["text"]).to_lower()])
	if str(record.get("fixed", "")) != "":
		lines.append("\"%s\"" % fixed(str(record["fixed"]))["text"])
	if not paint_of(record).is_empty():
		lines.append("Finish: %s." % paint_of(record)["name"])
	return lines


static func parts_text(record: Dictionary) -> String:
	if Gear.is_gear(record):
		return ""
	var names: Array[String] = []
	for kind in PARTS:
		var p := part(record, kind)
		if not p.is_empty():
			names.append(str(p["name"]))
	return ", ".join(names)


static func _short(value: float) -> String:
	return ("%.2f" % value if value < 1.0 else "%.1f" % value).trim_suffix("0").trim_suffix(".")


## --- Computer pilots ---

## The generated guns (and found equipment and perks) a computer pilot brings in place of its
## standard ones, by its league's odds.
static func for_bot(loadout: Dictionary, league_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var choice := {}
	if (table()["leagues"] as Dictionary).has(league_id):
		choice = Gear.for_bot(loadout, league_id, rng, float(table()["leagues"][league_id]["bot_chance"]))
	if not (table()["leagues"] as Dictionary).has(league_id):
		return choice
	for slot in ["primary", "secondary"]:
		var types: Array = []
		if type_of(str(loadout.get(slot, ""))) != "":
			types.append(type_of(str(loadout[slot])))
		if not types.is_empty() and rng.randf() < float(table()["leagues"][league_id]["bot_chance"]):
			choice[slot] = roll(league_id, rng, "", types)
	return choice


static func validate(league_ids: Array) -> Array[String]:
	var p: Array[String] = []
	var t := table()
	if t.is_empty():
		p.append("guns.json: missing")
		return p
	for id in league_ids:
		if not (t["leagues"] as Dictionary).has(id):
			p.append("guns.json: no entry for league '%s'" % id)
	for key in ["types", "makers", "rarities", "elements", "fixed", "factory"]:
		var seen := {}
		for entry: Dictionary in t[key]:
			if seen.has(entry["id"]):
				p.append("guns.json: %s has '%s' twice" % [key, entry["id"]])
			seen[entry["id"]] = true
	for league_id in t["leagues"]:
		for id in t["leagues"][league_id]["rarity"]:
			if rarity(str(id)).is_empty():
				p.append("guns.json: league %s has unknown rarity '%s'" % [league_id, id])
	for id in t["online"]["rarity"]:
		if rarity(str(id)).is_empty() or not (t["online"]["scrap"] as Dictionary).has(id):
			p.append("guns.json: online has unknown rarity '%s', or no scrap value for it" % id)
	for entry: Dictionary in t["types"]:
		if GameData.get_entry("weapons", str(entry["base"])).is_empty():
			p.append("guns.json: type %s has unknown base '%s'" % [entry["id"], entry["base"]])
		if makers_of(str(entry["id"])).is_empty():
			p.append("guns.json: nobody makes a %s" % entry["id"])
	for entry: Dictionary in t["makers"]:
		for type_id in entry["titles"]:
			if type(str(type_id)).is_empty() or (entry["titles"][type_id] as Array).size() != (t["parts"]["barrel"] as Array).size():
				p.append("guns.json: %s needs one %s title per barrel" % [entry["id"], type_id])
	for entry: Dictionary in t["elements"]:
		if (entry["titles"] as Array).size() != (t["parts"]["barrel"] as Array).size():
			p.append("guns.json: element %s needs one title per barrel" % entry["id"])
	for entry: Dictionary in t["types"]:
		if carrier_of({"type": entry["id"]}) == "":
			p.append("guns.json: no factory gun of type %s" % entry["id"])
	for entry: Dictionary in t.get("factory", []):
		if not valid(factory_record(str(entry["id"]))) or not makes(maker(str(entry["maker"])), str(entry["type"])):
			p.append("guns.json: factory gun %s is not a gun its maker could build" % entry["id"])
	var rng := RandomNumberGenerator.new()
	for entry: Dictionary in t["fixed"]:
		var made := make_fixed(str(entry["id"]), 1, rng)
		if not valid(made) or not makes(maker(str(entry["maker"])), str(entry["type"])):
			p.append("guns.json: fixed gun %s is not a gun its maker could build" % entry["id"])
	p.append_array(Gear.validate())
	return p
