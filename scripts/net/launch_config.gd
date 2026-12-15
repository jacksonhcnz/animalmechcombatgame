class_name LaunchConfig
extends RefCounted
## How this run was started: the menu, a dedicated server, a listen server, or a client.
## The menu fills it in; a command line can fill it in directly, which is how a dedicated
## server on a VPS is started:
##
##   godot --headless --path . -- --server --port=7777 --ruleset=standard --max-players=2
##
## The Linux server build (tools/build_linux_server.sh) is a server on its own: run it with no
## options and it serves, headless, with the defaults (see server/README.md).
##
## Options: --server (dedicated, no player), --host (listen server, you play too),
## --join=ADDRESS[:PORT], --port=N, --ruleset=ID, --name=PILOT, --mech=ID,
## --max-players=N, --server-name=TEXT, --practice=1|2|3 (play offline against computer pilots, that many a side) and --bot-level=easy|normal|hard, --map=ID (a server's or a practice match's map in place of its ruleset's own: mesa_basin,
## crater_town or cliff_falls), and for a dedicated server's web page --web-port=N,
## --web-bind=ADDRESS, --web-root=FOLDER (the game to play in a browser; play/ next to the server unless set), --browser-port=N (the TCP port browsers join on; the game port unless set), --admin-password=TEXT,
## --data-dir=FOLDER (where a dedicated server keeps weapon XP; data/ next to it unless set) and
## --weapon-upgrades=on|off (off: everyone fights with plain weapons, XP still counts), and --primary=ID --secondary=ID --equipment=ID --perk=ID.
## A joining game takes --password=TEXT.
##
## Hosting settings (HostSettings; a server given any of these runs with the host settings, with
## the defaults for the rest): --password=TEXT, --mode=teams|ffa, --rules=standard|hardcore|arcade,
## --maps=ID,ID,... (the rotation; "all" for every map), --rotation=in_order|shuffle|vote,
## --best-of=1|3|5|7|9, --round-time=SECONDS, --bots=on|off, --bot-level=easy|normal|hard,
## --friendly-fire=on|off, --lives=one|respawn, --teams=auto|choose, --guns=loot|standard, --lan=on|off and
## --idle-kick=SECONDS (0: never). --server-name, --max-players and --map count towards them too.

const SERVER := "server"
const HOST := "host"
const CLIENT := "client"
## An offline match against computer pilots: no network at all.
const PRACTICE := "practice"

static var mode: String = ""
static var address: String = "127.0.0.1"
static var port: int = NetProtocol.DEFAULT_PORT
static var ruleset_id: String = "standard"
static var server_name: String = "Animal Mech Combat server"
static var player_name: String = "Pilot"
## True when --name= was given, so the name saved in settings does not replace it.
static var name_from_args: bool = false
static var mech_id: String = "lion"
## The four loadout slots (primary, secondary, equipment, perk) as item ids.
static var loadout: Dictionary = {}
static var max_players: int = 2
## Practice matches: pilots on each side (1 is 1v1, 3 is 3v3) and how sharp the computer pilots are.
static var team_size: int = 1
static var bot_level: String = ""
## Practice matches: the map to play on ("" keeps the ruleset's own: the open field).
static var map: String = ""
## A dedicated server's web page: the TCP port it is served on (0: none), the address it listens
## on ("*" for every network) and the password for its admin controls ("" turns them off). The
## password can also come from the AMC_ADMIN_PASSWORD environment variable.
static var web_port: int = 0
static var web_bind: String = "*"
static var admin_password: String = ""
## Where the Web export of the game is, for the web page to serve so people can play in a browser:
## "" for the default, the play/ folder next to the server.
static var web_root: String = ""
## The TCP port the game in a web browser joins on (WebSocket): 0 for the same number as `port`.
static var browser_port: int = 0
## Where a dedicated server keeps its weapon XP ("" for data/ next to the server), and whether the
## weapon upgrades pilots have earned are used in its matches (XP is earned either way).
static var data_dir: String = ""
static var weapon_upgrades: bool = true
## The password typed to join a game ("" for none).
static var join_password: String = ""
## The host's settings for a server or a hosted match (HostSettings), or {} to run without them.
static var host: Dictionary = {}
## A story-mode match (Career): the fixture being played, with its "roster" of computer pilots.
## Empty for every other kind of match.
static var career: Dictionary = {}
## Host settings given on the command line, before they are made whole.
static var _host_args: Dictionary = {}


## Reads the command line. Returns true if it asked for a server, a host or a join.
static func from_args(args: PackedStringArray) -> bool:
	mode = ""
	_host_args = {}
	host = {}
	for arg in args:
		if _host_arg(arg):
			continue
		if arg == "--server":
			mode = SERVER
		elif arg == "--host":
			mode = HOST
		elif arg.begins_with("--practice="):
			mode = PRACTICE
			team_size = clampi(int(arg.trim_prefix("--practice=")), 1, 3)
			ruleset_id = "practice_match"
		elif arg.begins_with("--map="):
			map = arg.trim_prefix("--map=")
		elif arg.begins_with("--bot-level="):
			bot_level = arg.trim_prefix("--bot-level=")
		elif arg.begins_with("--join="):
			mode = CLIENT
			var target := arg.trim_prefix("--join=")
			if "://" in target:
				address = target  # ws://host:port, joining over WebSocket as the browser game does
			elif ":" in target:
				address = target.get_slice(":", 0)
				port = int(target.get_slice(":", 1))
			else:
				address = target
		elif arg.begins_with("--port="):
			port = int(arg.trim_prefix("--port="))
		elif arg.begins_with("--ruleset="):
			ruleset_id = arg.trim_prefix("--ruleset=")
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
			name_from_args = true
		elif arg.begins_with("--mech="):
			mech_id = arg.trim_prefix("--mech=")
			if mech_id == "hawk":
				mech_id = "pterodactyl"  # its old id
		elif arg.begins_with("--primary="):
			loadout["primary"] = arg.trim_prefix("--primary=")
		elif arg.begins_with("--secondary="):
			loadout["secondary"] = arg.trim_prefix("--secondary=")
		elif arg.begins_with("--equipment="):
			loadout["equipment"] = arg.trim_prefix("--equipment=")
		elif arg.begins_with("--perk="):
			loadout["perk"] = arg.trim_prefix("--perk=")
		elif arg.begins_with("--max-players="):
			max_players = clampi(int(arg.trim_prefix("--max-players=")), 2, NetProtocol.MAX_PLAYERS)
		elif arg.begins_with("--server-name="):
			server_name = arg.trim_prefix("--server-name=")
		elif arg.begins_with("--web-port="):
			web_port = clampi(int(arg.trim_prefix("--web-port=")), 0, 65535)
		elif arg.begins_with("--web-bind="):
			web_bind = arg.trim_prefix("--web-bind=")
		elif arg.begins_with("--browser-port="):
			browser_port = clampi(int(arg.trim_prefix("--browser-port=")), 0, 65535)
		elif arg.begins_with("--web-root="):
			web_root = arg.trim_prefix("--web-root=")
		elif arg.begins_with("--data-dir="):
			data_dir = arg.trim_prefix("--data-dir=")
		elif arg.begins_with("--weapon-upgrades="):
			weapon_upgrades = not ["off", "0", "false", "no"].has(arg.trim_prefix("--weapon-upgrades=").to_lower())
		elif arg.begins_with("--admin-password="):
			admin_password = arg.trim_prefix("--admin-password=")
	if admin_password == "":
		admin_password = OS.get_environment("AMC_ADMIN_PASSWORD")
	# The dedicated server build has nothing else to be.
	if mode == "" and OS.has_feature("dedicated_server"):
		mode = SERVER
	# Host settings once it's known this is a server (the server build only learns that just above).
	if mode == SERVER and OS.get_environment("AMC_GAME_PASSWORD") != "" and not _host_args.has("password"):
		_host_args["password"] = OS.get_environment("AMC_GAME_PASSWORD")
	if (mode == SERVER or mode == HOST) and not _host_args.is_empty():
		host = host_from_args()
	return mode != ""


## Reads one hosting option (see the class notes). Returns true if it was one.
static func _host_arg(arg: String) -> bool:
	if not (arg.begins_with("--") and "=" in arg):
		return false
	var key := arg.get_slice("=", 0).trim_prefix("--")
	var value := arg.substr(arg.find("=") + 1)
	var on := not ["off", "0", "false", "no"].has(value.to_lower())
	match key:
		"password":
			# A server's password (for hosting) or the one to join with: whichever this run is.
			_host_args["password"] = value
			join_password = value
		"mode", "rules", "rotation", "lives", "teams", "guns":
			_host_args[key] = value
		"maps":
			_host_args["maps"] = [] if value.to_lower() == "all" else Array(value.split(",", false)).map(func(id: String) -> String: return id.strip_edges())
		"best-of":
			_host_args["best_of"] = int(value)
		"round-time":
			_host_args["round_time"] = int(value)
		"idle-kick":
			_host_args["idle_kick"] = int(value)
		"bots":
			_host_args["bots"] = on
		"friendly-fire":
			_host_args["friendly_fire"] = on
		"lan":
			_host_args["lan_visible"] = on
		_:
			return false
	return true


## The host settings from the command line: what was given, with --server-name, --max-players,
## --map, --ruleset and --bot-level filling in what wasn't, and the defaults for the rest.
static func host_from_args() -> Dictionary:
	var settings := HostSettings.defaults()
	settings["server_name"] = server_name if server_name != "Animal Mech Combat server" else ""
	settings["max_players"] = max_players
	if bot_level != "":
		settings["bot_level"] = bot_level
	var base := GameData.get_entry("rulesets", ruleset_id)
	if int(base.get("best_of", 0)) > 0:
		settings["mode"] = "teams"
		settings["best_of"] = int(base["best_of"])
	elif not base.is_empty():
		settings["mode"] = "ffa"
		settings["rules"] = ruleset_id
	if map != "":
		settings["maps"] = [map]
	settings.merge(_host_args, true)
	return HostSettings.clean(settings)


## The TCP port browser players join on: --browser-port, or the game port's number.
static func browser_game_port() -> int:
	return browser_port if browser_port > 0 else port


## The folder of the game to play in a web browser: --web-root, or play/ next to the server.
static func game_folder() -> String:
	if web_root != "":
		return web_root
	return OS.get_executable_path().get_base_dir().path_join("play")
