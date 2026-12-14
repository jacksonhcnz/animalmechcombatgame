extends SceneTree
## Hosting: the host settings (defaults, cleaning, the ruleset they make, presets), the command
## line a dedicated server is started with, and a hosted match: the name, password and size,
## computer pilots filling the seats, team balance and picking teams, map rotation in order,
## shuffled and by vote (with the world rebuilt on the new map), respawn rounds, LAN visibility,
## the idle kick, and the host screen. Run with:
##   godot --headless --path . --script tests/host_test.gd

var _checks := 0
var _failures := 0
var _port := 17890


func _initialize() -> void:
	OldWeapons.use()
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: host test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _run() -> void:
	HostSettings.path = "user://host_test_settings.json"
	if FileAccess.file_exists(HostSettings.path):
		DirAccess.remove_absolute(HostSettings.path)
	StatsStore.path = "user://host_test_stats.json"
	StatsStore.reset()
	await process_frame
	_settings()
	_presets()
	_command_line()
	await _hosted_match()
	await _rotation()
	await _vote()
	await _respawn_rounds()
	await _team_choice()
	await _dedicated()
	await _screen()
	for file in [HostSettings.path, StatsStore.path]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)
	print("host_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _settings() -> void:
	var d := HostSettings.defaults()
	_check(HostSettings.server_name_for(d, "Vex") == "Vex's Game", "the default name is the pilot's game")
	_check(d["password"] == "" and d["max_players"] == 6 and d["maps"] == [] and d["best_of"] == 5 and d["round_time"] == 300, "defaults: no password, 6 players, all maps, best of 5, 5 minutes")
	_check(HostSettings.rotation_maps(d) == HostSettings.all_maps(false) and HostSettings.all_maps(false).size() == GameData.ids("maps").size(), "all maps means every built-in map")
	var bad := HostSettings.clean({"server_name": "  My\tServer  ", "max_players": 99, "mode": "chaos", "best_of": 4, "round_time": "300", "bots": "yes", "maps": ["crater_town", "crater_town", "nowhere"], "idle_kick": 7, "junk": true})
	_check(bad["server_name"] == "MyServer" and bad["max_players"] == NetProtocol.MAX_PLAYERS and bad["mode"] == "teams" and bad["best_of"] == 5, "bad values fall back or are kept in range (%s)" % bad)
	_check(bad["round_time"] == 300 and bad["bots"] == true and bad["idle_kick"] == 300 and not bad.has("junk"), "numbers as text are read; unknown keys dropped")
	_check(HostSettings.rotation_maps(bad) == ["crater_town"], "a map that doesn't exist is left out of the rotation")
	var teams := HostSettings.ruleset(HostSettings.clean({"mode": "teams", "best_of": 3, "round_time": 180, "lives": "respawn", "friendly_fire": true, "maps": ["mesa_basin"]}))
	_check(teams.best_of == 3 and teams.match_time == 180.0 and not teams.one_life and teams.friendly_fire and teams.map == "mesa_basin" and teams.swap_ends, "team settings make a best-of-3 round match with respawns and friendly fire")
	var ffa := HostSettings.ruleset(HostSettings.clean({"mode": "ffa", "rules": "hardcore", "round_time": 600}))
	_check(ffa.best_of == 0 and not ffa.one_life and ffa.match_time == 600.0 and not ffa.hud and ffa.display_name == "Free-for-all (Hardcore)", "free-for-all on hardcore rules: %s" % ffa.display_name)


func _presets() -> void:
	_check(HostSettings.last() == HostSettings.defaults() and HostSettings.preset_names().is_empty(), "nothing saved yet")
	HostSettings.save_last({"max_players": 4, "password": "hunter2"})
	_check(HostSettings.last()["max_players"] == 4 and HostSettings.last()["password"] == "hunter2", "the last settings are remembered")
	_check(HostSettings.save_preset(" Friday night ", {"mode": "ffa"}) == "Friday night" and HostSettings.save_preset("  ", {}) == "", "a preset needs a name")
	HostSettings.save_preset("Ace league", {"best_of": 9})
	_check(HostSettings.preset_names() == ["Ace league", "Friday night"], "presets are listed by name")
	_check(HostSettings.preset("Friday night")["mode"] == "ffa" and HostSettings.preset("Ace league")["best_of"] == 9, "and load back")
	HostSettings.delete_preset("Ace league")
	_check(HostSettings.preset_names() == ["Friday night"] and HostSettings.last()["max_players"] == 4, "deleting one keeps the rest")


func _command_line() -> void:
	LaunchConfig.host = {}
	LaunchConfig.from_args(PackedStringArray(["--server", "--ruleset=standard_match", "--map=crater_town", "--max-players=8"]))
	_check(LaunchConfig.host.is_empty(), "an old-style server command line runs without host settings, as before")
	LaunchConfig.from_args(PackedStringArray(["--server", "--server-name=Sydney 1", "--max-players=8", "--mode=ffa", "--rules=arcade", "--maps=cliff_falls,mesa_basin", "--rotation=vote", "--round-time=600", "--bots=on", "--bot-level=hard", "--friendly-fire=on", "--lan=off", "--idle-kick=0", "--password=s3cret"]))
	var h := LaunchConfig.host
	_check(h["server_name"] == "Sydney 1" and h["max_players"] == 8 and h["mode"] == "ffa" and h["rules"] == "arcade", "a server's name, size, mode and rules (%s)" % h)
	_check(h["maps"] == ["cliff_falls", "mesa_basin"] and h["rotation"] == "vote" and h["round_time"] == 600, "its rotation and time")
	_check(h["bots"] and h["bot_level"] == "hard" and h["friendly_fire"] and not h["lan_visible"] and h["idle_kick"] == 0 and h["password"] == "s3cret", "bots, friendly fire, LAN, idle kick and password")
	LaunchConfig.from_args(PackedStringArray(["--server", "--maps=all", "--best-of=3", "--teams=choose", "--lives=respawn"]))
	_check(LaunchConfig.host["maps"] == [] and LaunchConfig.host["best_of"] == 3 and LaunchConfig.host["teams"] == "choose" and LaunchConfig.host["lives"] == "respawn", "all maps, best of 3, choose teams, respawns")
	LaunchConfig.from_args(PackedStringArray(["--maps=mesa_basin", "--bots=on", "--server"]))
	_check(LaunchConfig.host.get("maps", []) == ["mesa_basin"], "host settings given before --server still count")
	LaunchConfig.from_args(PackedStringArray([]))
	_check(LaunchConfig.host.is_empty(), "and don't linger into the next run")
	LaunchConfig.from_args(PackedStringArray(["--join=10.0.0.5", "--password=letmein"]))
	_check(LaunchConfig.join_password == "letmein", "a joining game takes a password")
	LaunchConfig.host = {}
	LaunchConfig.join_password = ""
	LaunchConfig.mode = ""


## A match scene's world, a session and a listen server with these settings.
class Hosted:
	var world: Node3D
	var session: NetSession
	var built: Array = []


func _host(tree_root: Node, settings: Dictionary, local: bool = true) -> Hosted:
	var h := Hosted.new()
	h.world = Node3D.new()
	tree_root.add_child(h.world)
	var mechs := Node3D.new()
	h.world.add_child(mechs)
	h.session = NetSession.new()
	h.session.mechs_root = mechs
	h.session.hud = Hud.new()
	h.world.add_child(h.session.hud)
	h.session.controller = PlayerController.new()
	h.world.add_child(h.session.controller)
	h.session.map_changed.connect(func(rules: Ruleset) -> void: h.built.append(rules.map))
	h.world.add_child(h.session)
	_port += 1
	var player := {"name": "Vex", "mech": "lion", "loadout": {}} if local else {}
	var error := h.session.start_server(_port, "", "", 2, player, "", settings)
	_check(error == OK, "a hosted server starts (port %d)" % _port)
	return h


func _bots(session: NetSession) -> Array:
	return session._slots.values().filter(func(slot: NetSession.Slot) -> bool: return slot.pilot != null)


func _hosted_match() -> void:
	var h := _host(root, {"password": "hunter2", "maps": ["mesa_basin"]})
	var s := h.session
	await process_frame
	_check(s.server_name == "Vex's Game" and s.max_players == 6 and s.password == "hunter2", "named after the pilot, 6 seats, a password")
	_check(s.rules.best_of == 5 and s.rules.match_time == 300.0 and s.rules.one_life and s.rules.map == "mesa_basin", "best of 5, 5-minute rounds, one life, on mesa basin")
	_check(s._discovery_info()["locked"] == true and s._discovery_info()["map"] == "Mesa Basin", "the LAN list shows it locked, on Mesa Basin")
	_check(s._check_hello({"version": str(ProjectSettings.get_setting("application/config/version", "")), "protocol": NetProtocol.VERSION, "balance": GameData.balance_version(), "mech": "lion"}) == "This game needs a password", "joining without the password is refused")
	_check(s._check_hello({"version": str(ProjectSettings.get_setting("application/config/version", "")), "protocol": NetProtocol.VERSION, "balance": GameData.balance_version(), "mech": "lion", "password": "nope"}) == "Wrong password", "a wrong password is refused")
	_check(s._check_hello({"version": str(ProjectSettings.get_setting("application/config/version", "")), "protocol": NetProtocol.VERSION, "balance": GameData.balance_version(), "mech": "lion", "password": "hunter2"}) == "", "the right password gets in")
	s._server_tick(0.1)
	_check(_bots(s).size() == 5, "bots fill the five empty seats (%d)" % _bots(s).size())
	_check(s._team_size(1) == 3 and s._team_size(2) == 3, "three a side")
	_check(s.phase == NetSession.Phase.COUNTDOWN, "the host can play straight away against them")
	# A person joins: a bot from the bigger team makes room (at once, before the match is under way).
	s._add_slot(2, "Ann", "lion")
	s._fill_bots()
	_check(_bots(s).size() == 4 and s._team_size(1) == 3 and s._team_size(2) == 3, "a person joining takes a bot's seat; still three a side (%d v %d)" % [s._team_size(1), s._team_size(2)])
	_check(s._check_hello({"version": str(ProjectSettings.get_setting("application/config/version", "")), "protocol": NetProtocol.VERSION, "balance": GameData.balance_version(), "mech": "lion", "password": "hunter2"}) == "", "bots don't make the server full")
	for i in 4:
		s._add_slot(10 + i, "P%d" % i, "lion")
	s._fill_bots()
	_check(_bots(s).is_empty() and s._check_hello({"version": str(ProjectSettings.get_setting("application/config/version", "")), "protocol": NetProtocol.VERSION, "balance": GameData.balance_version(), "mech": "lion", "password": "hunter2"}) == "The server is full", "six people: no bots, and the server is full")
	for i in 4:
		s._slots.erase(10 + i)
	s._slots.erase(2)
	s._fill_bots()
	_check(_bots(s).size() == 5, "people leave, bots come back")
	s._slots.erase(1)
	s._fill_bots()
	_check(_bots(s).is_empty() and not s._can_play(), "with nobody here, the bots go and nothing plays")
	s.stop()
	h.world.queue_free()
	# Bots off: the host waits alone.
	h = _host(root, {"bots": false, "lan_visible": false})
	s = h.session
	s._server_tick(0.1)
	_check(_bots(s).is_empty() and s.phase == NetSession.Phase.WAITING, "with bots off the host waits for people")
	_check(s._responder == null, "not shown on the LAN when hidden")
	s.stop()
	h.world.queue_free()
	await process_frame


## Plays the match on the current map to the end (team 1 wins it), then through the result screen.
func _finish(s: NetSession) -> void:
	if s.phase == NetSession.Phase.WAITING:
		s._server_tick(0.1)
	s._server_tick(NetProtocol.PICK_TIME + 0.1)
	s.team_wins = [s.rules.rounds_to_win() - 1, 0] if s._round_mode() else [0, 0]
	if s._round_mode():
		s._end_round(1)
	else:
		s.time_left = 0.0
		s._server_tick(0.1)


func _rotation() -> void:
	var h := _host(root, {"maps": ["mesa_basin", "crater_town", "cliff_falls"], "best_of": 3})
	var s := h.session
	_check(s.rotation == ["mesa_basin", "crater_town", "cliff_falls"] and s.rules.map == "mesa_basin", "the rotation starts on the first map")
	_finish(s)
	_check(s.phase == NetSession.Phase.FINISHED and s.next_map == "crater_town" and s.result_text.contains("Next map: Crater Town"), "the result says what's next (%s)" % s.result_text)
	s._server_tick(NetProtocol.RESULT_TIME + 0.1)
	_check(s.rules.map == "crater_town" and h.built == ["crater_town"], "then the map changes, and the world is rebuilt for it")
	_check(s.phase == NetSession.Phase.COUNTDOWN and s.round_number == 1 and s.team_wins == [0, 0], "a new match from round 1")
	var host_slot: NetSession.Slot = s._slots[1]
	var spot := s._spawn_spot(host_slot, host_slot.spawn_index).origin
	_check(host_slot.mech != null and Vector2(host_slot.mech.global_position.x, host_slot.mech.global_position.z).distance_to(Vector2(spot.x, spot.z)) < 1.0, "everyone starts again at a start of the new map")
	_check(_bots(s).all(func(bot: NetSession.Slot) -> bool: return bot.pilot.grid != null), "the bots know the new ground")
	_finish(s)
	s._server_tick(NetProtocol.RESULT_TIME + 0.1)
	_finish(s)
	_check(s.next_map == "mesa_basin", "after the last map it goes round again")
	s.stop()
	h.world.queue_free()
	# Shuffle: every map once before any repeats.
	h = _host(root, {"maps": ["mesa_basin", "crater_town", "cliff_falls"], "rotation": "shuffle", "mode": "ffa"})
	s = h.session
	var seen: Array = [s.rules.map]
	for i in 2:
		_finish(s)
		s._server_tick(NetProtocol.RESULT_TIME + 0.1)
		seen.append(s.rules.map)
	seen.sort()
	_check(seen == ["cliff_falls", "crater_town", "mesa_basin"], "shuffled, every map comes up once before any repeat (%s)" % [seen])
	s.stop()
	h.world.queue_free()
	await process_frame


func _vote() -> void:
	var h := _host(root, {"rotation": "vote", "mode": "ffa"})
	var s := h.session
	s._add_slot(2, "Ann", "lion")
	_finish(s)
	_check(s.vote_options.size() == mini(HostSettings.VOTE_CHOICES, HostSettings.all_maps(false).size() - 1) and not s.vote_options.has(s.rules.map), "a vote between the other maps (%s)" % [s.vote_options])
	_check(s.result_text.contains("Vote for the next map"), "the result says to vote")
	var first: String = s.vote_options[0]
	var second: String = s.vote_options[1]
	s.vote(second)
	s._take_vote(2, second)
	s._take_vote(2, "nowhere")
	_check(s.votes.size() == 2 and s.vote_winner() == second and s.vote_counts.count(second) == 2, "two votes for %s" % second)
	s._take_vote(2, first)
	_check(s.vote_winner() == first, "a tie goes to the first map offered")
	s._take_vote(99, second)
	_check(s.votes.size() == 2, "someone not in the game can't vote")
	s._server_tick(NetProtocol.RESULT_TIME + 0.1)
	_check(s.rules.map == first and h.built == [first], "the winner is played next")
	_check(s.vote_options.is_empty() and s.votes.is_empty(), "and the vote is cleared")
	s.stop()
	h.world.queue_free()
	await process_frame


func _respawn_rounds() -> void:
	var h := _host(root, {"lives": "respawn", "maps": ["mesa_basin"]})
	var s := h.session
	_check(not s.rules.one_life, "respawns in team rounds")
	s._server_tick(0.1)
	s._server_tick(NetProtocol.PICK_TIME + 0.1)
	var host_slot: NetSession.Slot = s._slots[1]
	var enemy: NetSession.Slot = _bots(s).filter(func(bot: NetSession.Slot) -> bool: return bot.team == 2)[0]
	var mate: NetSession.Slot = _bots(s).filter(func(bot: NetSession.Slot) -> bool: return bot.team == 1)[0]
	# Every team-2 mech destroyed at once does not end the round: they respawn.
	for bot: NetSession.Slot in _bots(s):
		if bot.team == 2:
			bot.mech.take_hit("torso", 100000.0, host_slot.mech, "autocannon")
			bot.mech.take_hit("head", 100000.0, host_slot.mech, "autocannon")
	s._server_tick(0.1)
	_check(s.phase == NetSession.Phase.ACTIVE and s.round_kills == [3, 0], "a wiped team respawns; the round goes on (team kills %s)" % [s.round_kills])
	enemy.respawn_left = -1.0
	s._spawn_mech(enemy, enemy.spawn_index)
	mate.mech.take_hit("torso", 100000.0, enemy.mech, "autocannon")
	mate.mech.take_hit("head", 100000.0, enemy.mech, "autocannon")
	s.time_left = 0.0
	s._server_tick(0.1)
	_check(s.team_wins == [1, 0] and s.phase == NetSession.Phase.ROUND_OVER, "on time the team with more kills (3 to 1) wins the round")
	s.stop()
	h.world.queue_free()
	await process_frame
	# Auto-balance only at the start of a match (after each map), never between rounds.
	h = _host(root, {"bots": false, "maps": ["mesa_basin"], "best_of": 5})
	s = h.session
	var pilots: Array = []
	for i in 3:
		pilots.append(s._add_slot(2 + i, "P%d" % i, "lion"))
	s._server_tick(0.1)
	_check(s._team_size(1) == 2 and s._team_size(2) == 2, "four people: two a side")
	s._server_tick(NetProtocol.PICK_TIME + 0.1)
	for slot: NetSession.Slot in s._slots.values():
		if slot.team == 2:
			slot.team = 1
			break
	s._end_round(1)
	s._server_tick(NetProtocol.ROUND_OVER_TIME + 0.1)
	_check(s.round_number == 2 and s._team_size(1) == 3 and s._team_size(2) == 1, "uneven teams are left alone between rounds (%d v %d)" % [s._team_size(1), s._team_size(2)])
	s.team_wins = [s.rules.rounds_to_win() - 1, 0]
	s._server_tick(NetProtocol.COUNTDOWN_TIME + 0.1)
	s._end_round(1)
	s._server_tick(NetProtocol.RESULT_TIME + 0.1)
	_check(s.round_number == 1 and s._team_size(1) == 2 and s._team_size(2) == 2, "and evened up when the next match (map) starts (%d v %d)" % [s._team_size(1), s._team_size(2)])
	s.stop()
	h.world.queue_free()
	await process_frame


func _team_choice() -> void:
	var h := _host(root, {"teams": "choose", "max_players": 4})
	var s := h.session
	s._server_tick(0.1)
	_check(s.team_choice and s._team_size(1) == 2 and s._team_size(2) == 2, "players choose; two a side with bots")
	var me: NetSession.Slot = s._slots[1]
	s.choose_team(2)
	_check(me.team == 2 and s._team_size(1) == 2 and s._team_size(2) == 2, "the host moves to team 2 and a bot swaps over")
	_check(s._match_state()["teams"][1] == 2, "everyone sees the teams")
	var ann := s._add_slot(2, "Ann", "lion")
	s._set_team(ann, 2)
	_check(ann.team == 2, "Ann joins the host on team 2")
	var bo := s._add_slot(3, "Bo", "lion")
	bo.team = 1
	s._set_team(bo, 2)
	_check(bo.team == 1, "a team already holding half the seats in people is full")
	s._server_tick(NetProtocol.PICK_TIME + 0.1)
	s.choose_team(1)
	_check(me.team == 2, "no changing teams mid-round")
	s.stop()
	h.world.queue_free()
	await process_frame


func _dedicated() -> void:
	var h := _host(root, {"idle_kick": 120, "bots": false, "mode": "ffa"}, false)
	var s := h.session
	var a := s._add_slot(2, "Ann", "lion")
	var b := s._add_slot(3, "Bob", "lion")
	s._server_tick(0.1)
	s._server_tick(NetProtocol.COUNTDOWN_TIME + 0.1)
	_check(s.phase == NetSession.Phase.ACTIVE, "a dedicated free-for-all starts with two people")
	s._check_idle(100.0)
	_check(a.idle_for == 100.0 and b.idle_for == 100.0, "doing nothing adds up")
	# Ann moves.
	var moving := [1.0, 0.0, 0.0, 0.0, 0, 0.0, 0.0]
	s.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	a.last_input = []
	if moving != a.last_input:
		a.last_input = moving
		a.idle_for = 0.0
	s._check_idle(30.0)
	_check(a.idle_for == 30.0 and s.log_lines.any(func(line: Dictionary) -> bool: return str(line["text"]).contains("Bob was kicked: Idle for 2 minutes")), "Bob, idle past 2 minutes, is kicked; Ann isn't")
	s.stop()
	h.world.queue_free()
	await process_frame


func _screen() -> void:
	HostSettings.save_last(HostSettings.defaults())
	LaunchConfig.player_name = "Vex"
	var menu: HostMenu = load("res://scenes/host_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	_check(menu.settings == HostSettings.defaults(), "the screen opens on the last settings")
	# Worked out from the maps that ship, so adding a map needs no change here.
	var all := HostSettings.all_maps(false)
	_check(menu.map_order().slice(0, all.size()) == all, "every map is in the rotation")
	menu.set_map(all[0], false)
	_check(HostSettings.rotation_maps(menu.settings) == all.slice(1), "a map can be taken out")
	var reordered := all.slice(1)
	menu.move_map(reordered[-1], -1)
	var moved: String = reordered[-1]
	reordered[-1] = reordered[-2]
	reordered[-2] = moved
	_check(menu.settings["maps"] == reordered, "and the order changed")
	for id: String in reordered.slice(1):
		menu.set_map(id, false)
	menu.set_map(reordered[0], false)
	_check(menu.settings["maps"] == [reordered[0]], "the last map can't be taken out")
	menu.set_map(all[0], true)
	for id: String in all.slice(2):
		menu.set_map(id, true)
	menu.move_map(all[0], -1)
	_check(menu.settings["maps"] == [], "every map in the usual order is stored as all maps (%s)" % [menu.settings["maps"]])
	menu.settings["mode"] = "ffa"
	menu._render_rows()
	await process_frame
	var titles := menu._rows.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(titles.has("Time per match") and not titles.has("Rounds per map") and not titles.has("Lives"), "free-for-all hides the round settings")
	menu._preset_name.text = "Quick FFA"
	menu._save_preset()
	_check(HostSettings.preset_names().has("Quick FFA"), "saved as a preset from the screen")
	menu.settings["password"] = "pw"
	menu.settings["max_players"] = 4
	menu.settings = HostSettings.clean(menu.settings)
	HostSettings.save_last(menu.settings)
	_check(HostSettings.last()["password"] == "pw" and HostSettings.last()["max_players"] == 4, "starting saves the settings for next time")
	menu.queue_free()
	await process_frame
