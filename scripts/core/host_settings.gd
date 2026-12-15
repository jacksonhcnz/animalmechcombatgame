class_name HostSettings
extends RefCounted
## How a hosted match is run: the host screen's choices (HostMenu), or a dedicated server's
## (server.cfg, through LaunchConfig). NetSession.start_server applies them.
##
## A plain dictionary with every key in DEFAULTS; `clean` makes any dictionary into one. The host
## screen remembers the last settings used and any number of named presets, in
## user://host_settings.json: {"last": {...}, "presets": {"name": {...}}}.

const DEFAULTS := {
	## "" means "<pilot name>'s Game".
	"server_name": "",
	## "" for none.
	"password": "",
	"max_players": 6,
	## "teams": two teams play rounds (one map is a best-of match). "ffa": everyone for themselves,
	## one timed match per map.
	"mode": "teams",
	## The ruleset the systems come from: standard, hardcore or arcade.
	"rules": "standard",
	## Map ids in the order they are played; empty means every built-in map.
	"maps": [],
	## "in_order", "shuffle", or "vote" (the pilots vote for the next map at the end of a match).
	"rotation": "in_order",
	## Rounds per map in team mode: the match on a map is best of this many.
	"best_of": 5,
	## Seconds per round (team mode) or per match (free-for-all).
	"round_time": 300,
	## Computer pilots fill the empty seats, and leave as people join.
	"bots": true,
	"bot_level": "normal",
	"friendly_fire": false,
	## "loot": pilots bring guns from their lockers and find more after each match (LockerStore).
	## "standard": everyone picks from the same standard guns.
	"guns": "loot",
	## Team mode: "one" life per round, or "respawn" (the round then goes to the team with more
	## kills when time runs out). Free-for-all always respawns.
	"lives": "one",
	## "auto": the game keeps the teams level. "choose": pilots pick their team between rounds.
	"teams": "auto",
	## Answer LAN scans (off: join by address only).
	"lan_visible": true,
	## Kick a pilot who does nothing for this many seconds while their mech is in play (0: never).
	"idle_kick": 300,
}

const MODES: Array[String] = ["teams", "ffa"]
const RULES: Array[String] = ["standard", "hardcore", "arcade"]
const ROTATIONS: Array[String] = ["in_order", "shuffle", "vote"]
const BEST_OF: Array[int] = [1, 3, 5, 7, 9]
const ROUND_TIMES: Array[int] = [120, 180, 300, 480, 600, 900]
const LIVES: Array[String] = ["one", "respawn"]
const TEAMS: Array[String] = ["auto", "choose"]
const GUNS: Array[String] = ["loot", "standard"]
const IDLE_KICKS: Array[int] = [0, 120, 300, 600]
const BOT_LEVELS: Array[String] = ["easy", "normal", "hard"]
const MIN_PLAYERS := 2
## How many maps a vote offers.
const VOTE_CHOICES := 3

static var path: String = SaveDir.file("host_settings.json")


static func defaults() -> Dictionary:
	return DEFAULTS.duplicate(true)


## The server name to use: the one set, or "<pilot>'s Game".
static func server_name_for(settings: Dictionary, pilot_name: String) -> String:
	var name := str(settings.get("server_name", "")).strip_edges()
	return name if name != "" else "%s's Game" % (pilot_name if pilot_name.strip_edges() != "" else "Pilot")


## Every map a host can put in the rotation: the built-in maps, then the ones made in the editor.
static func all_maps(include_custom: bool = true) -> Array[String]:
	var ids := GameData.ids("maps")
	if include_custom:
		for id in MapStore.ids():
			if not ids.has(id):
				ids.append(id)
	return ids


## The maps a match will rotate through: the chosen ones that exist, or every built-in map.
static func rotation_maps(settings: Dictionary) -> Array[String]:
	var chosen: Array[String] = []
	for id: Variant in settings.get("maps", []):
		if not GameData.get_entry("maps", str(id)).is_empty() and not chosen.has(str(id)):
			chosen.append(str(id))
	return chosen if not chosen.is_empty() else all_maps(false)


static func map_name(id: String) -> String:
	var entry := GameData.get_entry("maps", id)
	return str(entry.get("name", entry.get("display_name", id.replace("custom_", "").capitalize())))


## Any dictionary as a whole, valid settings dictionary (unknown keys dropped, bad values replaced
## by the defaults, numbers kept in range).
static func clean(raw: Variant) -> Dictionary:
	var settings := defaults()
	if not raw is Dictionary:
		return settings
	settings["server_name"] = str(raw.get("server_name", "")).strip_edges().strip_escapes().left(48)
	settings["password"] = str(raw.get("password", "")).strip_edges().left(32)
	var players: Variant = raw.get("max_players", 6)
	settings["max_players"] = clampi(int(players) if (players is int or players is float) else 6, MIN_PLAYERS, NetProtocol.MAX_PLAYERS)
	for pair in [["mode", MODES], ["rules", RULES], ["rotation", ROTATIONS], ["lives", LIVES], ["teams", TEAMS], ["bot_level", BOT_LEVELS], ["guns", GUNS]]:
		var value := str(raw.get(pair[0], DEFAULTS[pair[0]]))
		settings[pair[0]] = value if (pair[1] as Array).has(value) else DEFAULTS[pair[0]]
	for pair in [["best_of", BEST_OF], ["round_time", ROUND_TIMES], ["idle_kick", IDLE_KICKS]]:
		var value: Variant = raw.get(pair[0], DEFAULTS[pair[0]])
		var number := int(value) if (value is int or value is float or (value is String and str(value).is_valid_int())) else -1
		settings[pair[0]] = number if (pair[1] as Array).has(number) else DEFAULTS[pair[0]]
	for key in ["bots", "friendly_fire", "lan_visible"]:
		var value: Variant = raw.get(key, DEFAULTS[key])
		settings[key] = bool(value) if (value is bool or value is int or value is float) else DEFAULTS[key]
	var maps: Array = []
	var raw_maps: Variant = raw.get("maps", [])
	if raw_maps is Array:
		for id: Variant in raw_maps:
			var map_id := str(id).left(64)
			if not maps.has(map_id) and maps.size() < 32:
				maps.append(map_id)
	settings["maps"] = maps
	return settings


## The ruleset a match is played under: the rules' systems, with these settings on top, on the
## first map of the rotation.
static func ruleset(settings: Dictionary) -> Ruleset:
	var rules := Ruleset.load_id(str(settings["rules"]))
	rules.id = str(settings["rules"])
	rules.match_time = float(settings["round_time"])
	rules.friendly_fire = bool(settings["friendly_fire"])
	var rules_name := str(GameData.get_entry("rulesets", str(settings["rules"])).get("display_name", "Standard"))
	if settings["mode"] == "teams":
		rules.best_of = int(settings["best_of"])
		rules.swap_ends = true
		rules.one_life = settings["lives"] == "one"
		rules.display_name = "Teams" + ("" if rules_name == "Standard" else " (%s)" % rules_name)
	else:
		rules.best_of = 0
		rules.swap_ends = false
		rules.one_life = false
		rules.display_name = "Free-for-all" + ("" if rules_name == "Standard" else " (%s)" % rules_name)
	rules.map = rotation_maps(settings)[0] if not rotation_maps(settings).is_empty() else "field"
	return rules


# ------------------------------------------------------------------ saved settings and presets

static func _file() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"last": {}, "presets": {}}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return {"last": {}, "presets": {}}
	return {"last": parsed.get("last", {}) if parsed.get("last") is Dictionary else {}, "presets": parsed.get("presets", {}) if parsed.get("presets") is Dictionary else {}}


static func _write(data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "\t"))


## The settings used last time (or the defaults).
static func last() -> Dictionary:
	return clean(_file()["last"])


static func save_last(settings: Dictionary) -> void:
	var data := _file()
	data["last"] = clean(settings)
	_write(data)


static func preset_names() -> Array[String]:
	var names: Array[String] = []
	for name in _file()["presets"]:
		names.append(str(name))
	names.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return names


static func preset(name: String) -> Dictionary:
	return clean(_file()["presets"].get(name, {}))


static func save_preset(name: String, settings: Dictionary) -> String:
	var clean_name := name.strip_edges().strip_escapes().left(32)
	if clean_name == "":
		return ""
	var data := _file()
	data["presets"][clean_name] = clean(settings)
	_write(data)
	return clean_name


static func delete_preset(name: String) -> void:
	var data := _file()
	data["presets"].erase(name)
	_write(data)
