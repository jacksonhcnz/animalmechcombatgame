class_name SpecialAmmo
extends RefCounted
## Story mode's special ammo (`ammo` in data/career.json). Each type fits some guns and changes
## what they fire:
##   tracer      tighter spread, bright white tracers
##   he          a small blast on impact (a bigger one on guns that already burst), less direct damage
##   ap          armour piercing: hits harder, more so against heavy armour; less blast
##   incendiary  sets the part it hits burning (half the gun's damage a second for `burn_time`)
##   flak        bursts when it passes close to a flyer
##   emp         drains the target's boost and jams its lock-ons for `emp_time` seconds
##   smart       guided rockets turn harder; unguided ones fly much straighter
## A type's `changes` use the weapon upgrade form (WeaponUpgrades), and a few new weapon stats
## (he, armor_pierce, burn_time, flak, emp_time, smart) that projectiles and mechs read. Online
## play never sends ammo, so it keeps standard rounds.

static func types() -> Array:
	return Career.table().get("ammo", {}).get("types", [])


static func type(id: String) -> Dictionary:
	for entry: Dictionary in types():
		if entry["id"] == id:
			return entry
	return {}


## Whether a type fits a gun (standard fits every gun).
static func fits(id: String, weapon_id: String) -> bool:
	if id == "standard" or id == "":
		return true
	return (type(id).get("fits", []) as Array).has(weapon_id)


## A gun's data with an ammo type loaded (a copy).
static func load_into(weapon_def: Dictionary, id: String) -> Dictionary:
	var result := weapon_def.duplicate(true)
	if not fits(id, str(weapon_def.get("id", ""))):
		return result
	for change: Dictionary in type(id).get("changes", []):
		if change.has("set_text"):
			result[str(change["stat"])] = str(change["set_text"])
		else:
			WeaponUpgrades._apply_change(result, change)
	var cfg: Variant = result.get("projectile")
	# High-explosive: a gun that already bursts bursts wider; one that doesn't gets a small blast.
	if float(result.get("he", 0.0)) > 0.0:
		add_blast(result)
	# Flak: a proximity fuse for flyers, and a burst.
	if float(result.get("flak", 0.0)) > 0.0 and cfg is Dictionary:
		cfg["proximity"] = 5.0
		cfg["proximity_air"] = true
		cfg["splash_radius"] = maxf(float(cfg.get("splash_radius", 0.0)), 4.0)
		cfg["splash_damage"] = maxf(float(cfg.get("splash_damage", 0.0)), float(result["damage"]))
	# Smart rockets with no guidance fly much straighter.
	if float(result.get("smart", 0.0)) > 0.0 and not result.has("guidance"):
		result["spread_deg"] = float(result.get("spread_deg", 0.0)) * 0.5
	result["ammo_type"] = id
	return result


## Makes a gun's rounds burst on impact, or burst wider if they already do (high-explosive ammo,
## and generated guns with the explosive element).
static func add_blast(weapon_def: Dictionary) -> void:
	var cfg: Variant = weapon_def.get("projectile")
	if not cfg is Dictionary:
		return
	if float(cfg.get("splash_radius", 0.0)) > 0.0:
		cfg["splash_radius"] = float(cfg["splash_radius"]) * 1.3
	else:
		cfg["splash_radius"] = 3.0
		cfg["splash_damage"] = float(weapon_def["damage"]) * 0.6


## A mech's data with its ammo loaded: `choice` is {slot: type} ("primary", "secondary").
static func apply(def: Dictionary, choice: Dictionary) -> void:
	if choice.is_empty():
		return
	for mount: Dictionary in def.get("mounts", []):
		var slot := str(mount.get("slot", ""))
		var id := str(choice.get(slot, "standard"))
		if id == "standard" or not fits(id, str(mount.get("weapon", ""))):
			continue
		var base: Dictionary = mount["weapon_def"] if mount.get("weapon_def") is Dictionary else GameData.get_entry("weapons", str(mount["weapon"]))
		mount["weapon_def"] = load_into(base, id)


## Armour-piercing damage: 10% more, and armour counts as its square root.
static func pierce(target: Mech, amount: float) -> float:
	var armor := target.damage.armor()
	return amount * 1.1 * maxf(1.0, sqrt(armor))


static func validate(t: Dictionary, shop_leagues: Dictionary) -> Array[String]:
	var p: Array[String] = []
	var seen := {}
	for entry: Dictionary in types():
		var id := str(entry.get("id", ""))
		if id == "" or seen.has(id):
			p.append("career.json: ammo type ids must be set and different ('%s')" % id)
		seen[id] = true
		if not shop_leagues.has(str(entry.get("league", ""))):
			p.append("career.json: ammo type %s has unknown league '%s'" % [id, entry.get("league", "")])
		for weapon_id in entry.get("fits", []):
			if GameData.get_entry("weapons", str(weapon_id)).is_empty():
				p.append("career.json: ammo type %s fits unknown weapon '%s'" % [id, weapon_id])
		if id != "standard" and int(entry.get("price", 0)) <= 0:
			p.append("career.json: ammo type %s needs a price" % id)
	if not seen.has("standard"):
		p.append("career.json: ammo needs a standard type")
	return p
