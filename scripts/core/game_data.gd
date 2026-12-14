class_name GameData
extends RefCounted
## Loads gameplay data (mechs, weapons, rulesets, balance version) from res://data.
## All gameplay numbers live in those JSON files, so balance changes are data edits.

const DATA_DIR := "res://data"
const VISUAL_SHAPES: Array[String] = ["box", "sphere", "cylinder", "hex", "plate"]
const MOVEMENT_TYPES: Array[String] = ["ground", "flying"]
const WEAPON_KINDS: Array[String] = ["ranged", "melee"]
const WEAPON_SLOTS: Array[String] = ["primary", "secondary", "melee", "bomb", "equipment"]
const PROJECTILE_MODELS: Array[String] = ["bullet", "pellet", "rocket", "grenade", "bomb"]
const TONES: Array[String] = ["primary", "accent", "dark"]

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()
	_json_cache.clear()


static func balance_version() -> int:
	return int(read_json(DATA_DIR + "/balance.json").get("version", 0))


## The computer pilots' skill levels (data/ai.json).
static func ai_table() -> Dictionary:
	if _ai.is_empty():
		_ai = read_json(DATA_DIR + "/ai.json")
	return _ai


static var _ai: Dictionary = {}


static func _validate_ai() -> Array[String]:
	var p: Array[String] = []
	var table := ai_table()
	var levels: Dictionary = table.get("levels", {})
	if levels.is_empty():
		p.append("ai.json: levels is required")
		return p
	if not levels.has(str(table.get("default_level", ""))):
		p.append("ai.json: default_level must name one of the levels")
	for name in levels:
		for key in ["aim_rate_deg", "aim_error_deg", "lead", "fire_range", "reaction", "dodge"]:
			if not levels[name].has(key) or not (levels[name][key] is float or levels[name][key] is int):
				p.append("ai.json: levels.%s.%s must be a number" % [name, key])
	return p


## Data taken out of the game (the energy shield moved from equipment to weapons). Their ids are
## skipped even if an old copy of the file is still lying in the data folder (a copy of the project
## that was updated by copying files over it).
##
## The old standard guns went when generated guns took over (guns.json `factory`): Guns.current_id
## says what each became.
const RETIRED := {
	"weapons": ["flak_cannon", "flak_burst", "sniper_cannon", "ion_cannon", "laser_rockets", "grenade_launcher", "aa_gun"],
	"equipment": ["energy_shield", "sniper_rifle"],
}

## Tests only: entries used as if they were data files ({"weapons": {id: entry}}), so the guidance,
## scope and charge code can still be tested with guns the game no longer ships (tests/old_weapons.gd).
static var test_entries: Dictionary = {}


## IDs of every data file of a kind ("mechs", "weapons", "rulesets"), sorted.
static func ids(kind: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open("%s/%s" % [DATA_DIR, kind])
	if dir == null:
		return result
	for file in dir.get_files():
		if file.ends_with(".json") and not RETIRED.get(kind, []).has(file.get_basename()):
			result.append(file.get_basename())
	if kind == "weapons":
		result.append_array(Guns.factory_ids())
	for id: String in test_entries.get(kind, {}):
		if not result.has(id):
			result.append(id)
	result.sort()
	return result


## One data entry. Returns an empty dictionary if it does not exist.
static func get_entry(kind: String, id: String) -> Dictionary:
	# Maps made in the map editor live in the player's own folder, not res://data.
	if kind == "maps" and MapStore.is_custom(id):
		return MapStore.load_map(id)
	if (test_entries.get(kind, {}) as Dictionary).has(id):
		return test_entries[kind][id]
	if RETIRED.get(kind, []).has(id):
		return {}
	var key := "%s/%s" % [kind, id]
	if not _cache.has(key) and kind == "weapons" and Guns.is_factory(id):
		_cache[key] = Guns.factory_def(id)
	if not _cache.has(key):
		var entry := read_json("%s/%s/%s.json" % [DATA_DIR, kind, id])
		_cache[key] = Points.resolve(entry) if kind == "mechs" else entry
	return _cache[key]


## The game's own data files (res://), each read once. Flight, sprint, AI and career numbers are
## looked up many times a frame, and reading the file every time made fights with flyers crawl.
## They are shared and read-only: duplicate one before changing it.
static var _json_cache: Dictionary = {}


static func read_json(path: String) -> Dictionary:
	var cached: Variant = _json_cache.get(path)
	if cached != null:
		return cached
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		var data: Dictionary = parsed
		# Files the player can change (their own maps) are read fresh each time.
		if path.begins_with("res://"):
			data.make_read_only()
			_json_cache[path] = data
		return data
	push_error("Invalid JSON object in %s" % path)
	return {}


## Checks every data file. Returns a list of problems, empty if everything is fine.
static func validate_all() -> Array[String]:
	var problems: Array[String] = []
	if balance_version() <= 0:
		problems.append("balance.json: version must be a positive integer")
	problems.append_array(Points.validate())
	problems.append_array(Loadout.validate())
	problems.append_array(_validate_ai())
	problems.append_array(WeaponUpgrades.validate())
	for kind in ["mechs", "weapons", "rulesets"]:
		if ids(kind).is_empty():
			problems.append("%s: no data files found" % kind)
	for id in ids("weapons"):
		problems.append_array(_validate_weapon(id))
	for id in ids("rulesets"):
		problems.append_array(_validate_ruleset(id))
	for id in ids("maps"):
		problems.append_array(Canyon.validate(id))
	problems.append_array(BlockMap.validate_catalog())
	for id in ids("mechs"):
		problems.append_array(_validate_mech(id))
	problems.append_array(Career.validate())
	return problems


## A sound entry names a clip in assets/audio (without the .ogg).
static func _validate_clip(tag: String, key: String, value: Variant) -> Array[String]:
	var p: Array[String] = []
	if not (value is String) or not ResourceLoader.exists("res://assets/audio/%s.ogg" % value):
		p.append("%s: %s must name a clip in assets/audio" % [tag, key])
	return p


static func _validate_weapon(id: String) -> Array[String]:
	var p: Array[String] = []
	var w := get_entry("weapons", id)
	var tag := "weapons/%s" % id
	for key in ["sound", "sound_charge", "sound_aim", "sound_burst"]:
		if w.has(key):
			p.append_array(_validate_clip(tag, key, w[key]))
	if w.get("id", "") != id:
		p.append("%s: id must equal the file name" % tag)
	if not str(w.get("name", "")).length() > 0:
		p.append("%s: name is required" % tag)
	if not WEAPON_KINDS.has(w.get("kind", "")):
		p.append("%s: kind must be one of %s" % [tag, WEAPON_KINDS])
	if not WEAPON_SLOTS.has(w.get("slot", "")):
		p.append("%s: slot must be one of %s" % [tag, WEAPON_SLOTS])
	for key in ["damage", "range", "fire_interval"]:
		if float(w.get(key, 0.0)) <= 0.0:
			p.append("%s: %s must be greater than 0" % [tag, key])
	if w.has("projectile"):
		var shot: Variant = w["projectile"]
		if not shot is Dictionary or float(shot.get("speed", 0.0)) <= 0.0:
			p.append("%s: projectile needs a speed above 0" % tag)
		elif not PROJECTILE_MODELS.has(str(shot.get("model", ""))):
			p.append("%s: projectile model must be one of %s" % [tag, PROJECTILE_MODELS])
		elif float(shot.get("gravity", 0.0)) < 0.0 or float(shot.get("splash_radius", 0.0)) < 0.0 or float(shot.get("splash_damage", 0.0)) < 0.0:
			p.append("%s: projectile gravity, splash_radius and splash_damage cannot be negative" % tag)
		if w.get("kind", "") == "melee":
			p.append("%s: melee weapons cannot fire projectiles" % tag)
		if w.has("charge"):
			var charge: Variant = w["charge"]
			var full_only: bool = charge is Dictionary and bool(charge.get("full_only", false))
			if not (charge is Dictionary and float(charge.get("max_time", 0.0)) > 0.0 and (full_only or float(charge.get("max_height", 0.0)) > 0.0)):
				p.append("%s: charge needs max_time above 0, and max_height above 0 unless full_only" % tag)
			elif not full_only and not (shot is Dictionary and float(shot.get("splash_radius", 0.0)) > 0.0):
				p.append("%s: a charged weapon bursts, so its projectile needs a splash_radius" % tag)
	if w.has("magazine") and (int(w["magazine"]) < 1 or float(w.get("reload_time", 0.0)) <= 0.0):
		p.append("%s: magazine must be at least 1, with a reload_time above 0" % tag)
	if w.has("guidance"):
		var guidance: Variant = w["guidance"]
		if not (guidance is Dictionary and ["lock", "laser"].has(str(guidance.get("type", ""))) and float(guidance.get("turn_deg", 0.0)) > 0.0):
			p.append("%s: guidance needs a type of lock or laser and a turn_deg above 0" % tag)
		elif not w.has("projectile") or float(w["projectile"].get("gravity", 0.0)) > 0.0:
			p.append("%s: guidance steers projectiles that do not fall (no gravity)" % tag)
		elif str(guidance["type"]) == "lock" and (float(guidance.get("lock_time", 0.0)) <= 0.0 or float(guidance.get("lock_range", 0.0)) <= 0.0 or float(guidance.get("lock_cone_deg", 0.0)) <= 0.0):
			p.append("%s: lock guidance needs lock_time, lock_range and lock_cone_deg above 0" % tag)
	if w.has("pellets") and (int(w["pellets"]) < 1 or not w.has("projectile")):
		p.append("%s: pellets must be at least 1, on a weapon that fires projectiles" % tag)
	if float(w.get("penetration", 0.0)) < 0.0 or float(w.get("glance_mult", 0.15)) < 0.0 or float(w.get("glance_mult", 0.15)) > 1.0:
		p.append("%s: penetration cannot be negative and glance_mult must be from 0 to 1" % tag)
	if w.has("projectile") and w["projectile"] is Dictionary and float(w["projectile"].get("proximity", 0.0)) > 0.0 \
			and float(w["projectile"].get("splash_radius", 0.0)) <= 0.0:
		p.append("%s: a proximity fuse bursts the shell, so it needs a splash_radius" % tag)
	if w.has("beam"):
		var beam: Variant = w["beam"]
		if not (beam is Dictionary and float(beam.get("width", 0.0)) > 0.0 and float(beam.get("fade", 0.0)) > 0.0):
			p.append("%s: beam needs a width and a fade time above 0" % tag)
		if w.has("projectile"):
			p.append("%s: a weapon is a beam or fires projectiles, not both" % tag)
	if w.has("visual"):
		p.append_array(_validate_visual(tag, w["visual"]))
		if float(w.get("muzzle", 0.0)) <= 0.0:
			p.append("%s: a weapon with a visual needs muzzle (how far in front of its mount the shots start)" % tag)
	if w.get("kind", "") == "ranged":
		if int(w.get("ammo", 0)) <= 0:
			p.append("%s: ranged weapons need ammo greater than 0" % tag)
		if not Color.html_is_valid(str(w.get("tracer_color", ""))):
			p.append("%s: tracer_color must be a colour such as #ffe066" % tag)
	return p


static func _validate_ruleset(id: String) -> Array[String]:
	var p: Array[String] = []
	var r := get_entry("rulesets", id)
	var tag := "rulesets/%s" % id
	if r.is_empty():
		p.append("%s: file is empty or invalid" % tag)
	for key in r:
		if not Ruleset.DEFAULTS.has(key):
			p.append("%s: unknown setting '%s'" % [tag, key])
			continue
		var expected: Variant = Ruleset.DEFAULTS[key]
		var actual: Variant = r[key]
		var numbers := (expected is float or expected is int) and (actual is float or actual is int)
		if not numbers and typeof(expected) != typeof(actual):
			p.append("%s: '%s' has the wrong type" % [tag, key])
	var map_id := str(r.get("map", "field"))
	if map_id != "field" and get_entry("maps", map_id).is_empty():
		p.append("%s: map '%s' does not exist (use field or a file in data/maps)" % [tag, map_id])
	var best_of := int(r.get("best_of", 0))
	if best_of < 0 or (best_of > 0 and best_of % 2 == 0):
		p.append("%s: best_of must be 0 (no rounds) or an odd number such as 7" % tag)
	if best_of > 0 and float(r.get("match_time", 0.0)) <= 0.0:
		p.append("%s: a round match needs match_time (the length of a round) above 0" % tag)
	return p


static func _validate_mech(id: String) -> Array[String]:
	var p: Array[String] = []
	var m := get_entry("mechs", id)
	var tag := "mechs/%s" % id
	if m.get("id", "") != id:
		p.append("%s: id must equal the file name" % tag)
	if not str(m.get("name", "")).length() > 0:
		p.append("%s: name is required" % tag)
	if not MOVEMENT_TYPES.has(m.get("movement", "")):
		p.append("%s: movement must be one of %s" % [tag, MOVEMENT_TYPES])

	var palette: Dictionary = m.get("palette", {})
	for tone in TONES:
		if not Color.html_is_valid(str(palette.get(tone, ""))):
			p.append("%s: palette.%s must be a colour such as #d9a441" % [tag, tone])

	var pts: Dictionary = m.get("points", {})
	for stat in Points.STATS:
		if not (pts.get(stat) is float or pts.get(stat) is int) or int(pts[stat]) < 1:
			p.append("%s: points.%s must be a whole number of 1 or more" % [tag, stat])
	if Points.total(m) != int(Points.table().get("budget", 0)):
		p.append("%s: points must add up to the budget of %d (is %d)" % [tag, int(Points.table().get("budget", 0)), Points.total(m)])
	var weight := Points.weapons_weight(m)
	if weight > Points.carry_capacity(m):
		p.append("%s: weapons weigh %.0f but the mech can only carry %.0f" % [tag, weight, Points.carry_capacity(m)])
	var base: Dictionary = m.get("base", {})
	for key in ["speed", "turn_rate", "armor", "twist_limit_deg"]:
		if float(base.get(key, 0.0)) <= 0.0:
			p.append("%s: base.%s must be greater than 0" % [tag, key])
	if m.get("movement", "") == "ground":
		var jump: Variant = base.get("jump_speed")
		if not ((jump is float or jump is int) and float(jump) >= 0.0):
			p.append("%s: ground mechs need base.jump_speed of 0 or more (0 disables jumping)" % tag)
	if m.get("movement", "") == "flying":
		for key in ["climb_speed", "spawn_height"]:
			if float(base.get(key, 0.0)) <= 0.0:
				p.append("%s: flying mechs need base.%s greater than 0" % [tag, key])

	if not _is_vec3(m.get("collider", {}).get("size")) or not _is_vec3(m.get("collider", {}).get("center")):
		p.append("%s: collider needs size and center as [x, y, z]" % tag)
	if not _is_vec3(m.get("cockpit")):
		p.append("%s: cockpit must be [x, y, z]" % tag)
	var frame: Dictionary = m.get("cockpit_frame", {})
	if frame.has("eye") and not _is_vec3(frame["eye"]):
		p.append("%s: cockpit_frame.eye must be [x, y, z] (in the cockpit model's Blender coordinates)" % tag)
	if frame.has("nose") and not (frame["nose"] is Dictionary and frame["nose"].has("part") and _is_vec3(frame["nose"].get("pos"))):
		p.append("%s: cockpit_frame.nose needs a part and a pos [x, y, z]" % tag)
	if float(m.get("third_person", {}).get("distance", 0.0)) <= 0.0:
		p.append("%s: third_person.distance must be greater than 0" % tag)

	var parts: Array = m.get("parts", [])
	var part_ids: Dictionary = {}
	var has_fatal := false
	for part in parts:
		part_ids[part.get("id", "")] = part
	if parts.is_empty():
		p.append("%s: needs at least one part" % tag)
	if not part_ids.has("head"):
		p.append("%s: needs a part with id 'head' (the cockpit)" % tag)
	if part_ids.size() != parts.size():
		p.append("%s: part ids must be unique" % tag)
	for part in parts:
		var ptag := "%s part '%s'" % [tag, part.get("id", "?")]
		if not str(part.get("name", "")).length() > 0:
			p.append("%s: name is required" % ptag)
		if part.has("damage_to"):
			var owner_part: Variant = part_ids.get(part["damage_to"])
			if owner_part == null or owner_part.has("damage_to"):
				p.append("%s: damage_to must name a part that has its own health" % ptag)
			if part.get("fatal", false):
				p.append("%s: a part with damage_to cannot be fatal" % ptag)
		elif float(part.get("health", 0.0)) <= 0.0:
			p.append("%s: health must be greater than 0" % ptag)
		if not TONES.has(part.get("tone", "")):
			p.append("%s: tone must be one of %s" % [ptag, TONES])
		if part.has("visual"):
			p.append_array(_validate_visual(ptag, part["visual"]))
		if not _is_vec3(part.get("size")) or not _is_vec3(part.get("pos")):
			p.append("%s: size and pos must be [x, y, z]" % ptag)
		if part.get("fatal", false):
			has_fatal = true
		if part.get("joint", false):
			var parent: String = part.get("parent", "")
			if not part_ids.has(parent):
				p.append("%s: a joint needs a parent that exists" % ptag)
		elif part.has("parent") and not part_ids.has(part["parent"]):
			p.append("%s: parent '%s' does not exist" % [ptag, part["parent"]])
		var effects: Dictionary = part.get("on_disabled", {})
		for key in effects:
			if not ["speed_mult", "turn_mult", "lift_mult"].has(key):
				p.append("%s: unknown on_disabled effect '%s'" % [ptag, key])
	if not has_fatal:
		p.append("%s: needs at least one fatal part" % tag)
	p.append_array(_validate_animation(tag, m, parts, part_ids))

	var mount_ids: Dictionary = {}
	for mount in m.get("mounts", []):
		var mtag := "%s mount '%s'" % [tag, mount.get("id", "?")]
		if mount_ids.has(mount.get("id", "")):
			p.append("%s: mount ids must be unique" % mtag)
		mount_ids[mount.get("id", "")] = true
		if not part_ids.has(mount.get("part", "")):
			p.append("%s: part '%s' does not exist" % [mtag, mount.get("part", "")])
		if get_entry("weapons", str(mount.get("weapon", ""))).is_empty():
			p.append("%s: weapon '%s' does not exist" % [mtag, mount.get("weapon", "")])
	return p


## Checks the "animation" block of a mech and the "anim" block of each part.
static func _validate_animation(tag: String, mech: Dictionary, parts: Array, part_ids: Dictionary) -> Array[String]:
	var p: Array[String] = []
	var flying: bool = mech.get("movement", "") == "flying"
	var sounds: Dictionary = mech.get("sounds", {})
	for key in sounds:
		if key in ["step", "flap", "destroyed"]:
			p.append_array(_validate_clip(tag, "sounds." + key, sounds[key]))
		elif key != "steps_per_stride" and key != "step_db":
			p.append("%s: unknown sounds.%s" % [tag, key])
	var cfg: Dictionary = mech.get("animation", {})
	if cfg.is_empty():
		p.append("%s: needs an animation block" % tag)
	if cfg.has("strike_body"):
		p.append_array(_validate_keys(tag + " strike_body", cfg["strike_body"], {"reach_m": "number", "drop_m": "number", "twist_deg": "number", "roll_deg": "number", "pitch_deg": "number"}))
	var required: Array[String] = ["stride_length", "bob_m"]
	if cfg.has("gaits"):
		required = []
		p.append_array(_validate_gaits(tag, cfg["gaits"]))
	if flying:
		required = ["flap_hz", "flap_hz_climb", "hover_bob_m", "bank_deg", "pitch_deg"]
	for key in required:
		if float(cfg.get(key, 0.0)) <= 0.0:
			p.append("%s: animation.%s must be greater than 0" % [tag, key])
	for key in cfg:
		if key == "gaits" or key == "strike_body":
			continue
		if key == "stand_pivot":
			if not _is_vec3(cfg[key]):
				p.append("%s: animation.stand_pivot must be [x, y, z]" % tag)
		elif not (cfg[key] is float or cfg[key] is int):
			p.append("%s: animation.%s must be a number" % [tag, key])
	if cfg.has("stand_pivot") != cfg.has("stand_pitch_deg"):
		p.append("%s: animation needs both stand_pivot and stand_pitch_deg, or neither" % tag)

	for part in parts:
		var ptag := "%s part '%s'" % [tag, part.get("id", "?")]
		var anim: Dictionary = part.get("anim", {})
		for key in anim:
			if not ["pivot", "walk", "gait", "ik", "flap", "aim", "stabilize", "look", "strike", "follow"].has(key):
				p.append("%s: unknown anim entry '%s'" % [ptag, key])
		if anim.has("aim") and not ["yaw", "pitch"].has(anim["aim"]):
			p.append("%s: anim.aim must be 'yaw' or 'pitch'" % ptag)
		if anim.has("look"):
			var look: Dictionary = anim["look"]
			if not (look.get("turn_deg") is float or look.get("turn_deg") is int) or float(look.get("turn_deg", 0.0)) <= 0.0:
				p.append("%s: look.turn_deg must be a number greater than 0" % ptag)
			for key in look:
				if not ["turn_deg", "share", "speed"].has(key):
					p.append("%s: unknown look setting '%s'" % [ptag, key])
		if anim.has("stabilize") and not (anim["stabilize"] is float or anim["stabilize"] is int):
			p.append("%s: anim.stabilize must be a number" % ptag)
		if anim.has("pivot") and not _is_vec3(anim["pivot"]):
			p.append("%s: anim.pivot must be [x, y, z]" % ptag)
		for motion_name in ["walk", "flap"]:
			if not anim.has(motion_name):
				continue
			# A flyer that can land walks on its feet, so it may have a walk motion too.
			var may_walk: bool = motion_name == "walk" and flying and mech.has("landing")
			if (motion_name == "walk") == flying and not may_walk:
				p.append("%s: a %s mech cannot use a '%s' motion" % [ptag, "flying" if flying else "ground", motion_name])
			var motion: Dictionary = anim[motion_name]
			if not ["x", "y", "z"].has(motion.get("axis", "")):
				p.append("%s: %s.axis must be x, y or z" % [ptag, motion_name])
			if not (motion.get("deg") is float or motion.get("deg") is int):
				p.append("%s: %s.deg must be a number" % [ptag, motion_name])
			for key in motion:
				if not ["axis", "deg", "phase", "offset_deg", "droop_deg", "rectify", "plant_length", "duty"].has(key):
					p.append("%s: unknown %s setting '%s'" % [ptag, motion_name, key])

		if anim.has("follow"):
			var follow: Variant = anim["follow"]
			if not follow is Dictionary:
				p.append("%s: anim.follow must be an object" % ptag)
			else:
				for key in follow:
					if not ["turn", "rise", "crouch", "hz", "damping"].has(key):
						p.append("%s: unknown follow setting '%s'" % [ptag, key])
					elif not (follow[key] is float or follow[key] is int):
						p.append("%s: follow.%s must be a number" % [ptag, key])
				if float(follow.get("hz", 1.0)) <= 0.0 or float(follow.get("damping", 0.5)) <= 0.0:
					p.append("%s: follow.hz and follow.damping must be greater than 0" % ptag)

		if anim.has("strike"):
			var strike: Dictionary = anim["strike"]
			var mounts: Array = []
			for mount in mech.get("mounts", []):
				mounts.append(mount.get("id", ""))
			if not mounts.has(strike.get("mount", "")):
				p.append("%s: strike.mount must be one of the mech's mount ids" % ptag)
			# The poses are one angle about "axis", or a rotation [x, y, z] (then axis isn't needed).
			var one_axis: bool = not (strike.has("keys") or strike.get("deg", 0.0) is Array or strike.get("windup_deg", 0.0) is Array)
			if one_axis and not ["x", "y", "z"].has(strike.get("axis", "")):
				p.append("%s: strike.axis must be x, y or z" % ptag)
			for key in strike:
				if not ["mount", "axis", "windup_deg", "deg", "lunge", "time", "lift_leg", "keys"].has(key):
					p.append("%s: unknown strike setting '%s'" % [ptag, key])
				elif key == "keys":
					p.append_array(_validate_keys(ptag + " strike", strike[key], {"deg": "vec3", "lunge": "number", "hit": "bool"}))
				elif key == "lunge":
					if not _is_vec3(strike[key]):
						p.append("%s: strike.lunge must be [x, y, z]" % ptag)
				elif key == "lift_leg":
					if not strike[key] is bool:
						p.append("%s: strike.lift_leg must be true or false" % ptag)
				elif key == "deg" or key == "windup_deg":
					if not (strike[key] is float or strike[key] is int or _is_vec3(strike[key])):
						p.append("%s: strike.%s must be a number or [x, y, z]" % [ptag, key])
				elif key != "mount" and key != "axis" and not (strike[key] is float or strike[key] is int):
					p.append("%s: strike.%s must be a number" % [ptag, key])

		# A chain of parents must end somewhere, not loop back on itself.
		var steps := 0
		var current: String = part.get("parent", "")
		while current != "" and steps <= parts.size():
			current = part_ids.get(current, {}).get("parent", "")
			steps += 1
		if steps > parts.size():
			p.append("%s: parent chain loops" % ptag)
	return p


## Checks a part's "visual" pieces.
static func _validate_visual(ptag: String, pieces: Variant) -> Array[String]:
	var p: Array[String] = []
	if not pieces is Array or (pieces as Array).is_empty():
		p.append("%s: visual must be a list of at least one piece" % ptag)
		return p
	for piece in pieces:
		if not piece is Dictionary:
			p.append("%s: every visual piece must be an object" % ptag)
			continue
		if piece.get("shape", "box") == "plate":
			var outline: Variant = piece.get("points")
			if not outline is Array or (outline as Array).size() < 3:
				p.append("%s: a plate piece needs points, at least three [x, y] pairs" % ptag)
			elif (outline as Array).any(func(point: Variant) -> bool: return not (point is Array and (point as Array).size() == 2)):
				p.append("%s: every plate point must be [x, y]" % ptag)
			if float(piece.get("thickness", 0.0)) <= 0.0:
				p.append("%s: a plate piece needs a thickness above 0" % ptag)
			if piece.has("holes"):
				if not piece["holes"] is Array:
					p.append("%s: plate holes must be a list" % ptag)
				else:
					for hole in piece["holes"]:
						var circle: bool = hole is Array and (hole as Array).size() == 3 and not hole[0] is Array
						var polygon: bool = hole is Array and (hole as Array).size() >= 3 and hole[0] is Array
						if not (circle or polygon):
							p.append("%s: a plate hole is [x, y, radius] or a list of [x, y] points" % ptag)
		elif not _is_vec3(piece.get("size")):
			p.append("%s: visual piece needs a size [x, y, z]" % ptag)
		if piece.has("pos") and not _is_vec3(piece["pos"]):
			p.append("%s: visual piece pos must be [x, y, z]" % ptag)
		if piece.has("rot_deg") and not _is_vec3(piece["rot_deg"]):
			p.append("%s: visual piece rot_deg must be [x, y, z]" % ptag)
		if not VISUAL_SHAPES.has(piece.get("shape", "box")):
			p.append("%s: visual piece shape must be one of %s" % [ptag, VISUAL_SHAPES])
		if not TONES.has(piece.get("tone", "")) and not ["metal", "black", "eye"].has(piece.get("tone", "")):
			p.append("%s: visual piece tone must be one of %s, metal, black or eye" % [ptag, TONES])
	return p


## The mech's gaits: each needs a name, the speed (share of top speed) it is used at, a stride
## length, and body curves; listed slowest first.
static func _validate_gaits(tag: String, gaits: Variant) -> Array[String]:
	var p: Array[String] = []
	if not gaits is Array or (gaits as Array).is_empty():
		p.append("%s: animation.gaits must be a list of gaits" % tag)
		return p
	var last := -1.0
	for gait in gaits:
		if not gait is Dictionary or str(gait.get("name", "")) == "" or float(gait.get("stride_length", 0.0)) <= 0.0:
			p.append("%s: every gait needs a name and a stride_length above 0" % tag)
			continue
		if float(gait.get("speed", -1.0)) <= last:
			p.append("%s: gaits must be listed slowest first (speed going up)" % tag)
		last = float(gait.get("speed", -1.0))
		var legs: Variant = gait.get("legs", {})
		if not legs is Dictionary or (not (legs as Dictionary).is_empty() and not (float(legs.get("duty", 0.0)) > 0.0 and float(legs.get("duty", 0.0)) < 1.0 and legs.get("touchdown") is Dictionary)):
			p.append("%s: gait %s legs need a duty between 0 and 1 and touchdown times" % [tag, gait["name"]])
		for curl in ["curl_front", "curl_hind"]:
			if legs is Dictionary and legs.has(curl) and not _is_keys(legs[curl]):
				p.append("%s: gait %s legs.%s must be keys" % [tag, gait["name"], curl])
		for key in gait.get("body", {}):
			var value: Variant = gait["body"][key]
			if not ["bob", "pitch", "roll", "yaw", "drop"].has(key):
				p.append("%s: gait %s has an unknown body curve '%s'" % [tag, gait["name"], key])
			elif not (value is float or value is int or _is_keys(value)):
				p.append("%s: gait %s body.%s must be a number or keys" % [tag, gait["name"], key])
	return p


## Keyframes: [[time from 0 to 1, value], ...] in time order.
## Strike keys: [{"t": 0..1 rising, "ease": "snap" or "smooth", and `fields` (name -> "vec3",
## "number" or "bool")}, ...].
static func _validate_keys(tag: String, keys: Variant, fields: Dictionary) -> Array[String]:
	var p: Array[String] = []
	if not keys is Array or (keys as Array).is_empty():
		return ["%s: keys must be a list of poses" % tag]
	var last := 0.0
	for key: Variant in keys:
		if not key is Dictionary:
			p.append("%s: each key must be {\"t\": ...}" % tag)
			continue
		var t: Variant = key.get("t", null)
		if not (t is float or t is int) or float(t) <= last or float(t) >= 1.0:
			p.append("%s: key t must rise, between 0 and 1 (got %s)" % [tag, str(t)])
		else:
			last = float(t)
		for field: String in key:
			if field == "t":
				continue
			if field == "ease":
				if not ["snap", "smooth"].has(key[field]):
					p.append("%s: key ease must be snap or smooth" % tag)
				continue
			match fields.get(field, ""):
				"vec3":
					if not _is_vec3(key[field]):
						p.append("%s: key %s must be [x, y, z]" % [tag, field])
				"number":
					if not (key[field] is float or key[field] is int):
						p.append("%s: key %s must be a number" % [tag, field])
				"bool":
					if not key[field] is bool:
						p.append("%s: key %s must be true or false" % [tag, field])
				_:
					p.append("%s: unknown key setting '%s'" % [tag, field])
	return p


static func _is_keys(value: Variant) -> bool:
	if not value is Array or (value as Array).is_empty():
		return false
	var last := -1.0
	for key in value:
		if not (key is Array and (key as Array).size() == 2 and (key[0] is float or key[0] is int) and (key[1] is float or key[1] is int)):
			return false
		if float(key[0]) < 0.0 or float(key[0]) >= 1.0 or float(key[0]) <= last:
			return false
		last = float(key[0])
	return true


static func _is_vec3(value: Variant) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for n in value:
		if not (n is float or n is int):
			return false
	return true
