class_name NetSession
extends Node
## One multiplayer session. The same script runs on every machine:
##
## - On a server (dedicated, or a player hosting) it owns the real mechs. It reads the
##   pilots' inputs, runs the physics and the shooting, decides every hit and runs a timed
##   match with respawns and scores. Clients cannot decide any of that.
## - On a client it holds display copies of the mechs. It sends the local pilot's inputs,
##   moves the copies from the server's snapshots (blended between two snapshots, 0.1 s in
##   the past) and applies the damage events the server reports.
##
## There is no client-side prediction yet: the local mech also moves by snapshot. That is the
## first stage of the netcode (see the design notes); prediction and lag compensation come later.
##
## All remote calls live here, because both ends must have the same node at the same path
## with the same remote calls.

signal joined
signal rejected(reason: String)
signal disconnected(reason: String)
signal match_changed
## A client has been told the ruleset, so it knows which map to build.
signal world_ready(rules: Ruleset)
## A teammate of the pilot here said something over the radio: {"name", "text", "kind"}, and where
## the enemy they're talking about is ("enemy_at"), if it's about one.
signal radio_heard(line: Dictionary)
## A call from the voice menu couldn't be made, and why.
signal voice_failed(reason: String)
## The map changed (rotation): the scene builds the new one. Both the server and its clients.
signal map_changed(rules: Ruleset)
## The pilot here got loot, or their gun locker changed.
signal locker_changed

enum Phase { WAITING, COUNTDOWN, ACTIVE, FINISHED, ROUND_OVER }

## One connected pilot, on the server.
class Slot extends RefCounted:
	var peer: int = 0
	var pilot_name: String = ""
	var mech_id: String = ""
	var loadout: Dictionary = {}
	## The colour worn in individual matches.
	var paint: String = ""
	## The pilot's scheme for each of their mechs ({mech id: scheme}), so a change of mech keeps
	## its own paint; `paint` is the fallback (and what older games send).
	var paints: Dictionary = {}
	var team: int = 1
	var spawn_index: int = 0
	var mech: Mech
	var kills: int = 0
	var deaths: int = 0
	var respawn_left: float = -1.0
	var is_local: bool = false
	## Story mode: the wear this pilot's mech starts every round with ({part: 0..1}).
	var condition: Dictionary = {}
	## Story mode: the mech's part upgrade levels ({"armour": 2, ...}; PartUpgrades).
	var upgrades: Dictionary = {}
	## Online loot: the locker guns on the mech ({slot: Guns record}), and how long this match the pilot
	## has been in the fight (loot is for those there for at least half of it).
	var loot: Dictionary = {}
	var fought: float = 0.0
	var locker_at: int = -100000
	## A computer pilot; null for a person.
	var pilot: AiPilot
	## Pressed Ready in the break between rounds.
	var ready: bool = false
	## When they last called something from the voice menu (milliseconds).
	var voice_at: int = -100000
	## The hash of the pilot's key (PlayerKey), which their weapon XP is filed under; "" for none
	## (computer pilots, or a key that was replaced by a newer one).
	var key_hash: String = ""
	## The pilot's stats as their game sent them on joining, plus what has happened since (shown to
	## everyone here; kept only while they're connected), and the changes not yet sent to them.
	var stats: Dictionary = {}
	var stats_pending: Dictionary = {}
	## Idle kick: the last controls this pilot sent, and how long they've been the same.
	var last_input: Array = []
	var idle_for: float = 0.0

var is_server: bool = false
var rules: Ruleset
var server_name: String = ""
var max_players: int = 2
var port: int = NetProtocol.DEFAULT_PORT
var mechs_root: Node3D
## The ground of a terrain map, for putting back a mech that has somehow got under it.
var _ground: Canyon.Grid
var _ground_map: String = ""
## How far under the ground a mech must be before it is put back on top (metres): well below
## anything a tunnel or a dip in the ground could explain.
const FALLEN_DEPTH := 12.0
var hud: Hud
var controller: PlayerController
var phase: Phase = Phase.WAITING
var time_left: float = 0.0
## [[peer, name, kills, deaths], ...]
var scores: Array = []
## The stats of every pilot here, as their games sent them, for the stats board in the pause menu:
## [[peer, name, stats], ...] (StatsStore records; computer pilots have none).
var pilot_stats: Array = []
## Every vote cast so far (map ids), for the vote panel, and each pilot's team (peer -> team).
var vote_counts: Array = []
var teams: Dictionary = {}
var result_text: String = ""
## Round matches: which round it is (1 for the first) and how many rounds each team has won.
var round_number: int = 0
var team_wins: Array = [0, 0]
## A story-mode match (see start_offline): it ends after one match, and nothing crosses to online play.
var career: bool = false
## What the two teams are called on screen (story mode names them after the real teams).
var team_names: Array = ["Team 1", "Team 2"]
## Story mode: the lowest each part of the local pilot's mech got to in the match ({part: 0..1}),
## the damage that carries over to the next match.
var career_wear: Dictionary = {}
var local_mech: Mech
var my_id: int = 0
var connected: bool = false

var _slots: Dictionary = {}
var _phase_left: float = 0.0
var _snapshot_timer: float = 0.0
var _clock: float = 0.0
var _next_spawn_index: int = 0
var _responder: LanDiscovery.Responder
# Client side.
var _render_time: float = 0.0
var _have_clock: bool = false
var _display_mechs: Dictionary = {}
var _buffers: Dictionary = {}
var _pilot_name: String = ""
var _mech_choice: String = ""
var _loadout_choice: Dictionary = {}
## Display copies of the server's projectiles, by id (clients only).
var _shots: Dictionary = {}
## Tests only: pretend to have a different balance version.
var test_balance: int = -1
## Whether the weapon upgrades pilots have earned are used in this server's matches (XP is earned
## either way). A dedicated server takes it from --weapon-upgrades.
var upgrades_enabled: bool = true
## Clients: the server joined, as the weapon XP it sends is remembered under (XpProgress).
var server_label: String = ""
## Whether this match is played with guns from the pilots' lockers, and gives loot (HostSettings "guns").
var loot: bool = false
## What the pilot here got at the end of the last match (LockerStore.reward), {} once the next starts.
var loot_found: Dictionary = {}
## What the server said about the last thing done in the locker.
var locker_note: String = ""
var _fight_clock: float = 0.0
## Weapon XP gained this session by the local pilot, for tests and the HUD: [[weapon, xp, kind], ...].
var xp_events: Array = []


# ---------------------------------------------------------------- starting

## Starts a server. With `local_player` (a dictionary with "name", "mech" and optionally "loadout") the machine
## also plays, as a listen server; without it the server is dedicated.
## Returns an Error code.
## The TCP port browser players join a server on (0: the same number as the game port).
var browser_port := 0

## The host's settings (HostSettings), or {} for a server started without them (tests, practice).
var host: Dictionary = {}
## "" for none.
var password: String = ""
## The maps in rotation, in playing order, and which is being played.
var rotation: Array[String] = []
var rotation_index: int = 0
## Team mode with "choose": pilots pick their team between rounds (everyone learns it on joining).
var team_choice: bool = false
## At the end of a match with "vote" rotation: the maps on offer, and each pilot's vote (peer -> map).
var vote_options: Array = []
var votes: Dictionary = {}
## What the next map will be (shown at the end of a match), "" while a vote decides it.
var next_map: String = ""
## Team kills this round, for team rounds with respawns (the round goes to the team with more).
var round_kills: Array = [0, 0]
var _next_bot := -1
const BOT_NAMES: Array[String] = ["Ash", "Briar", "Cinder", "Dusk", "Ember", "Flint", "Gale", "Hollow"]


func start_server(port: int, ruleset_id: String, name_text: String, players: int, local_player: Dictionary = {}, map_id: String = "", settings: Dictionary = {}) -> int:
	is_server = true
	self.port = port
	server_name = name_text
	max_players = clampi(players, 2, NetProtocol.MAX_PLAYERS)
	if not settings.is_empty():
		_use_host_settings(settings, str(local_player.get("name", "")))
	elif GameData.get_entry("rulesets", ruleset_id).is_empty():
		push_error("Unknown ruleset '%s'" % ruleset_id)
		return ERR_DOES_NOT_EXIST
	else:
		rules = Ruleset.load_id(ruleset_id)
	if settings.is_empty() and map_id != "" and map_id != rules.map:
		if map_id != "field" and GameData.get_entry("maps", map_id).is_empty():
			push_error("Unknown map '%s'" % map_id)
			return ERR_DOES_NOT_EXIST
		rules.map = map_id
		if map_id != "field":
			# The maps are a long way across, so a round gets longer.
			rules.match_time = maxf(rules.match_time, 300.0)

	# Desktop players over ENet (UDP) and browser players over WebSocket (TCP), on the same port.
	var peer := MixedPeer.new()
	var clients := max_players - (1 if not local_player.is_empty() else 0)
	var error := peer.create_server(port, clients, browser_port)
	if error != OK:
		return error
	if not peer.web_ok:
		log_event("Could not listen for browser players on TCP port %d (is it in use?)" % (browser_port if browser_port > 0 else port))
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_disconnected.connect(_on_peer_left)

	if bool(host.get("lan_visible", true)):
		_responder = LanDiscovery.Responder.new()
		_responder.info_provider = _discovery_info
		add_child(_responder)
		_responder.start()

	if not local_player.is_empty():
		my_id = 1
		var slot := _add_slot(1, str(local_player["name"]), str(local_player["mech"]))
		slot.key_hash = PlayerKey.my_hash()
		_set_loadout(slot, XpProgress.with_upgrades(_as_dict(local_player.get("loadout", {}))))
		slot.paint = str(local_player.get("paint", ""))
		slot.paints = _clean_paints(local_player.get("paints", {}))
		slot.is_local = true
		slot.stats = StatsStore.mine()
		_spawn_mech(slot, _start_index(slot))
	connected = true
	_set_phase(Phase.WAITING)
	return OK


## Takes the host's settings (HostSettings): name, password, size, rules, map rotation, bots...
func _use_host_settings(settings: Dictionary, pilot_name: String) -> void:
	host = HostSettings.clean(settings)
	server_name = HostSettings.server_name_for(host, pilot_name)
	password = str(host["password"])
	max_players = int(host["max_players"])
	rules = HostSettings.ruleset(host)
	rotation = HostSettings.rotation_maps(host)
	if host["rotation"] == "shuffle":
		rotation.shuffle()
	rotation_index = 0
	rules.map = rotation[0] if not rotation.is_empty() else "field"
	team_choice = host["mode"] == "teams" and host["teams"] == "choose"
	loot = host["guns"] == "loot"


## Starts an offline match against computer pilots: no network, just this machine. `team_size` is
## how many fly on each side (the player is on team 1), `level` how sharp the computer pilots are.
## A `roster` makes it a story-mode (Career) match: those pilots instead of random ones,
## [{"name", "mech", "team", "level", "loadout"}, ...], and nothing earned or counted crosses over
## to online play (no weapon XP or upgrades, no player stats).
func start_offline(ruleset_id: String, local_player: Dictionary, team_size: int, level: String = "", map_id: String = "", roster: Array = []) -> int:
	is_server = true
	career = not roster.is_empty()
	server_name = "Practice"
	team_size = clampi(team_size, 1, 3)
	max_players = team_size * 2
	if GameData.get_entry("rulesets", ruleset_id).is_empty():
		push_error("Unknown ruleset '%s'" % ruleset_id)
		return ERR_DOES_NOT_EXIST
	rules = Ruleset.load_id(ruleset_id)
	var grid: Canyon.Grid
	if map_id != "" and map_id != "field":
		if GameData.get_entry("maps", map_id).is_empty():
			push_error("Unknown map '%s'" % map_id)
			return ERR_DOES_NOT_EXIST
		rules.map = map_id
		# The canyon is a long way across, so a round gets longer.
		rules.match_time = maxf(rules.match_time, 300.0)
		grid = Canyon.grid_for(Canyon.load_map(map_id))
	my_id = 1
	var me := _add_slot(1, str(local_player["name"]), str(local_player["mech"]))
	me.key_hash = PlayerKey.my_hash()
	var loadout := _as_dict(local_player.get("loadout", {}))
	_set_loadout(me, loadout if career else XpProgress.with_upgrades(loadout))
	me.paint = str(local_player.get("paint", ""))
	me.paints = _clean_paints(local_player.get("paints", {}))
	me.is_local = true
	me.stats = {} if career else StatsStore.mine()
	if career:
		me.team = 1
		me.condition = _as_dict(local_player.get("condition", {}))
		career_wear = me.condition.duplicate()
		me.upgrades = _as_dict(local_player.get("upgrades", {}))
		for i in roster.size():
			var entry: Dictionary = roster[i]
			var bot := _add_slot(-(i + 1), str(entry["name"]), str(entry["mech"]))
			bot.team = int(entry["team"])
			bot.loadout = Loadout.complete(entry.get("loadout", {}), str(entry["mech"]))
			if Loadout.options("equipment", str(entry["mech"])).has("air_bomb") and bot.loadout["equipment"] == "none":
				bot.loadout["equipment"] = "air_bomb"
			bot.pilot = AiPilot.new(str(entry.get("level", level)))
			bot.pilot.grid = grid
			# Story-mode pilots pay for their own repairs, so they look after their mechs (a cocky
			# teammate less so), and your teammates may be under your orders.
			bot.pilot.careful = bool(entry.get("careful", true))
			bot.pilot.order = str(entry.get("order", ""))
			bot.pilot.personality = str(entry.get("personality", ""))
			bot.pilot.chemistry = int(entry.get("chemistry", 0))
			_give_mind(bot, str(entry.get("level", level)), entry)
			bot.upgrades = _as_dict(entry.get("upgrades", {}))
			bot.paint = str(entry.get("paint", ""))
	var names := ["Ash", "Briar", "Cinder", "Dusk", "Ember"]
	var mechs := GameData.ids("mechs")
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in (0 if career else max_players - 1):
		var mech_id := mechs[rng.randi() % mechs.size()]
		var slot := _add_slot(-(i + 1), "Bot %s" % names[i], mech_id)
		slot.loadout = Loadout.default_loadout()
		# A computer pterodactyl takes its Air Bomb (equipment only it can carry).
		if Loadout.options("equipment", mech_id).has("air_bomb"):
			slot.loadout["equipment"] = "air_bomb"
		slot.pilot = AiPilot.new(level)
		slot.pilot.grid = grid
		_give_mind(slot, level)
	# Each side starts together, on opposite sides of the ring.
	var next := {1: 0, 2: 0}
	var places := {1: [0, 1, 7], 2: [4, 5, 3]}
	for slot: Slot in _slots.values():
		slot.spawn_index = places[slot.team][next[slot.team]]
		next[slot.team] += 1
	connected = true
	_set_phase(Phase.WAITING)
	return OK


## Starts a client and connects. The result arrives as the `joined`, `rejected` or
## `disconnected` signal. Returns an Error code for an immediate failure.
func start_client(address: String, port: int, pilot_name: String, mech_id: String, loadout: Dictionary = {}) -> int:
	is_server = false
	_pilot_name = pilot_name
	_mech_choice = mech_id
	_loadout_choice = XpProgress.with_upgrades(loadout)
	server_label = label_for(address)
	var peer: MultiplayerPeer
	var error: Error
	# A web browser cannot use UDP, so the game in a browser joins over WebSocket (TCP, same port).
	if OS.has_feature("web") or address.begins_with("ws://") or address.begins_with("wss://"):
		var socket := WebSocketMultiplayerPeer.new()
		var url := address
		if not "://" in address:
			var host := "[%s]" % address if ":" in address else address
			# A page loaded over HTTPS may only open secure sockets.
			var secure := OS.has_feature("web") and str(JavaScriptBridge.eval("window.location.protocol", true)) == "https:"
			url = "%s://%s:%d" % ["wss" if secure else "ws", host, port]
		error = socket.create_client(url)
		peer = socket
	else:
		var enet := ENetMultiplayerPeer.new()
		error = enet.create_client(address, port)
		peer = enet
	if error != OK:
		return error
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: disconnected.emit("Could not connect to %s:%d" % [address, port]))
	multiplayer.server_disconnected.connect(func() -> void:
		connected = false
		disconnected.emit("Lost the connection to the server"))
	return OK


func player_count() -> int:
	return _slots.size()


## Stops networking. The session node should be freed afterwards.
func stop() -> void:
	save_chat()
	if _local_stats_changed:
		_local_stats_changed = false
		StatsStore.save()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	connected = false
	MapStore.forget_received()


func _discovery_info() -> Dictionary:
	return {
		"name": server_name,
		"map": HostSettings.map_name(rules.map) if rules.map != "field" else "Test arena",
		"locked": password != "",
		"mode": rules.display_name,
		"players": _slots.size(),
		"max_players": max_players,
		"balance_version": GameData.balance_version(),
		"protocol": NetProtocol.VERSION,
		"port": port,
	}


# ---------------------------------------------------------------- per-frame

func _physics_process(delta: float) -> void:
	if is_server:
		_server_tick(delta)
	elif connected:
		_client_tick(delta)
	_update_hud(delta)


func _controls_open() -> bool:
	return phase == Phase.WAITING or phase == Phase.ACTIVE


# ================================================================ SERVER

func _server_tick(delta: float) -> void:
	_clock += delta
	if career:
		_track_wear()
	_stats_send_left -= delta
	if _stats_send_left <= 0.0:
		_stats_send_left = STATS_SEND_EVERY
		_send_stats()
	_rescue_fallen()
	_check_bounds(delta)
	_run_radio(delta)
	if phase == Phase.ACTIVE:
		_run_pilots(delta)
		_check_idle(delta)
		_count_fight(delta)
	match phase:
		Phase.WAITING:
			_fill_bots()
			if _can_play():
				_set_phase(Phase.COUNTDOWN)
		Phase.COUNTDOWN:
			_phase_left -= delta
			if not _can_play():
				_set_phase(Phase.WAITING)
			elif _phase_left <= 0.0:
				_set_phase(Phase.ACTIVE)
		Phase.ACTIVE:
			time_left -= delta
			if not _can_play():
				_set_phase(Phase.WAITING)
			elif _round_mode():
				if rules.one_life:
					_check_round()
				if phase == Phase.ACTIVE and time_left <= 0.0:
					_end_round(_winner_on_time())
			elif time_left <= 0.0:
				_set_phase(Phase.FINISHED)
		Phase.ROUND_OVER:
			_phase_left -= delta
			if _phase_left <= 0.0:
				_set_phase(Phase.COUNTDOWN if _can_play() else Phase.WAITING)
		Phase.FINISHED:
			_phase_left -= delta
			# A story-mode match is one match: the game goes back to the career hub instead.
			if _phase_left <= 0.0 and not career:
				_advance_map()
				_set_phase(Phase.COUNTDOWN if _can_play() else Phase.WAITING)

	if phase == Phase.WAITING or phase == Phase.ACTIVE:
		for slot: Slot in _slots.values():
			if slot.respawn_left >= 0.0:
				slot.respawn_left -= delta
				if slot.respawn_left < 0.0:
					_spawn_mech(slot, _safest_spawn(slot))

	# Only send snapshots when someone is listening.
	_snapshot_timer += delta
	if _snapshot_timer >= 1.0 / NetProtocol.SNAPSHOT_RATE:
		_snapshot_timer = 0.0
		if not multiplayer.get_peers().is_empty():
			_send_snapshots()


## Whether a pilot may swap mech or loadout now: between rounds and matches, while waiting, or
## (when there are no rounds) at any time, taking effect at their next spawn.
func can_choose() -> bool:
	return not _round_mode() or phase == Phase.WAITING or choice_window()


## True while the choose-your-mech panel is up: before round 1 and in every break after.
func choice_window() -> bool:
	if not _round_mode():
		return false
	return phase == Phase.ROUND_OVER or phase == Phase.FINISHED or (phase == Phase.COUNTDOWN and round_number == 1)


## Whether this machine has a pilot in the match (a dedicated server has none).
func has_local_pilot() -> bool:
	return _slots.has(my_id) if is_server else connected


## The mech and loadout this machine's pilot will fly next.
func chosen_mech() -> String:
	var slot: Slot = _slots.get(my_id)
	return slot.mech_id if is_server and slot != null else _mech_choice


## Asks for a different mech and loadout for the next spawn. A server (or offline match) applies it
## at once; a client asks the server, which checks it.
func choose(mech_id: String, loadout: Dictionary) -> void:
	if is_server:
		_apply_choice(_slots.get(my_id), mech_id, XpProgress.with_upgrades(loadout))
	else:
		_mech_choice = mech_id
		_loadout_choice = XpProgress.with_upgrades(loadout)
		c_choose.rpc_id(1, mech_id, _loadout_choice)


## Story mode: keeps the lowest each part of the local pilot's mech has been in the match.
func _track_wear() -> void:
	var slot: Slot = _slots.get(my_id)
	if slot == null or slot.mech == null or not is_instance_valid(slot.mech):
		return
	var damage := slot.mech.damage
	for part_id: String in damage.health:
		var ratio := snappedf(damage.part_ratio(part_id), 0.01)
		if ratio < float(career_wear.get(part_id, 1.0)):
			career_wear[part_id] = ratio


## How the pilot playing here did: {"team", "kills", "deaths"} (empty if not in the match).
func my_result() -> Dictionary:
	var slot: Slot = _slots.get(my_id)
	if slot == null:
		return {}
	return {"team": slot.team, "kills": slot.kills, "deaths": slot.deaths}


## How the computer pilots did: {name: {"kills", "deaths"}}.
func pilot_results() -> Dictionary:
	var results := {}
	for slot: Slot in _slots.values():
		if slot.pilot != null:
			results[slot.pilot_name] = {"kills": slot.kills, "deaths": slot.deaths}
	return results


## Says this pilot is ready; when every person is, the break between rounds ends early.
func press_ready() -> void:
	if is_server:
		_mark_ready(_slots.get(my_id))
	else:
		c_ready.rpc_id(1)


func _apply_choice(slot: Slot, mech_id: String, loadout: Variant) -> void:
	if slot == null or not can_choose() or not GameData.ids("mechs").has(mech_id):
		return
	slot.mech_id = mech_id
	# A second mech of a kind can be painted its own way: its paint comes with the choice.
	if loadout is Dictionary and loadout.get("paint") is String:
		var scheme := PaintScheme.clean(str(loadout["paint"]))
		if scheme == "":
			slot.paints.erase(mech_id)
		else:
			slot.paints[mech_id] = scheme
	_set_loadout(slot, loadout)
	if (phase == Phase.WAITING or phase == Phase.COUNTDOWN) and slot.mech != null:
		_spawn_mech(slot, _start_index(slot))
	_broadcast_match()


func _mark_ready(slot: Slot) -> void:
	if slot == null or not choice_window():
		return
	slot.ready = true
	for other: Slot in _slots.values():
		if other.pilot == null and not other.ready:
			return
	_phase_left = minf(_phase_left, 1.0)


## Lets every computer pilot decide what its mech does this frame.
func _run_pilots(delta: float) -> void:
	for slot: Slot in _slots.values():
		if slot.pilot == null or slot.mech == null or not is_instance_valid(slot.mech):
			continue
		var enemies: Array[Mech] = []
		for other: Slot in _slots.values():
			if other.team != slot.team and other.mech != null and is_instance_valid(other.mech) and not other.mech.is_dead():
				enemies.append(other.mech)
		if slot.pilot.order != "" and _slots.has(my_id):
			slot.pilot.leader = _slots[my_id].mech
		slot.pilot.think(slot.mech, enemies, delta)


# ---------------------------------------------------------------- the computer pilots' radio

## Each team's radio ({team: TeamComms}), and everything said over both for the match's chat log.
var comms: Dictionary = {}
var chat: ChatLog
var _round_clock: float = 0.0


## Gives a computer pilot a mind: its traits and style (from the story's roster entry if it has
## them, otherwise rolled for its level), and guns to suit in practice and hosted games.
func _give_mind(slot: Slot, level: String, entry: Dictionary = {}) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var traits := _as_dict(entry.get("traits", {}))
	var style := str(entry.get("style", ""))
	if style == "":
		style = str(GameData.ai_table()["personality_styles"].get(str(entry.get("personality", "")), PilotMind.roll_style(rng)))
	slot.pilot.mind = PilotMind.new(slot.pilot_name, traits if not traits.is_empty() else PilotMind.roll_traits(level, rng), style)
	slot.pilot.mind.morale = clampf(float(entry.get("morale", 0.0)), -1.0, 1.0)
	if entry.is_empty():
		var pairs: Array = PilotMind.style_info(style).get("guns", [])
		if not pairs.is_empty():
			var pair: Array = pairs[rng.randi() % pairs.size()]
			var armed := Loadout.complete({"primary": pair[0], "secondary": pair[1], "equipment": slot.loadout.get("equipment", "none"), "perk": "none"}, slot.mech_id)
			if Loadout.fits(GameData.get_entry("mechs", slot.mech_id), armed):
				slot.loadout = armed


## Who is on each radio, and what comes over it this frame.
func _run_radio(delta: float) -> void:
	if phase == Phase.ACTIVE:
		_round_clock += delta
	for net: TeamComms in comms.values():
		net.members.clear()
		net.people = 0
	for slot: Slot in _slots.values():
		var net := _radio_of(slot.team)
		if slot.pilot == null:
			net.people += 1
		elif slot.pilot.mind != null:
			slot.pilot.mind.comms = net
			slot.pilot.mind.mech = slot.mech if is_instance_valid(slot.mech) else null
			net.members.append(slot.pilot.mind)
	for net: TeamComms in comms.values():
		net.step(delta)


func _radio_of(team: int) -> TeamComms:
	if not comms.has(team):
		var net := TeamComms.new(team)
		net.said.connect(_on_radio)
		comms[team] = net
	return comms[team]


## `from` is the person who said it, if it was one: they hear it as their own.
func _on_radio(line: Dictionary, from: Slot = null) -> void:
	_chat_log().add(int(line["team"]), str(line["name"]), str(line["text"]), round_number, _round_clock)
	for slot: Slot in _slots.values():
		if slot.pilot != null or slot.team != int(line["team"]):
			continue
		if slot.is_local:
			var heard := line.duplicate()
			heard["mine"] = slot == from
			radio_heard.emit(heard)
		elif multiplayer.get_peers().has(slot.peer):
			s_radio.rpc_id(slot.peer, str(line["name"]), str(line["text"]), str(line["kind"]), line.get("enemy_at", Vector3.INF), slot == from)


## Calls something over the team's radio from the voice menu (VoiceWheel.CALLS). Teammates hear it,
## and the computer pilots among them act on it and answer.
func voice(id: String) -> void:
	if is_server:
		_voice(_slots.get(my_id), id)
	else:
		c_voice.rpc_id(1, id)


## Milliseconds between one pilot's calls, so nobody can flood the radio.
const VOICE_GAP := 700


func _voice(slot: Slot, id: String) -> void:
	if slot == null or slot.pilot != null or not VoiceWheel.ids().has(id):
		return
	var now := Time.get_ticks_msec()
	if now - slot.voice_at < VOICE_GAP or slot.mech == null or not is_instance_valid(slot.mech) or slot.mech.is_dead():
		return
	slot.voice_at = now
	var bots: Array[Slot] = []
	var people := 0
	for other: Slot in _slots.values():
		if other == slot or other.team != slot.team:
			continue
		if other.pilot == null:
			people += 1
		elif other.mech != null and is_instance_valid(other.mech) and not other.mech.is_dead():
			bots.append(other)
	if bots.is_empty() and people == 0:
		_voice_fail(slot, "Nobody on your radio")
		return
	var here := slot.mech.global_position
	var about := {"pos": here, "mate": slot.pilot_name}
	if ["attack", "flank", "spotted"].has(id):
		var enemy := _aimed_enemy(slot, true)
		if enemy == null:
			_voice_fail(slot, "No enemy in your sights")
			return
		about.merge({"mech": enemy, "enemy": str(enemy.def.get("name", "mech")), "pos": enemy.global_position, "vel": enemy.velocity}, true)
	var net := _radio_of(slot.team)
	_on_radio(net.person_says(slot.pilot_name, id, about), slot)
	bots.sort_custom(func(a: Slot, b: Slot) -> bool: return a.mech.global_position.distance_squared_to(here) < b.mech.global_position.distance_squared_to(here))
	var side := 1.0
	var delay := 0.6
	for bot in bots:
		var answer := ""
		match id:
			"follow", "attack", "flank", "hold", "free":
				bot.pilot.leader = slot.mech
				bot.pilot.flank_side = side
				side = -side
				bot.pilot.give_command("" if id == "free" else id, about.get("mech"), here)
				answer = "order"
			"help":
				# The nearest always comes; the rest if they're the sort to.
				if bot.pilot.mind != null and bot.pilot.order != "defend" and bot.pilot.mind.called_to(slot.pilot_name, slot.mech, delay < 1.0):
					bot.pilot.give_command("")
					answer = "coming"
			"thanks":
				answer = "thanks" if delay < 1.0 else ""
		if answer != "" and bot.pilot.mind != null and delay < 2.5:
			net.say(bot.pilot.mind, answer, {"mate": slot.pilot_name}, delay)
			delay += 1.2


func _voice_fail(slot: Slot, reason: String) -> void:
	if slot.is_local:
		voice_failed.emit(reason)
	elif multiplayer.get_peers().has(slot.peer):
		s_voice_failed.rpc_id(slot.peer, reason)


## Something a person said to their team (story mode's orders and the answers), for the log.
func log_radio(who: String, text: String) -> void:
	var slot: Slot = _slots.get(my_id)
	if is_server and slot != null:
		_chat_log().add(slot.team, who, text, round_number, _round_clock)


func _chat_log() -> ChatLog:
	if chat == null:
		var where := HostSettings.map_name(rules.map) if rules.map != "field" else "Open field"
		chat = ChatLog.new("%s, %s" % [where, Time.get_datetime_string_from_system(false, true)], [str(team_names[0]), str(team_names[1])])
		if has_local_pilot():
			ChatLog.live = chat
	return chat


## The match is over, or left: its chat log goes to a file. A dedicated server keeps none.
func save_chat() -> void:
	if chat != null:
		if ChatLog.live == chat:
			ChatLog.live = null
			chat.save()
		chat = null
		for net: TeamComms in comms.values():
			net.clear()  # late words would start the next match's log


func _minds(team: int = 0) -> Array[PilotMind]:
	var list: Array[PilotMind] = []
	for slot: Slot in _slots.values():
		if slot.pilot != null and slot.pilot.mind != null and (team == 0 or slot.team == team):
			list.append(slot.pilot.mind)
	return list


## A new round: clear channels, and everyone says what they're up to.
func _radio_round_start() -> void:
	_round_clock = 0.0
	for net: TeamComms in comms.values():
		net.clear()
		if rules.map != "field":
			var grid := Canyon.grid_for(Canyon.load_map(rules.map))
			net.half = Vector2(grid.half_x(), grid.half_z())
	_run_radio(0.0)
	if not _minds().is_empty():
		_chat_log().note("Round %d starts" % round_number if _round_mode() else "The match starts", round_number, 0.0)
	for mind in _minds():
		mind.on_round_start(maxi(1, round_number))


## A mech went down: how the computer pilots take it.
func _radio_destroyed(slot: Slot, killer: Slot) -> void:
	if _minds().is_empty():
		return
	_chat_log().note("%s is destroyed%s" % [slot.pilot_name, " by %s" % killer.pilot_name if killer != null and killer != slot else ""], round_number, _round_clock)
	if slot.pilot != null and slot.pilot.mind != null:
		slot.pilot.mind.on_death()
	if killer != null and killer.team != slot.team and killer.pilot != null and killer.pilot.mind != null:
		killer.pilot.mind.on_kill(slot.mech)
	var left: Array[Slot] = []
	for other: Slot in _slots.values():
		if other != slot and other.team == slot.team and other.mech != null and is_instance_valid(other.mech) and not other.mech.is_dead():
			left.append(other)
	for other in left:
		if other.pilot != null and other.pilot.mind != null:
			other.pilot.mind.on_mate_down(slot.pilot_name, left.size() == 1 and rules.one_life)
			break


func _set_phase(new_phase: Phase) -> void:
	var old_phase := phase
	phase = new_phase
	match phase:
		Phase.WAITING:
			_reset_scores()
			_reset_rounds()
			time_left = 0.0
			result_text = ""
		Phase.COUNTDOWN:
			result_text = ""
			if _round_mode():
				# A new round of the same match carries the scores on; anything else starts a match.
				if old_phase != Phase.ROUND_OVER:
					_reset_scores()
					_reset_rounds()
				round_number += 1
			else:
				_reset_scores()
			_fill_bots()
			if not _round_mode() or round_number == 1:
				_balance_teams()
			round_kills = [0, 0]
			vote_options = []
			votes = {}
			next_map = ""
			_phase_left = NetProtocol.PICK_TIME if _round_mode() and round_number == 1 else NetProtocol.COUNTDOWN_TIME
			for slot: Slot in _slots.values():
				slot.idle_for = 0.0
				_spawn_mech(slot, _start_index(slot))
		Phase.ACTIVE:
			time_left = rules.match_time if rules.match_time > 0.0 else NetProtocol.DEFAULT_MATCH_TIME
		Phase.ROUND_OVER:
			_phase_left = NetProtocol.ROUND_OVER_TIME
			for slot: Slot in _slots.values():
				slot.ready = false
		Phase.FINISHED:
			for slot: Slot in _slots.values():
				slot.ready = false
			if not _round_mode():
				result_text = _work_out_result()
			_phase_left = NetProtocol.RESULT_TIME
			_record_games()
			_plan_next_map()
			if next_map != "":
				result_text += "\nNext map: %s" % HostSettings.map_name(next_map)
			elif not vote_options.is_empty():
				result_text += "\nVote for the next map"
	for slot: Slot in _slots.values():
		if not _controls_open() and slot.mech != null:
			slot.mech.controls.clear()
	_refresh_local_controller()
	_broadcast_match()
	if phase == Phase.ACTIVE:
		_radio_round_start()
	elif phase == Phase.WAITING or phase == Phase.COUNTDOWN and round_number <= 1:
		save_chat()
	match phase:
		Phase.COUNTDOWN:
			log_event("Round %d starting with %d players" % [round_number, _slots.size()] if _round_mode() else "Match starting with %d players" % _slots.size())
		Phase.ROUND_OVER:
			log_event("Round %d over: %s (team wins %d to %d)" % [round_number, result_text, int(team_wins[0]), int(team_wins[1])])
		Phase.FINISHED:
			log_event("Match over: %s" % result_text)
		Phase.WAITING:
			if old_phase != Phase.WAITING:
				log_event("Waiting for players (%d of %d here)" % [_slots.size(), max_players])


## A dedicated server's recent log lines, newest last, for its web page: {n, time, text}.
var log_lines: Array[Dictionary] = []
var _log_count := 0
var _started_at := Time.get_unix_time_from_system()
const LOG_KEEP := 300


## A line in a dedicated server's log, with the time. Players' games keep quiet.
func log_event(text: String) -> void:
	if is_server and not has_local_pilot():
		var stamp := Time.get_datetime_string_from_system(false, true)
		print("[%s] %s" % [stamp, text])
		_log_count += 1
		log_lines.append({"n": _log_count, "time": stamp, "text": text})
		if log_lines.size() > LOG_KEEP:
			log_lines.pop_front()


## Where a player is connecting from (and "in a browser" for the web game).
func _address_of(peer: int) -> String:
	var mixed := multiplayer.multiplayer_peer as MixedPeer
	if mixed == null:
		return "?"
	return mixed.address_of(peer) + (" in a web browser" if mixed.is_web(peer) else "")


## Everything a dedicated server's web page shows: the server, the match and the players.
func status() -> Dictionary:
	var players: Array = []
	var mixed := multiplayer.multiplayer_peer as MixedPeer
	for slot: Slot in _slots.values():
		var ping := -1
		var address := ""
		var browser := false
		if mixed != null and slot.peer != 1 and slot.pilot == null:
			ping = mixed.ping_of(slot.peer)
			address = mixed.address_of(slot.peer)
			browser = mixed.is_web(slot.peer)
		var alive := slot.mech != null and is_instance_valid(slot.mech) and not slot.mech.is_dead()
		players.append({
			"id": slot.peer, "name": slot.pilot_name, "mech": slot.mech_id, "team": slot.team,
			"kills": slot.kills, "deaths": slot.deaths, "alive": alive,
			"health": slot.mech.damage.total_ratio() if alive else 0.0,
			"ping": ping, "address": address, "computer": slot.pilot != null, "browser": browser,
		})
	var map_def := GameData.get_entry("maps", rules.map) if rules != null else {}
	return {
		"name": server_name,
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"port": port,
		"browser_port": browser_port if browser_port > 0 else port,
		"map": rules.map if rules != null else "",
		"map_name": str(map_def.get("name", rules.map if rules != null else "")),
		"ruleset": rules.id if rules != null else "",
		"ruleset_name": str(GameData.get_entry("rulesets", rules.id).get("display_name", rules.id)) if rules != null else "",
		"rounds": _round_mode(),
		"phase": str(Phase.keys()[phase]).to_lower(),
		"time_left": time_left if phase == Phase.ACTIVE else _phase_left,
		"round": round_number,
		"team_wins": team_wins,
		"result": result_text,
		"max_players": max_players,
		"players": players,
		"uptime": int(Time.get_unix_time_from_system() - _started_at),
	}


## Removes a player from a dedicated server, telling them why.
func kick(peer: int, reason: String) -> bool:
	if not is_server or not _slots.has(peer) or peer == 1:
		return false
	var slot: Slot = _slots[peer]
	log_event("%s was kicked: %s" % [slot.pilot_name, reason])
	s_rejected.rpc_id(peer, reason)
	get_tree().create_timer(0.4).timeout.connect(func() -> void:
		if multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer):
			multiplayer.multiplayer_peer.disconnect_peer(peer))
	return true


## Throws away the match in progress and starts again from waiting for players.
func restart_match() -> void:
	if not is_server:
		return
	log_event("The match was restarted")
	for slot: Slot in _slots.values():
		slot.ready = false
	_set_phase(Phase.WAITING)


func _round_mode() -> bool:
	return rules != null and rules.is_round_match()


func _reset_rounds() -> void:
	round_number = 0
	team_wins = [0, 0]


func _team_size(team: int) -> int:
	var count := 0
	for slot: Slot in _slots.values():
		if slot.team == team:
			count += 1
	return count


## Whether there is anyone to play against: two pilots, or in a round match a pilot on each team.
## The random start zones in play this round (shuffled once a round) and the round they are for.
var _zones: Array = []
var _zone_round := -999


var bots_only: bool = false  # plays on with nobody here (tools/bot_match.gd)


func _can_play() -> bool:
	if bots_only:
		return true
	if _humans() == 0:
		return false  # computer pilots don't play on their own
	if _round_mode():
		return _team_size(1) >= 1 and _team_size(2) >= 1
	return _slots.size() >= 2


## The team with fewer pilots, so teams stay level (team 1 on a tie).
func _pick_team() -> int:
	return 1 if _team_size(1) <= _team_size(2) else 2


## How many people (not computer pilots) are here.
func _humans() -> int:
	var count := 0
	for slot: Slot in _slots.values():
		if slot.pilot == null:
			count += 1
	return count


# ---------------------------------------------------------------- computer pilots in empty seats

## With bots on, computer pilots fill the seats people aren't in, and leave as people come (a bot
## leaves from the larger team, so the teams stay level). None play while no person is here.
func _fill_bots() -> void:
	if not bool(host.get("bots", false)):
		return
	var humans := _humans()
	var wanted := 0 if humans == 0 else maxi(0, max_players - humans)
	var bots: Array[Slot] = []
	for slot: Slot in _slots.values():
		if slot.pilot != null:
			bots.append(slot)
	while bots.size() > wanted:
		var leaving := bots[0]
		for bot in bots:
			if _team_size(bot.team) > _team_size(leaving.team):
				leaving = bot
		bots.erase(leaving)
		_remove_mech(leaving)
		_slots.erase(leaving.peer)
	while bots.size() < wanted:
		bots.append(_add_bot())


func _add_bot() -> Slot:
	var mechs := GameData.ids("mechs")
	var used: Array[String] = []
	for slot: Slot in _slots.values():
		used.append(slot.pilot_name)
	var name := "Bot %s" % BOT_NAMES[0]
	for candidate in BOT_NAMES:
		if not used.has("Bot %s" % candidate):
			name = "Bot %s" % candidate
			break
	var mech_id := mechs[randi() % mechs.size()]
	var slot := _add_slot(_next_bot, name, mech_id)
	_next_bot -= 1
	slot.loadout = Loadout.default_loadout()
	if Loadout.options("equipment", mech_id).has("air_bomb"):
		slot.loadout["equipment"] = "air_bomb"
	slot.pilot = AiPilot.new(str(host.get("bot_level", "")))
	_give_mind(slot, str(host.get("bot_level", "")))
	if loot:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		slot.loot = LockerStore.for_bot(slot.loadout, str(host.get("bot_level", "")), rng)
	_give_bot_map(slot)
	if not _round_mode() and phase == Phase.ACTIVE:
		_spawn_mech(slot, _safest_spawn(slot))
	return slot


## Gives a computer pilot the ground of the map, so it can find its way round it.
func _give_bot_map(slot: Slot) -> void:
	if slot.pilot != null:
		slot.pilot.grid = Canyon.grid_for(Canyon.load_map(rules.map)) if rules.map != "field" else null


## Auto team balance at the start of a match: moves pilots from the bigger team (computer pilots
## first, then whoever joined last) until the teams are within one of each other.
func _balance_teams() -> void:
	if not _round_mode() or team_choice:
		return
	while absi(_team_size(1) - _team_size(2)) > 1:
		var big := 1 if _team_size(1) > _team_size(2) else 2
		var mover: Slot = null
		for slot: Slot in _slots.values():
			if slot.team != big:
				continue
			if mover == null or (slot.pilot != null and mover.pilot == null) or (slot.pilot == null) == (mover.pilot == null) and slot.spawn_index > mover.spawn_index:
				mover = slot
		mover.team = 3 - big


## Team mode with "choose": a pilot asks for a team between rounds. A team can't take more than
## half the seats.
func choose_team(team: int) -> void:
	if is_server:
		_set_team(_slots.get(my_id), team)
	else:
		c_team.rpc_id(1, team)


@rpc("any_peer", "call_remote", "reliable")
func c_team(team: int) -> void:
	if is_server:
		_set_team(_slots.get(multiplayer.get_remote_sender_id()), team)


func _set_team(slot: Slot, team: int) -> void:
	if slot == null or not team_choice or not (team == 1 or team == 2) or slot.team == team:
		return
	if not (phase == Phase.WAITING or choice_window()):
		return
	var people := 0
	for other: Slot in _slots.values():
		if other.team == team and other.pilot == null:
			people += 1
	if people >= maxi(1, max_players / 2):
		return
	slot.team = team
	# A computer pilot on that team makes room.
	for other: Slot in _slots.values():
		if other.team == team and other.pilot != null:
			other.team = 3 - team
			break
	_broadcast_match()


# ---------------------------------------------------------------- map rotation

## Moves on to the next map at the end of a match: the next in the rotation, or the vote's winner.
func _advance_map() -> void:
	if rotation.size() <= 1:
		return
	var chosen := next_map
	if host.get("rotation", "") == "vote":
		chosen = vote_winner()
	if chosen == "" or chosen == rules.map:
		return
	rotation_index = maxi(0, rotation.find(chosen))
	change_map(chosen)


## The map that won the vote: the most votes; a tie (or no votes) goes to the first offered.
func vote_winner() -> String:
	if vote_options.is_empty():
		return ""
	var best: String = vote_options[0]
	var best_count := -1
	for option: String in vote_options:
		var count := 0
		for peer in votes:
			if votes[peer] == option:
				count += 1
		if count > best_count:
			best = option
			best_count = count
	return best


## Sets up what comes after this match: the next map in order (a new shuffle once the rotation is
## played through), or the maps to vote between.
func _plan_next_map() -> void:
	next_map = ""
	vote_options = []
	votes = {}
	if rotation.size() <= 1:
		return
	if host.get("rotation", "") == "vote":
		var others := rotation.filter(func(id: String) -> bool: return id != rules.map)
		others.shuffle()
		vote_options = others.slice(0, HostSettings.VOTE_CHOICES)
		return
	var index := rotation_index + 1
	if index >= rotation.size():
		index = 0
		if host.get("rotation", "") == "shuffle":
			var current := rules.map
			rotation.shuffle()
			if rotation[0] == current:
				rotation.reverse()
	next_map = rotation[index]


## A pilot's vote for the next map (this machine's pilot, or sent to the server).
func vote(map_id: String) -> void:
	if is_server:
		_take_vote(my_id, map_id)
	else:
		c_vote.rpc_id(1, map_id)


@rpc("any_peer", "call_remote", "reliable")
func c_vote(map_id: String) -> void:
	if is_server:
		_take_vote(multiplayer.get_remote_sender_id(), map_id)


func _take_vote(peer: int, map_id: String) -> void:
	if phase != Phase.FINISHED or not vote_options.has(map_id) or not _slots.has(peer):
		return
	votes[peer] = map_id
	_broadcast_match()


## Changes the map now: every mech is taken off, and the new map is built here and on every
## pilot's game. The next match starts from round 1.
func change_map(map_id: String) -> void:
	rules.map = map_id
	_ground = null
	_ground_map = ""
	for slot: Slot in _slots.values():
		_remove_mech(slot)
		_give_bot_map(slot)
	log_event("Map changed to %s" % HostSettings.map_name(map_id))
	map_changed.emit(rules)
	if not multiplayer.get_peers().is_empty():
		s_map.rpc({
			"ruleset_id": rules.id, "ruleset": rules.to_dict(),
			"map_def": GameData.get_entry("maps", map_id) if MapStore.is_custom(map_id) else {},
		})


@rpc("authority", "call_remote", "reliable")
func s_map(info: Dictionary) -> void:
	rules = Ruleset.from_dict(info["ruleset"], str(info["ruleset_id"]))
	if MapStore.is_custom(rules.map) and info.get("map_def", {}) is Dictionary and not info.get("map_def", {}).is_empty():
		MapStore.receive(rules.map, info["map_def"])
	map_changed.emit(rules)


# ---------------------------------------------------------------- idle kick

func _check_idle(delta: float) -> void:
	var limit := float(host.get("idle_kick", 0))
	if limit <= 0.0 or phase != Phase.ACTIVE:
		return
	for slot: Slot in _slots.values():
		if slot.pilot != null or slot.is_local or slot.mech == null or not is_instance_valid(slot.mech) or slot.mech.is_dead():
			continue
		slot.idle_for += delta
		if slot.idle_for > limit:
			slot.idle_for = 0.0
			kick(slot.peer, "Idle for %d minutes" % roundi(limit / 60.0))


## Which end of the map a team starts at this round, "north" or "south". Team 1 starts at the
## north end, and with swap_ends the teams change ends after every round. On a map with random
## spawns the teams start in two different zones picked at random, afresh every round.
func _end_for(slot: Slot) -> String:
	var map_def := Canyon.load_map(rules.map)
	if map_def.get("random_spawns", false):
		return _random_zone(slot, map_def)
	if not _round_mode():
		return "north" if slot.spawn_index % 2 == 0 else "south"
	var north := (slot.team == 1) != _ends_swapped()
	return "north" if north else "south"


## Whether the teams have changed ends this round (every second round, with swap_ends).
func _ends_swapped() -> bool:
	return _round_mode() and rules.swap_ends and round_number > 0 and round_number % 2 == 0


## Which spot on the open field's ring a pilot starts a round at: their own, or the one across from
## it when the teams have changed ends.
func _start_index(slot: Slot) -> int:
	if rules.map == "field" and _ends_swapped():
		return (slot.spawn_index + Arena.MATCH_SPAWNS / 2) % Arena.MATCH_SPAWNS
	return slot.spawn_index


## The start zone for a pilot on a map with random spawns. In a team round, each team's zone is
## picked once per round (two different zones). Otherwise pilots are shared round the zones from a
## random starting zone.
func _random_zone(slot: Slot, map_def: Dictionary) -> String:
	var zones: Array = map_def["spawns"].keys()
	zones.sort()
	if _zone_round != round_number or _zones.size() != zones.size():
		_zone_round = round_number
		var before := _zones.slice(0, 2)
		_zones = zones.duplicate()
		_zones.shuffle()
		# Never the same zone as last round for either team.
		for attempt in 30:
			if before.size() < 2 or (_zones[0] != before[0] and _zones[1] != before[1]):
				break
			_zones.shuffle()
	if _round_mode() and (slot.team == 1 or slot.team == 2):
		return str(_zones[slot.team - 1])
	return str(_zones[slot.spawn_index % _zones.size()])


## Where a pilot's mech starts: a ring spawn on the field, or a spot at their end of a map.
func _spawn_spot(slot: Slot, spawn_index: int) -> Transform3D:
	if rules.map == "field":
		return Arena.spawn_transform(spawn_index)
	var index := 0
	for other: Slot in _slots.values():
		if other != slot and other.peer < slot.peer and _end_for(other) == _end_for(slot):
			index += 1
	return Arena.map_spawn(rules.map, _end_for(slot), index)


## Ends the round if one team has no mech left standing.
func _check_round() -> void:
	var alive := [0, 0]
	for slot: Slot in _slots.values():
		if slot.mech != null and is_instance_valid(slot.mech) and not slot.mech.is_dead() and (slot.team == 1 or slot.team == 2):
			alive[slot.team - 1] += 1
	if alive[0] == 0 and alive[1] == 0:
		_end_round(0)
	elif alive[0] == 0:
		_end_round(2)
	elif alive[1] == 0:
		_end_round(1)


## When the round clock runs out: the team with more mechs standing wins, and if that is level,
## the team with more health left (total of what each mech has left). Still level is a draw.
func _winner_on_time() -> int:
	if not rules.one_life:
		# With respawns the round goes to the team with more kills in it.
		if int(round_kills[0]) == int(round_kills[1]):
			return 0
		return 1 if int(round_kills[0]) > int(round_kills[1]) else 2
	var standing := [0, 0]
	var health := [0.0, 0.0]
	for slot: Slot in _slots.values():
		if slot.mech != null and is_instance_valid(slot.mech) and not slot.mech.is_dead() and (slot.team == 1 or slot.team == 2):
			standing[slot.team - 1] += 1
			health[slot.team - 1] += slot.mech.damage.total_ratio()
	if standing[0] != standing[1]:
		return 1 if standing[0] > standing[1] else 2
	if is_equal_approx(health[0], health[1]):
		return 0
	return 1 if health[0] > health[1] else 2


func _radio_round_over(winner: int) -> void:
	if _minds().is_empty():
		return
	_chat_log().note(result_text.replace("\n", ". "), round_number, _round_clock)
	for mind in _minds():
		if winner > 0:
			mind.on_round_over(_radio_of(winner).members.has(mind))


## Scores the round for `winner` (a team number, or 0 for a draw), then moves on to the next
## round, or ends the match when a team has won enough.
func _end_round(winner: int) -> void:
	if winner > 0:
		team_wins[winner - 1] += 1
	var tally := "%d - %d" % [team_wins[0], team_wins[1]]
	if winner > 0 and team_wins[winner - 1] >= rules.rounds_to_win():
		result_text = "%s wins the match\n%s" % [team_names[winner - 1], tally]
		_radio_round_over(winner)
		_set_phase(Phase.FINISHED)
	else:
		if winner > 0:
			result_text = "%s wins round %d\nRounds %s" % [team_names[winner - 1], round_number, tally]
		else:
			result_text = "Round %d is a draw\nRounds %s" % [round_number, tally]
		_radio_round_over(winner)
		_set_phase(Phase.ROUND_OVER)


func _reset_scores() -> void:
	_fight_clock = 0.0
	for slot: Slot in _slots.values():
		slot.fought = 0.0
		slot.kills = 0
		slot.deaths = 0


func _work_out_result() -> String:
	var best := -1
	var leaders: Array[Slot] = []
	for slot: Slot in _slots.values():
		if slot.kills > best:
			best = slot.kills
			leaders = [slot]
		elif slot.kills == best:
			leaders.append(slot)
	if leaders.size() == 1:
		return "%s wins" % leaders[0].pilot_name
	return "Draw"


func _add_slot(peer: int, pilot_name: String, mech_id: String) -> Slot:
	var slot := Slot.new()
	slot.peer = peer
	slot.pilot_name = pilot_name
	slot.mech_id = mech_id
	slot.spawn_index = _next_spawn_index
	_next_spawn_index += 1
	slot.team = _pick_team() if _round_mode() else peer
	_slots[peer] = slot
	return slot


func _safest_spawn(slot: Slot) -> int:
	if rules.map != "field":
		return slot.spawn_index
	var best_index := slot.spawn_index
	var best_distance := -1.0
	for index in Arena.MATCH_SPAWNS:
		var spot := Arena.spawn_transform(index).origin
		var nearest := 1.0e9
		for other: Slot in _slots.values():
			if other != slot and other.mech != null and is_instance_valid(other.mech) and not other.mech.is_dead():
				nearest = minf(nearest, spot.distance_to(other.mech.global_position))
		if nearest > best_distance:
			best_distance = nearest
			best_index = index
	return best_index


## Story mode's in-match orders to your teammates (AiPilot.COMMANDS): "follow"
## (form up on you), "flank" and "attack" (the enemy nearest your aim), "hold" (where you are now).
## "attack" with nobody in your sights frees them to fight as they like. Each teammate may refuse,
## by their personality and chemistry with you (Career.refuse_chance).
## Returns what happened: {"order": the order as given ("free" when freed, "" when it went to
## nobody or there was no target), "replies": [{"name", "personality", "agreed"}, ...]}.
func order_teammates(command: String, rng: RandomNumberGenerator = null) -> Dictionary:
	var result := {"order": "", "replies": []}
	var me: Slot = _slots.get(my_id)
	if me == null or me.mech == null or not is_instance_valid(me.mech) or me.mech.is_dead():
		return result
	var aimed: Mech = null
	if command == "attack" or command == "flank":
		aimed = _aimed_enemy(me)
		if aimed == null and command == "flank":
			return result
	var given := "free" if command == "free" or (command == "attack" and aimed == null) else command
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var side := 1.0
	for slot: Slot in _slots.values():
		if slot.pilot == null or slot.team != me.team or slot.mech == null or not is_instance_valid(slot.mech) or slot.mech.is_dead():
			continue
		var agreed := given == "free" or rng.randf() >= Career.refuse_chance(slot.pilot.personality, command, slot.pilot.chemistry)
		if agreed:
			slot.pilot.leader = me.mech
			slot.pilot.flank_side = side
			slot.pilot.give_command("" if given == "free" else command, aimed, me.mech.global_position)
			side = -side
		result["replies"].append({"name": slot.pilot_name, "personality": slot.pilot.personality, "agreed": agreed})
	if not result["replies"].is_empty():
		result["order"] = given
	return result


## The living enemy closest to where `me` is aiming (within about 14 degrees), or null. `in_view`
## leaves out those behind something or in smoke.
func _aimed_enemy(me: Slot, in_view: bool = false) -> Mech:
	var aimed: Mech = null
	var best := 0.97
	var origin := me.mech.aim_origin()
	var direction := me.mech.aim_direction()
	for slot: Slot in _slots.values():
		if slot.team != me.team and slot.mech != null and is_instance_valid(slot.mech) and not slot.mech.is_dead():
			var point := slot.mech.global_position + Vector3.UP * 2.0
			var to := (point - origin).normalized()
			if to.dot(direction) > best and not (in_view and _hidden(me.mech, origin, point)):
				best = to.dot(direction)
				aimed = slot.mech
	return aimed


func _hidden(me: Mech, from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, Mech.LAYER_WORLD)
	return Countermeasures.smoke_blocks(from, to) or not me.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## The paint a pilot's mech wears: their scheme for that mech ("" keeps the mech's own colours).
## Teams aren't painted: teammates are marked on the HUD instead.
func _paint_for(slot: Slot) -> String:
	return PaintScheme.clean(str(slot.paints.get(slot.mech_id, slot.paint)))


## A joining pilot's schemes, tidied: known mechs only, valid schemes only.
func _clean_paints(raw: Variant) -> Dictionary:
	var result := {}
	if raw is Dictionary:
		for mech_id in raw:
			var scheme := PaintScheme.clean(str(raw[mech_id]))
			if scheme != "" and GameData.ids("mechs").has(str(mech_id)):
				result[str(mech_id)] = scheme
	return result


## Creates (or re-creates) the real mech for a pilot at a spawn point.
## A safety net: a mech that has got under the ground of a terrain map (the ground is a single
## surface, so nothing stops it once it is through) is put straight back on top where it is.
func _rescue_fallen() -> void:
	if rules == null or rules.map == "field":
		return
	if _ground_map != rules.map:
		_ground_map = rules.map
		var map_def := Canyon.load_map(rules.map)
		_ground = Canyon.grid_for(map_def) if map_def.get("terrain", false) else null
	if _ground == null:
		return
	for slot: Slot in _slots.values():
		var mech := slot.mech
		if mech == null or not is_instance_valid(mech) or mech.remote_mode:
			continue
		var at := mech.global_position
		var ground := _ground.height_at(at.x, at.z)
		if at.y < ground - FALLEN_DEPTH:
			mech.velocity = Vector3.ZERO
			mech.global_position = Vector3(at.x, ground + mech.spawn_height(), at.z)


func _spawn_mech(slot: Slot, spawn_index: int) -> void:
	_remove_mech(slot)
	var extras := slot.upgrades
	if not slot.loot.is_empty():
		extras = extras.duplicate()
		extras["guns"] = slot.loot
	var mech := Mech.create(slot.mech_id, rules, slot.loadout, _paint_for(slot), extras)
	mech.team = slot.team
	mech.pilot_name = slot.pilot_name
	mech.altitude_limit = Arena.MATCH_ALTITUDE_LIMIT
	# A map with high ground can let flyers go higher ("altitude_limit" in its data).
	if rules.map != "field":
		mech.altitude_limit = float(GameData.get_entry("maps", rules.map).get("altitude_limit", Arena.MATCH_ALTITUDE_LIMIT))
	mechs_root.add_child(mech)
	if not slot.condition.is_empty():
		mech.apply_condition(slot.condition)
	var spot := _spawn_spot(slot, spawn_index)
	mech.global_transform = Transform3D(spot.basis, spot.origin + Vector3(0.0, mech.spawn_height(), 0.0))
	slot.mech = mech
	slot.respawn_left = -1.0
	if slot.pilot != null:
		slot.pilot.on_spawn()
	mech.destroyed.connect(func(dead: Mech) -> void: _on_mech_destroyed(slot, dead))
	mech.hit_taken.connect(func(result: Dictionary) -> void: _on_mech_hit(slot, result))
	mech.shot_counted.connect(func(hit: bool) -> void: _count_shot(slot, hit))
	mech.fired.connect(func(from: Vector3, to: Vector3, color: Color) -> void:
		if not multiplayer.get_peers().is_empty():
			s_tracer.rpc(from, to, color.to_html(false)))
	mech.beam_fired.connect(func(from: Vector3, to: Vector3, color: Color, width: float, fade: float) -> void:
		if not multiplayer.get_peers().is_empty():
			s_beam.rpc(from, to, color.to_html(false), width, fade))
	mech.projectile_launched.connect(func(info: Dictionary) -> void:
		if not multiplayer.get_peers().is_empty():
			s_projectile.rpc(info))
	mech.sound_cue.connect(func(clip: String, pos: Vector3, team: int) -> void:
		if not multiplayer.get_peers().is_empty():
			s_sound.rpc(clip, pos, team))
	mech.countermeasure_used.connect(func(what: String, at: Vector3, extra: Vector3) -> void:
		if not multiplayer.get_peers().is_empty():
			s_countermeasure.rpc(what, at, extra))
	mech.melee_struck.connect(func(mount_id: String) -> void:
		if not multiplayer.get_peers().is_empty():
			s_melee.rpc(slot.peer, mount_id))
	mech.projectile_ended.connect(func(id: int, pos: Vector3, exploded: bool) -> void:
		if not multiplayer.get_peers().is_empty():
			s_projectile_end.rpc(id, pos, exploded))
	if slot.is_local:
		mech.make_player()
		local_mech = mech
		controller.mech = mech
		hud.bind(mech, rules)
		_refresh_local_controller()
	if not _controls_open():
		mech.controls.clear()
	if not multiplayer.get_peers().is_empty():
		s_spawn.rpc(_spawn_info(slot))


func _remove_mech(slot: Slot) -> void:
	if slot.mech == null:
		return
	if is_instance_valid(slot.mech):
		slot.mech.queue_free()
	slot.mech = null
	if not multiplayer.get_peers().is_empty():
		s_despawn.rpc(slot.peer)


func _spawn_info(slot: Slot) -> Dictionary:
	var mech := slot.mech
	return {
		"peer": slot.peer,
		"name": slot.pilot_name,
		"mech_id": slot.mech_id,
		"team": slot.team,
		"pos": mech.global_position,
		"yaw": mech.rotation.y,
		"state": mech.damage.export_state(),
		"noise": float(mech.def.get("noise_mult", 1.0)),
		"paint": _paint_for(slot),
		# So the client builds the mech with the weapons and gear it really carries.
		"loadout": slot.loadout,
		"guns": slot.loot,
	}


func _on_mech_destroyed(slot: Slot, dead: Mech) -> void:
	# With one life a destroyed mech stays out until the next round.
	slot.respawn_left = -1.0 if rules.one_life else NetProtocol.RESPAWN_TIME
	if phase == Phase.ACTIVE:
		slot.deaths += 1
		var killer := dead.last_attacker
		var by: Slot = null
		for other: Slot in _slots.values():
			if killer != null and other.mech == killer:
				by = other
		_radio_destroyed(slot, by)
		_stat(slot, {"deaths": 1})
		for other: Slot in _slots.values():
			if other != slot and other.mech == killer and killer != null:
				other.kills += 1
				if other.team != slot.team or not _round_mode():
					_stat(other, {"kills": 1})
					if _round_mode() and (other.team == 1 or other.team == 2):
						round_kills[other.team - 1] += 1
		_award_xp(slot, dead)
		_broadcast_match()
	if slot.is_local:
		_refresh_local_controller()


## Whether a pilot has stats: people, not computer pilots.
func _keeps_stats(slot: Slot) -> bool:
	return not career and slot != null and slot.pilot == null


## Counts something for a pilot's stats (see StatsStore): straight into this PC's stats for the
## pilot playing here, otherwise saved up to send to their game. Either way it goes on the copy
## everyone here sees.
func _stat(slot: Slot, change: Dictionary) -> void:
	if not _keeps_stats(slot):
		return
	StatsStore.merge(slot.stats, change)
	if slot.is_local:
		StatsStore.apply(change)
		_local_stats_changed = true
	else:
		StatsStore.merge(slot.stats_pending, change)


## A shot fired (or one that hit an enemy), for the pilot's accuracy; only while a match is on.
func _count_shot(slot: Slot, hit: bool) -> void:
	if phase == Phase.ACTIVE:
		_stat(slot, {"hits": 1} if hit else {"shots": 1})


var _local_stats_changed := false
var _stats_send_left := 0.0
## How often the changes to pilots' stats are sent to their games (seconds).
const STATS_SEND_EVERY := 2.0


## Sends each pilot's game the changes to their stats, and saves this PC's.
func _send_stats() -> void:
	for slot: Slot in _slots.values():
		if slot.is_local or slot.stats_pending.is_empty():
			continue
		if multiplayer.get_peers().has(slot.peer):
			s_stats.rpc_id(slot.peer, slot.stats_pending)
		slot.stats_pending = {}
	if _local_stats_changed:
		_local_stats_changed = false
		StatsStore.save()


## The format of the match now: "1v1", "2v2", "3v3" (larger side first if uneven, "2v1") for a
## team match, "ffa" for a free-for-all.
func match_format() -> String:
	if not _round_mode():
		return "ffa"
	var a := _team_size(1)
	var b := _team_size(2)
	return "%dv%d" % [maxi(a, b), mini(a, b)]


## At the end of a match: a game for everyone still here, and a win for the winners (the winning
## team, or in a free-for-all the one pilot with the most kills). Sent to their games at once.
func _record_games() -> void:
	var format := match_format()
	var winning_team := 0
	if _round_mode() and int(team_wins[0]) != int(team_wins[1]):
		winning_team = 1 if int(team_wins[0]) > int(team_wins[1]) else 2
	var best := -1
	var leaders: Array[Slot] = []
	for slot: Slot in _slots.values():
		if slot.kills > best:
			best = slot.kills
			leaders = [slot]
		elif slot.kills == best:
			leaders.append(slot)
	var winners: Array[Slot] = []
	for slot: Slot in _slots.values():
		var won := slot.team == winning_team if _round_mode() else (leaders.size() == 1 and leaders[0] == slot)
		_stat(slot, {"games": {format: 1}, "wins": {format: 1} if won else {}})
		if won:
			winners.append(slot)
	_send_stats()
	_give_loot(winners)


## Counts how long each person has been in the fight this match (standing idle doesn't count).
func _count_fight(delta: float) -> void:
	_fight_clock += delta
	for slot: Slot in _slots.values():
		if slot.pilot == null and slot.mech != null and slot.idle_for < 60.0:
			slot.fought += delta


func _fought_enough(slot: Slot) -> bool:
	return slot.pilot == null and slot.fought > 0.0 and slot.fought >= _fight_clock * 0.5


## The end of a match with loot: guns and scrap for every person who was there for at least half the
## fighting, more for winning and for having people on the other side (LockerStore.reward).
func _give_loot(winners: Array[Slot]) -> void:
	if not loot or career:
		return
	var store := LockerStore.shared()
	var given := {}
	for slot: Slot in _slots.values():
		if slot.key_hash == "" or not _fought_enough(slot):
			continue
		var people := false
		for other: Slot in _slots.values():
			if other != slot and _fought_enough(other) and (other.team != slot.team or not _round_mode()):
				people = true
		given[slot] = store.reward(slot.key_hash, winners.has(slot), people, slot.pilot_name)
	if given.is_empty():
		return
	_save_lockers(store)
	for slot: Slot in given:
		for g: Dictionary in given[slot]["guns"]:
			log_event("%s found %s (%s)" % [slot.pilot_name, Guns.gun_name(g), Guns.summary(g)])
		_send_locker(slot, given[slot])


var _locker_save_warned := false


func _save_lockers(store: LockerStore) -> void:
	if not store.save() and not _locker_save_warned:
		_locker_save_warned = true
		log_event("Could not save gun lockers to %s: check the server may write to that folder" % store.path)


## Sends a pilot their locker, with any loot they just got and what to tell them.
func _send_locker(slot: Slot, found: Dictionary = {}, note: String = "") -> void:
	if not loot or slot.pilot != null:
		return
	if slot.is_local:
		_locker_arrived(found, note)
	elif multiplayer.get_peers().has(slot.peer):
		s_locker.rpc_id(slot.peer, LockerStore.shared().state(slot.key_hash), found, note)


func _locker_arrived(found: Dictionary, note: String) -> void:
	if not found.is_empty():
		loot_found = found
	locker_note = note
	locker_changed.emit()


## The locker of the pilot here on this server, as LockerProgress files it ("" if nobody is playing here).
func locker_source() -> String:
	return LockerProgress.THIS_DEVICE if is_server else server_label


## Scraps, favourites, buys or changes a gun in the locker here (LockerStore.act).
func locker_action(action: String, uid: String, extra: String = "") -> void:
	if is_server:
		_locker_act(_slots.get(my_id), action, uid, extra)
	else:
		c_locker.rpc_id(1, action, uid, extra)


func _locker_act(slot: Slot, action: String, uid: String, extra: String) -> void:
	if slot == null or not loot or slot.pilot != null:
		return
	# A pause between requests, so nobody can keep the server busy writing files.
	var now := Time.get_ticks_msec()
	if now - slot.locker_at < 100:
		_send_locker(slot, {}, "One at a time, please.")
		return
	slot.locker_at = now
	var store := LockerStore.shared()
	var result := store.act(slot.key_hash, action, uid, extra)
	if result["ok"]:
		_save_lockers(store)
		_refit(slot)
	_send_locker(slot, {}, str(result["text"]))


## A gun on the mech was changed or scrapped: the next spawn has it as it is now.
func _refit(slot: Slot) -> void:
	var asked := slot.loadout.duplicate()
	var uids := {}
	for key: String in slot.loot:
		uids[key] = slot.loot[key]["uid"]
	asked["guns"] = uids
	slot.loot = LockerStore.shared().fitted(slot.key_hash, asked)


func _team_table() -> Dictionary:
	var table := {}
	for slot: Slot in _slots.values():
		table[slot.peer] = slot.team
	return table


## Every pilot's stats here, for everyone's stats board: [[peer, name, stats], ...].
func _pilot_stats() -> Array:
	var table: Array = []
	for slot: Slot in _slots.values():
		if _keeps_stats(slot):
			table.append([slot.peer, slot.pilot_name, slot.stats])
	return table


func _on_mech_hit(slot: Slot, result: Dictionary) -> void:
	if not multiplayer.get_peers().is_empty():
		s_hit.rpc(slot.peer, str(result["part"]), float(result["raw"]))


func _on_peer_left(peer: int) -> void:
	if not _slots.has(peer):
		return
	var slot: Slot = _slots[peer]
	_remove_mech(slot)
	_slots.erase(peer)
	if not _round_mode() or phase == Phase.WAITING or phase == Phase.FINISHED:
		_fill_bots()
	_broadcast_match()
	log_event("%s left (%d of %d players)" % [slot.pilot_name, _slots.size(), max_players])


func _broadcast_match() -> void:
	_apply_match(_match_state())
	if not multiplayer.get_peers().is_empty():
		s_match.rpc(_match_state())


func _match_state() -> Dictionary:
	var table: Array = []
	for slot: Slot in _slots.values():
		table.append([slot.peer, slot.pilot_name, slot.kills, slot.deaths, slot.team])
	return {"phase": int(phase), "time_left": time_left, "scores": table, "result": result_text, "round": round_number, "wins": team_wins, "pilot_stats": _pilot_stats(), "vote": {"options": vote_options, "votes": votes.values()}, "next_map": next_map, "teams": _team_table()}


func _send_snapshots() -> void:
	var entries: Array = []
	for slot: Slot in _slots.values():
		var mech := slot.mech
		if mech == null or not is_instance_valid(mech):
			continue
		entries.append([slot.peer, mech.global_position, mech.rotation.y, mech.velocity, mech.is_on_floor(), mech.aim_yaw, mech.aim_pitch, mech.rotation.x, mech.rotation.z, mech.shield_left, mech.blades_out, mech.crouching])
	s_state.rpc(_clock, entries)
	# Guided rockets change course in flight, so clients are told where they are as they go.
	var guided: Array = []
	for shot in get_tree().get_nodes_in_group("guided_shots"):
		if shot is Projectile and (shot as Projectile).authoritative and shot.is_inside_tree():
			guided.append((shot as Projectile).guided_state())
	if not guided.is_empty():
		s_guided.rpc(guided)
	for slot: Slot in _slots.values():
		# (Computer pilots have no game to send to.)
		if slot.is_local or slot.pilot != null or slot.mech == null or not is_instance_valid(slot.mech):
			continue
		var ammo := {}
		for weapon in slot.mech.weapons:
			ammo[weapon.mount_id] = weapon.ammo
			if weapon.magazine() > 0:
				ammo[weapon.mount_id + ":mag"] = [weapon.loaded, weapon.reload_left]
		# The lock-on rockets' lock: on whom (their peer) and how far it has got.
		var locked_peer := 0
		for other: Slot in _slots.values():
			if other.mech != null and other.mech == slot.mech.lock_target:
				locked_peer = other.peer
		ammo["lock"] = [locked_peer, slot.mech.lock_ratio if locked_peer != 0 else 0.0]
		ammo["cm"] = [slot.mech.countermeasure_charges, slot.mech.countermeasure_cooldown]
		ammo["shield_recharge"] = slot.mech.shield_recharge
		ammo["boost"] = slot.mech.boost_ratio()
		ammo["boost_locked"] = slot.mech.boost_locked
		ammo["air_speed"] = slot.mech.air_speed
		ammo["stalled"] = slot.mech.stalled
		ammo["vtol_hover"] = slot.mech.vtol_hover
		ammo["sniping"] = slot.mech.sniping
		ammo["aim_world"] = slot.mech.sniping or slot.mech.realigning
		ammo["oob"] = [slot.mech.out_of_bounds, slot.mech.near_edge, slot.mech.removed_out_of_bounds]
		s_self.rpc_id(slot.peer, ammo)


func _refresh_local_controller() -> void:
	if controller != null:
		controller.enabled = _controls_open() and local_mech != null and is_instance_valid(local_mech) and not local_mech.is_dead()


# ---- the battle area

## How long a mech may stay outside the battle area before it is out of the round.
const OUT_OF_BOUNDS_TIME := 10.0
var _bounds_map: String = "-"
var _bounds: Dictionary = {}


## The map's battle area ({radius, warn}), or {} for a map without one.
func battle_area() -> Dictionary:
	if rules == null:
		return {}
	if _bounds_map != rules.map:
		_bounds_map = rules.map
		_bounds = GameData.get_entry("maps", rules.map).get("boundary", {}) if rules.map != "field" else {}
	return _bounds


## Counts how long each mech has been outside the battle area, and takes one out of the round
## (destroyed, with nobody credited) once it has been out for OUT_OF_BOUNDS_TIME seconds.
func _check_bounds(delta: float) -> void:
	var area := battle_area()
	var counting := phase == Phase.ACTIVE or phase == Phase.WAITING
	for slot: Slot in _slots.values():
		var mech := slot.mech
		if mech == null or not is_instance_valid(mech) or mech.is_dead():
			continue
		if area.is_empty() or not counting:
			mech.out_of_bounds = 0.0
			mech.near_edge = false
			continue
		var radius := float(area["radius"])
		var from_middle := Vector2(mech.global_position.x, mech.global_position.z).length()
		mech.near_edge = from_middle > radius - float(area.get("warn", 50.0))
		if from_middle <= radius:
			mech.out_of_bounds = 0.0
			continue
		mech.out_of_bounds += delta
		if mech.out_of_bounds >= OUT_OF_BOUNDS_TIME:
			mech.removed_out_of_bounds = true
			# Nobody shot it: no kill, and no weapon XP, for whoever hit it last.
			mech.last_attacker = null
			mech.last_weapon = ""
			mech.hit_log.clear()
			log_event("%s left the battle area and is out of the round" % slot.pilot_name)
			mech.take_kill(null)


# ---- weapon XP

static func _as_dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


## What a server is remembered as for weapon XP: its address without the port or web parts.
static func label_for(address: String) -> String:
	var text := address.strip_edges()
	for scheme in ["wss://", "ws://"]:
		text = text.trim_prefix(scheme)
	text = text.get_slice("/", 0)
	if text.begins_with("["):
		return text.get_slice("]", 0).trim_prefix("[")
	if text.count(":") == 1:
		text = text.get_slice(":", 0)
	return text if text != "" else "server"


## Who a joining pilot is, from their key: their XP moves over from any older keys they had.
func _identify(slot: Slot, info: Dictionary) -> void:
	var raw := PlayerKey.normalize(str(info.get("key", "")))
	if raw == "":
		return
	var key_hash := PlayerKey.hash_of(raw)
	var store := XpStore.shared()
	var old_hashes: Array = []
	var old_list: Variant = info.get("old_keys", [])
	if old_list is Array:
		for old in (old_list as Array).slice(0, PlayerKey.KEEP_OLD):
			var cleaned := PlayerKey.normalize(str(old))
			if cleaned != "":
				old_hashes.append(PlayerKey.hash_of(cleaned))
	if store.migrate(key_hash, old_hashes):
		_save_xp(store)
		log_event("%s's weapon XP moved to their new key" % slot.pilot_name)
	if LockerStore.shared().migrate(key_hash, old_hashes):
		_save_lockers(LockerStore.shared())
	if store.retired(key_hash) or LockerStore.shared().retired(key_hash):
		log_event("%s joined with a recovery code that was replaced: no weapon XP for them" % slot.pilot_name)
		slot.set_meta("retired_key", true)
		return
	slot.key_hash = key_hash


## Sets a pilot's loadout, keeping only the upgrades their weapons have earned on this server.
func _set_loadout(slot: Slot, loadout: Variant) -> void:
	var clean := Loadout.sanitize(GameData.get_entry("mechs", slot.mech_id), loadout)
	var upgrades: Dictionary = clean.get("upgrades", {})
	var allowed := {}
	if upgrades_enabled and slot.key_hash != "":
		var store := XpStore.shared()
		for weapon_id in upgrades:
			var picks := WeaponUpgrades.clamp_picks(str(weapon_id), upgrades[weapon_id], store.level(slot.key_hash, str(weapon_id)))
			if picks.has(0) or picks.has(1):
				allowed[weapon_id] = picks
	if allowed.is_empty():
		clean.erase("upgrades")
	else:
		clean["upgrades"] = allowed
	# Guns from the locker here, and only ones that are really in it.
	slot.loot = LockerStore.shared().fitted(slot.key_hash, clean) if loot and slot.key_hash != "" else {}
	clean.erase("guns")
	slot.loadout = clean


func _slot_of(mech: Mech) -> Slot:
	if mech == null:
		return null
	for other: Slot in _slots.values():
		if other.mech == mech:
			return other
	return null


## Gives weapon XP for a kill: the weapon that landed the killing hit gets the kill, and every other
## weapon that did enough of the damage in the last few seconds gets an assist. Kills on computer
## pilots count for less. Only people earn XP, and only from enemies.
func _award_xp(victim: Slot, dead: Mech) -> void:
	var table := WeaponUpgrades.table()
	var mult := float(table.get("bot_mult", 0.5)) if victim.pilot != null else 1.0
	var window := int(float(table.get("assist_window", 10.0)) * 1000.0)
	var now := Time.get_ticks_msec()
	var by_mech := {}
	var total := 0.0
	for entry: Dictionary in dead.hit_log:
		if now - int(entry["at"]) > window or not is_instance_valid(entry["attacker"]):
			continue
		var attacker: Mech = entry["attacker"]
		var weapons: Dictionary = by_mech.get(attacker, {})
		weapons[entry["weapon"]] = float(weapons.get(entry["weapon"], 0.0)) + float(entry["amount"])
		by_mech[attacker] = weapons
		total += float(entry["amount"])
	var gains := {}
	var killer := _slot_of(dead.last_attacker)
	if killer != null and _earns_from(killer, victim) and WeaponUpgrades.has_tree(dead.last_weapon):
		gains[killer] = [[dead.last_weapon, int(round(float(table.get("kill", 100)) * mult)), "kill"]]
	for attacker: Mech in by_mech:
		var slot := _slot_of(attacker)
		if slot == null or not _earns_from(slot, victim):
			continue
		for weapon_id: String in by_mech[attacker]:
			if slot == killer and weapon_id == dead.last_weapon:
				continue
			if not WeaponUpgrades.has_tree(weapon_id) or float(by_mech[attacker][weapon_id]) < float(table.get("assist_share", 0.2)) * total:
				continue
			var list: Array = gains.get(slot, [])
			list.append([weapon_id, int(round(float(table.get("assist", 40)) * mult)), "assist"])
			gains[slot] = list
	if gains.is_empty():
		return
	var store := XpStore.shared()
	for slot: Slot in gains:
		var results: Array = []
		for gain: Array in gains[slot]:
			var result := store.add(slot.key_hash, gain[0], int(gain[1]), slot.pilot_name)
			results.append([gain[0], gain[1], gain[2], result["xp"], result["levelled_up"]])
			if result["levelled_up"]:
				log_event("%s's %s reached weapon level %d" % [slot.pilot_name, str(GameData.get_entry("weapons", gain[0]).get("name", gain[0])), int(result["level"])])
		_send_xp(slot, results)
	_save_xp(store)


func _earns_from(slot: Slot, victim: Slot) -> bool:
	return not career and slot != victim and slot.pilot == null and slot.key_hash != "" and (slot.team != victim.team or not _round_mode())


var _xp_save_warned := false


func _save_xp(store: XpStore) -> void:
	if not store.save() and not _xp_save_warned:
		_xp_save_warned = true
		log_event("Could not save weapon XP to %s: check the server may write to that folder" % store.path)


## Tells a pilot about XP they earned (and their totals here).
func _send_xp(slot: Slot, gains: Array) -> void:
	if slot.is_local:
		_show_xp(gains)
	elif slot.pilot == null and multiplayer.get_peers().has(slot.peer):
		s_xp.rpc_id(slot.peer, gains, XpStore.shared().weapons(slot.key_hash) if slot.key_hash != "" else {}, slot.has_meta("retired_key"))


## Shows earned XP on the local pilot's HUD, with a level-up message and sound.
func _show_xp(gains: Array) -> void:
	for gain: Variant in gains:
		if not (gain is Array and (gain as Array).size() >= 5):
			continue
		var weapon_id := str(gain[0])
		var name := str(GameData.get_entry("weapons", weapon_id).get("name", weapon_id))
		xp_events.append([weapon_id, int(gain[1]), str(gain[2])])
		if hud == null:
			continue
		hud.xp_popup("+%d XP  %s%s" % [int(gain[1]), name, "  (assist)" if str(gain[2]) == "assist" else ""])
		if bool(gain[4]):
			var level := WeaponUpgrades.level_for(int(gain[3]))
			var text := "%s reached level %d\nPick an upgrade in Manage mechs" % [name, level]
			if not PlayerKey.backed_up():
				text += "\nBack up your key: Options > Account"
			hud.level_up(text)


# ---- remote calls, client to server

## First message from a client: who they are and which versions they have.
@rpc("any_peer", "call_remote", "reliable")
func c_hello(info: Dictionary) -> void:
	if not is_server:
		return
	var peer := multiplayer.get_remote_sender_id()
	if _slots.has(peer):
		return
	var reason := _check_hello(info)
	if reason != "":
		s_rejected.rpc_id(peer, reason)
		log_event("Turned away a player: %s" % reason)
		get_tree().create_timer(0.4).timeout.connect(func() -> void:
			if multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer):
				multiplayer.multiplayer_peer.disconnect_peer(peer))
		return
	var existing: Array = []
	for slot: Slot in _slots.values():
		if slot.mech != null and is_instance_valid(slot.mech):
			existing.append(_spawn_info(slot))
	s_welcome.rpc_id(peer, {
		"your_id": peer,
		"server_name": server_name,
		"ruleset_id": rules.id,
		"ruleset": rules.to_dict(),
		# A map made in the map editor is only on the server, so it goes with the welcome.
		"map_def": GameData.get_entry("maps", rules.map) if MapStore.is_custom(rules.map) else {},
		"mechs": existing,
		"match": _match_state(),
		"team_choice": team_choice,
		"loot": loot,
	})
	var slot := _add_slot(peer, _clean_name(str(info["name"])), str(info["mech"]))
	slot.stats = StatsStore.clean_record(info.get("stats", {}))
	_identify(slot, info)
	_set_loadout(slot, info.get("loadout", {}))
	slot.paint = PaintScheme.clean(str(info.get("paint", "")))
	slot.paints = _clean_paints(info.get("paints", {}))
	log_event("%s joined in a %s from %s (%d of %d players)" % [slot.pilot_name, slot.mech_id, _address_of(peer), _slots.size(), max_players])
	_send_xp(slot, [])
	_send_locker(slot)
	# A computer pilot gives up its seat (at once in a free-for-all or while waiting; at the next
	# round in a round match, so nobody vanishes from a fight).
	if not _round_mode() or phase == Phase.WAITING or phase == Phase.FINISHED:
		_fill_bots()
	# In a round match a late arrival waits for the next round, so nobody joins a fight half way.
	if _joins_now():
		_spawn_mech(slot, _start_index(slot))
	_broadcast_match()


## Whether a pilot who arrives now gets a mech at once. In a round match, one arriving after the
## round has begun waits for the next round.
func _joins_now() -> bool:
	return not (_round_mode() and (phase == Phase.ACTIVE or phase == Phase.ROUND_OVER or phase == Phase.FINISHED))


func _check_hello(info: Dictionary) -> String:
	# Only the same release plays together.
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	if str(info.get("version", "")) != version:
		return "Different game version (you have %s, this server runs %s). Update the game." % [str(info.get("version", "an older one")), version]
	if int(info.get("protocol", -1)) != NetProtocol.VERSION:
		return "Different game version (network protocol %d, this server uses %d)" % [int(info.get("protocol", -1)), NetProtocol.VERSION]
	if int(info.get("balance", -1)) != GameData.balance_version():
		return "Balance version mismatch (you have %d, this server uses %d). Update the game." % [int(info.get("balance", -1)), GameData.balance_version()]
	if password != "" and str(info.get("password", "")) != password:
		return "Wrong password" if str(info.get("password", "")) != "" else "This game needs a password"
	if _humans() >= max_players:
		return "The server is full"
	if not GameData.ids("mechs").has(str(info.get("mech", ""))):
		return "Unknown mech '%s'" % str(info.get("mech", ""))
	return ""


func _clean_name(text: String) -> String:
	var cleaned := text.strip_edges().strip_escapes().left(20)
	return cleaned if cleaned != "" else "Pilot"


## A pilot's choice of mech and loadout for their next spawn.
@rpc("any_peer", "call_remote", "reliable")
func c_choose(mech_id: String, loadout: Dictionary) -> void:
	if is_server:
		_apply_choice(_slots.get(multiplayer.get_remote_sender_id()), mech_id, loadout)


## A pilot's call from the voice menu.
@rpc("any_peer", "call_remote", "reliable")
func c_voice(id: String) -> void:
	if is_server:
		_voice(_slots.get(multiplayer.get_remote_sender_id()), id)


## Something a pilot does in their gun locker.
@rpc("any_peer", "call_remote", "reliable")
func c_locker(action: String, uid: String, extra: String) -> void:
	if is_server:
		_locker_act(_slots.get(multiplayer.get_remote_sender_id()), action.left(16), uid.left(32), extra.left(16))


## A pilot is ready for the next round.
@rpc("any_peer", "call_remote", "reliable")
func c_ready() -> void:
	if is_server:
		_mark_ready(_slots.get(multiplayer.get_remote_sender_id()))


## The pilot's controls for one frame.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_input(data: Array) -> void:
	if not is_server:
		return
	var slot: Slot = _slots.get(multiplayer.get_remote_sender_id())
	if slot == null or slot.mech == null or not is_instance_valid(slot.mech):
		return
	if slot.mech.is_dead() or not _controls_open():
		slot.mech.controls.clear()
		return
	NetProtocol.apply_input(slot.mech.controls, data)
	if data != slot.last_input:
		slot.last_input = data.duplicate()
		slot.idle_for = 0.0


# ================================================================ CLIENT

func _on_connected() -> void:
	my_id = multiplayer.get_unique_id()
	c_hello.rpc_id(1, hello_info())


## What this game tells a server on joining: who it is, the versions, the pilot and their stats.
func hello_info() -> Dictionary:
	return {
		"key": PlayerKey.key(),
		"old_keys": PlayerKey.old_keys(),
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"protocol": NetProtocol.VERSION,
		"balance": test_balance if test_balance >= 0 else GameData.balance_version(),
		"name": _pilot_name,
		"mech": _mech_choice,
		"loadout": _loadout_choice,
		"paint": LoadoutStore.paint_for(_mech_choice),
		"paints": LoadoutStore.paints(),
		"stats": StatsStore.mine(),
		"password": LaunchConfig.join_password,
	}


func _client_tick(delta: float) -> void:
	_render_time += delta
	for peer in _display_mechs:
		var mech: Mech = _display_mechs[peer]
		if is_instance_valid(mech):
			_place_display_mech(peer, mech)
	if local_mech != null and is_instance_valid(local_mech):
		var data: Array
		var world_aim := local_mech.sniping or local_mech.realigning or local_mech.aim_held()
		var sent_yaw := local_mech.aim_yaw
		var sent_pitch := local_mech.aim_pitch
		if world_aim:
			# The aim as a world heading and elevation, so the server holds it still while the body turns.
			var dir := local_mech.aim_world_dir()
			sent_yaw = atan2(-dir.x, -dir.z)
			sent_pitch = asin(clampf(dir.y, -1.0, 1.0))
		if local_mech.is_dead() or not _controls_open():
			data = NetProtocol.pack_input(MechControls.new(), local_mech.aim_yaw, local_mech.aim_pitch)
		else:
			local_mech.controls.aim_world = world_aim
			data = NetProtocol.pack_input(local_mech.controls, sent_yaw, sent_pitch)
		c_input.rpc_id(1, data)
		_refresh_local_controller()


## Moves a display mech to where it was `INTERP_DELAY` ago, blending the two snapshots around that time.
func _place_display_mech(peer: int, mech: Mech) -> void:
	var buffer: Array = _buffers.get(peer, [])
	if buffer.is_empty():
		return
	var first: Dictionary = buffer[0]
	var last: Dictionary = buffer[buffer.size() - 1]
	var pos: Vector3
	var yaw: float
	var vel: Vector3
	var aim_yaw: float
	var aim_pitch: float
	var tilt := Vector2.ZERO
	var grounded: bool
	if _render_time <= float(first["t"]):
		pos = first["pos"]; yaw = first["yaw"]; vel = first["vel"]
		aim_yaw = first["ay"]; aim_pitch = first["ap"]; grounded = first["gr"]
		tilt = Vector2(first["rx"], first["rz"])
	elif _render_time >= float(last["t"]):
		# Ran out of snapshots (a late packet): carry on at the last known speed for a moment.
		var gap := minf(_render_time - float(last["t"]), 0.15)
		pos = (last["pos"] as Vector3) + (last["vel"] as Vector3) * gap
		yaw = last["yaw"]; vel = last["vel"]
		aim_yaw = last["ay"]; aim_pitch = last["ap"]; grounded = last["gr"]
		tilt = Vector2(last["rx"], last["rz"])
	else:
		var index := 0
		while index < buffer.size() - 2 and float(buffer[index + 1]["t"]) < _render_time:
			index += 1
		var a: Dictionary = buffer[index]
		var b: Dictionary = buffer[index + 1]
		var span := float(b["t"]) - float(a["t"])
		var f := clampf((_render_time - float(a["t"])) / span, 0.0, 1.0) if span > 0.0 else 1.0
		pos = (a["pos"] as Vector3).lerp(b["pos"], f)
		yaw = lerp_angle(float(a["yaw"]), float(b["yaw"]), f)
		vel = (a["vel"] as Vector3).lerp(b["vel"], f)
		aim_yaw = lerp_angle(float(a["ay"]), float(b["ay"]), f)
		aim_pitch = lerpf(float(a["ap"]), float(b["ap"]), f)
		grounded = a["gr"]
		tilt = Vector2(lerpf(a["rx"], b["rx"], f), lerpf(a["rz"], b["rz"], f))
	if mech == local_mech and (mech.sniping or mech.realigning):
		# The mech is swinging round under the pilot's aim: keep the aim fixed in the world.
		mech.aim_yaw = wrapf(mech.aim_yaw - wrapf(yaw - mech.rotation.y, -PI, PI), -PI, PI)
	mech.global_position = pos
	mech.rotation = Vector3(tilt.x, yaw, tilt.y)
	mech.velocity = vel
	mech.shield_left = float(last.get("sh", 0.0))
	mech.blades_out = bool(last.get("bl", false))
	mech.crouching = bool(last.get("cr", false))
	mech.remote_grounded = grounded
	if mech.is_flying():
		mech.landed = grounded
	if mech != local_mech:
		# The local pilot's own head turns at once from their own input.
		mech.aim_yaw = aim_yaw
		mech.aim_pitch = aim_pitch


func _client_spawn(info: Dictionary) -> void:
	var peer := int(info["peer"])
	_client_despawn(peer)
	var mech := Mech.create_remote(str(info["mech_id"]), rules, str(info.get("paint", "")), info.get("loadout", {}), info.get("guns", {}))
	mech.team = int(info["team"])
	mech.pilot_name = str(info.get("name", ""))
	mech.def["noise_mult"] = clampf(float(info.get("noise", 1.0)), 0.1, 1.0)
	mechs_root.add_child(mech)
	mech.global_transform = Transform3D(Basis(Vector3.UP, float(info["yaw"])), info["pos"])
	mech.mirror_state(info["state"])
	_display_mechs[peer] = mech
	_buffers[peer] = []
	if peer == my_id:
		local_mech = mech
		mech.make_player()
		controller.mech = mech
		hud.bind(mech, rules)
		_refresh_local_controller()


func _client_despawn(peer: int) -> void:
	if _display_mechs.has(peer):
		var mech: Mech = _display_mechs[peer]
		if is_instance_valid(mech):
			mech.queue_free()
		if mech == local_mech:
			local_mech = null
		_display_mechs.erase(peer)
	_buffers.erase(peer)


# ---- remote calls, server to clients

@rpc("authority", "call_remote", "reliable")
func s_welcome(info: Dictionary) -> void:
	rules = Ruleset.from_dict(info["ruleset"], str(info["ruleset_id"]))
	if MapStore.is_custom(rules.map) and info.get("map_def", {}) is Dictionary and not info.get("map_def", {}).is_empty():
		MapStore.receive(rules.map, info["map_def"])
	server_name = str(info["server_name"])
	team_choice = bool(info.get("team_choice", false))
	loot = bool(info.get("loot", false))
	world_ready.emit(rules)
	_apply_match(info["match"])
	for mech_info: Dictionary in info["mechs"]:
		_client_spawn(mech_info)
	connected = true
	joined.emit()


## Changes to this pilot's stats from the match server (see StatsStore).
@rpc("authority", "call_remote", "reliable")
func s_stats(change: Dictionary) -> void:
	StatsStore.apply(change)
	StatsStore.save()


@rpc("authority", "call_remote", "reliable")
func s_rejected(reason: String) -> void:
	connected = false
	rejected.emit(reason)


@rpc("authority", "call_remote", "reliable")
func s_spawn(info: Dictionary) -> void:
	if connected:
		_client_spawn(info)


@rpc("authority", "call_remote", "reliable")
func s_despawn(peer: int) -> void:
	_client_despawn(peer)


## Damage that the server decided, replayed here so the copy matches. `part` is the part that
## really took the damage.
@rpc("authority", "call_remote", "reliable")
func s_hit(peer: int, part: String, raw_damage: float) -> void:
	var mech: Mech = _display_mechs.get(peer)
	if mech != null and is_instance_valid(mech):
		mech.take_hit(part, raw_damage)
		_refresh_local_controller()


@rpc("authority", "call_remote", "reliable")
func s_match(state: Dictionary) -> void:
	_apply_match(state)


@rpc("authority", "call_remote", "reliable")
func s_beam(from: Vector3, to: Vector3, color_html: String, width: float, fade: float) -> void:
	Mech.spawn_beam(mechs_root, from, to, Color.html(color_html), width, fade)


## A weapon went off somewhere: play its sound for this client too.
@rpc("authority", "call_remote", "unreliable")
func s_sound(clip: String, pos: Vector3, team: int) -> void:
	Sfx.play_at(mechs_root, clip, pos, 0.0, 1.0, team)


## The voice menu's call couldn't be made.
@rpc("authority", "call_remote", "reliable")
func s_voice_failed(reason: String) -> void:
	voice_failed.emit(reason)


## A teammate said something over the radio (`mine`: it was this pilot, from the voice menu).
@rpc("authority", "call_remote", "reliable")
func s_radio(who: String, text: String, kind: String, enemy_at: Vector3, mine: bool) -> void:
	var line := {"name": who, "text": text, "kind": kind, "mine": mine}
	if enemy_at != Vector3.INF:
		line["enemy_at"] = enemy_at
	radio_heard.emit(line)


## Someone fired flares, a smoke screen or the Thruster, or a shield stopped a shot or rammed someone: show it (the server has already dealt with what it does).
@rpc("authority", "call_remote", "reliable")
func s_countermeasure(what: String, at: Vector3, extra: Vector3) -> void:
	Countermeasures.show_effect(mechs_root, what, at, extra)


## A mech swung a claw, jaw or talon: play the strike on its display copy.
@rpc("authority", "call_remote", "unreliable")
func s_melee(peer: int, mount_id: String) -> void:
	if _display_mechs.has(peer) and is_instance_valid(_display_mechs[peer]):
		(_display_mechs[peer] as Mech).play_strike(mount_id)


@rpc("authority", "call_remote", "unreliable")
func s_tracer(from: Vector3, to: Vector3, color_html: String) -> void:
	Mech.spawn_tracer(mechs_root, from, to, Color.html(color_html))


## A projectile left a muzzle. The client flies a display copy the same way.
@rpc("authority", "call_remote", "reliable")
func s_projectile(info: Dictionary) -> void:
	if not (info.get("pos") is Vector3 and info.get("vel") is Vector3):
		return
	var shot := Projectile.from_info(info)
	_shots[shot.id] = shot
	shot.tree_exited.connect(func() -> void: _shots.erase(shot.id))
	mechs_root.add_child(shot)
	shot.global_position = info["pos"]


## Where the guided rockets are now (and their lasers), a few times a second.
@rpc("authority", "call_remote", "unreliable_ordered")
func s_guided(states: Array) -> void:
	for state in states:
		if not (state is Array) or (state as Array).size() < 6:
			continue
		var shot: Projectile = _shots.get(int(state[0]))
		if shot != null and is_instance_valid(shot) and shot.is_inside_tree():
			shot.apply_guided_state(state)


## The server says a projectile ended: remove the copy and show the burst.
@rpc("authority", "call_remote", "reliable")
func s_projectile_end(id: int, pos: Vector3, exploded: bool) -> void:
	var shot: Projectile = _shots.get(id)
	if shot != null and is_instance_valid(shot):
		if exploded:
			Projectile.spawn_explosion(mechs_root, pos, shot.splash_radius, shot.color)
		shot.queue_free()
	_shots.erase(id)


## Where every mech is, a few times a second.
@rpc("authority", "call_remote", "unreliable_ordered")
func s_state(server_time: float, entries: Array) -> void:
	var target := server_time - NetProtocol.INTERP_DELAY
	if not _have_clock or absf(_render_time - target) > 0.25:
		_render_time = target
		_have_clock = true
	else:
		_render_time = lerpf(_render_time, target, 0.1)
	for entry: Array in entries:
		var peer := int(entry[0])
		if not _buffers.has(peer):
			continue
		var buffer: Array = _buffers[peer]
		buffer.append({"t": server_time, "pos": entry[1], "yaw": entry[2], "vel": entry[3], "gr": entry[4], "ay": entry[5], "ap": entry[6], "rx": entry[7], "rz": entry[8], "sh": float(entry[9]) if entry.size() > 9 else 0.0, "bl": bool(entry[10]) if entry.size() > 10 else false, "cr": bool(entry[11]) if entry.size() > 11 else false})
		while buffer.size() > 12:
			buffer.pop_front()


## Private details for the local pilot: ammunition.
@rpc("authority", "call_remote", "unreliable_ordered")
func s_self(ammo: Dictionary) -> void:
	if local_mech == null or not is_instance_valid(local_mech):
		return
	for weapon in local_mech.weapons:
		if ammo.has(weapon.mount_id):
			weapon.ammo = int(ammo[weapon.mount_id])
		if ammo.get(weapon.mount_id + ":mag") is Array and (ammo[weapon.mount_id + ":mag"] as Array).size() == 2:
			weapon.loaded = int(ammo[weapon.mount_id + ":mag"][0])
			weapon.reload_left = float(ammo[weapon.mount_id + ":mag"][1])
	local_mech.set_boost(float(ammo.get("boost", 1.0)), bool(ammo.get("boost_locked", false)))
	local_mech.shield_recharge = float(ammo.get("shield_recharge", 0.0))
	local_mech.air_speed = float(ammo.get("air_speed", -1.0))
	local_mech.stalled = bool(ammo.get("stalled", false))
	local_mech.vtol_hover = bool(ammo.get("vtol_hover", false))
	local_mech.realigning = bool(ammo.get("aim_world", false)) and not bool(ammo.get("sniping", false))
	local_mech.set_sniping(bool(ammo.get("sniping", false)))
	var oob: Variant = ammo.get("oob", [])
	if oob is Array and (oob as Array).size() == 3:
		local_mech.out_of_bounds = float(oob[0])
		local_mech.near_edge = bool(oob[1])
		local_mech.removed_out_of_bounds = bool(oob[2])
	var cm: Variant = ammo.get("cm", [])
	if cm is Array and (cm as Array).size() == 2:
		local_mech.countermeasure_charges = int(cm[0])
		local_mech.countermeasure_cooldown = float(cm[1])
	var lock: Variant = ammo.get("lock", [])
	if lock is Array and (lock as Array).size() == 2:
		var peer := int(lock[0])
		local_mech.lock_target = _display_mechs.get(peer) if peer != 0 and _display_mechs.has(peer) and is_instance_valid(_display_mechs[peer]) else null
		local_mech.lock_ratio = float(lock[1]) if local_mech.lock_target != null else 0.0


## Weapon XP for the local pilot: what was just earned ([[weapon, xp, kind, total, levelled_up], ...])
## and the totals for every weapon on this server.
@rpc("authority", "call_remote", "reliable")
func s_xp(gains: Array, totals: Dictionary, retired: bool) -> void:
	XpProgress.remember(server_label, totals)
	if retired and hud != null:
		hud.flash("This recovery code was replaced by a newer one.\nWeapon XP is not saved here: restore your newest code in Options > Account.", 6.0)
	_show_xp(gains)


## The pilot's gun locker on this server, any loot they just got, and what the server has to say.
@rpc("authority", "call_remote", "reliable")
func s_locker(state: Dictionary, found: Dictionary, note: String) -> void:
	LockerProgress.remember(server_label, state)
	var clean := {}
	if not found.is_empty():
		clean = {"scrap": int(found.get("scrap", 0))}
		for key: String in ["guns", "melted"]:
			var list: Variant = found.get(key, [])
			clean[key] = (list as Array).filter(func(g: Variant) -> bool: return Guns.valid(g)) if list is Array else []
	_locker_arrived(clean, note)


# ---------------------------------------------------------------- shared

func _apply_match(state: Dictionary) -> void:
	phase = int(state["phase"]) as Phase
	time_left = float(state["time_left"])
	scores = state["scores"]
	result_text = str(state["result"])
	round_number = int(state.get("round", 0))
	if phase != Phase.FINISHED:
		loot_found = {}
	team_wins = state.get("wins", [0, 0])
	pilot_stats = state.get("pilot_stats", []) if state.get("pilot_stats") is Array else []
	var vote_state: Variant = state.get("vote", {})
	if not is_server and vote_state is Dictionary:
		vote_options = vote_state.get("options", []) if vote_state.get("options") is Array else []
		vote_counts = vote_state.get("votes", []) if vote_state.get("votes") is Array else []
	elif is_server:
		vote_counts = votes.values()
	next_map = str(state.get("next_map", ""))
	teams = state.get("teams", {}) if state.get("teams") is Dictionary else {}
	_refresh_local_controller()
	match_changed.emit()


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	if not is_server and phase == Phase.ACTIVE:
		time_left = maxf(0.0, time_left - delta)
	hud.set_timer(time_left if phase == Phase.ACTIVE else -1.0)
	var parts: Array[String] = []
	if rules != null and rules.is_round_match():
		var mine := 0
		for row: Array in scores:
			if int(row[0]) == my_id:
				mine = int(row[4])
		parts.append("Round %d   %s  %d - %d  %s   (first to %d)" % [maxi(1, round_number), team_names[0], team_wins[0], team_wins[1], team_names[1], rules.rounds_to_win()])
		if mine > 0 and not career:
			parts.append("You are on team %d" % mine)
	else:
		for row: Array in scores:
			parts.append("%s %d" % [row[1], row[2]])
	hud.set_scoreline("   ".join(parts))
	var message := ""
	var dead := local_mech != null and is_instance_valid(local_mech) and local_mech.is_dead()
	match phase:
		Phase.WAITING:
			if rules != null and rules.is_round_match():
				message = "Waiting for pilots on both teams\n%d / %d pilots" % [_pilot_total(), max_players]
			else:
				message = "Waiting for an opponent\n%d / %d pilots" % [_pilot_total(), max_players]
		Phase.COUNTDOWN:
			var count := str(ceili(_phase_left)) if is_server else "Get ready"
			if rules.is_round_match() and round_number == 1 and not career:
				message = "Choose your mech and loadout"
			else:
				message = "Round %d\n%s" % [round_number, count] if rules.is_round_match() else count
		Phase.ROUND_OVER:
			# Story mode flies the mech you own, so there's nothing to choose between rounds.
			message = result_text if career else "%s\nChoose your mech for the next round" % result_text
		Phase.FINISHED:
			message = "%s\n%s" % [result_text, "Back to the team garage shortly" if career else "Next match shortly"]
			# Team matches show loot on the panel between matches; a free-for-all has none.
			if not _round_mode() and not loot_found.is_empty():
				for g: Dictionary in loot_found.get("guns", []):
					message += "\nFound: %s (%s)" % [Guns.gun_name(g), Guns.summary(g)]
				message += "\n+%d scrap" % int(loot_found.get("scrap", 0))
	if phase == Phase.ACTIVE and local_mech == null and rules != null and rules.is_round_match():
		message = "Round in progress\nYou join the next round"
	if dead and phase != Phase.FINISHED and phase != Phase.ROUND_OVER:
		message = "DESTROYED\nWaiting for the next round" if rules.one_life else "DESTROYED\nRespawning shortly"
	# Leaving the battle area: a warning near its edge, then a countdown once outside it.
	var warning := false
	if local_mech != null and is_instance_valid(local_mech):
		if dead and local_mech.removed_out_of_bounds and phase != Phase.FINISHED and phase != Phase.ROUND_OVER:
			message = "OUT OF BOUNDS\nYou left the battle area: %s" % ("out of this round" if rules.one_life else "respawning shortly")
			warning = true
		elif not dead and local_mech.out_of_bounds > 0.0:
			message = "OUT OF BOUNDS\nReturn to the battle area  %d" % ceili(maxf(0.0, OUT_OF_BOUNDS_TIME - local_mech.out_of_bounds))
			warning = true
		elif not dead and local_mech.near_edge and message == "":
			message = "Edge of the battle area\nTurn back"
			warning = true
	hud.show_message(message, warning)


func _pilot_total() -> int:
	return _slots.size() if is_server else scores.size()
