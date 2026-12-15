class_name MatchScene
extends Node3D
## A networked match: the arena, the HUD, and a NetSession that is the server, the listen
## server or a client depending on LaunchConfig. The node must be named "MatchScene" so the
## session has the same path on every machine.

var session: NetSession
var hud: Hud
var controller: PlayerController
var status_text: String = ""

var _mechs_root: Node3D
var _pause: PauseMenu
var _stats_board: StatsBoard
var _choice: ChoicePanel
var _world_built: bool = false
## The map and everything built for it, swapped for a new one when the map rotates.
var _world: Node3D
var _vote: VotePanel


func _ready() -> void:
	name = "MatchScene"
	GameSettings.load_settings()
	InputSetup.ensure_actions()
	# The map comes from the ruleset: a server knows it now, a client is told when it joins.
	session = NetSession.new()
	session.world_ready.connect(_build_world)
	session.map_changed.connect(_rebuild_world)
	session.radio_heard.connect(_on_radio_heard)
	if LaunchConfig.mode != LaunchConfig.CLIENT and not LaunchConfig.host.is_empty():
		_build_world(HostSettings.ruleset(LaunchConfig.host))
	elif LaunchConfig.mode != LaunchConfig.CLIENT:
		var world_rules := Ruleset.load_id(LaunchConfig.ruleset_id)
		# A practice match or a server can be played on another map than its ruleset's own.
		if LaunchConfig.map != "" and GameData.get_entry("maps", LaunchConfig.map).size() > 0:
			world_rules.map = LaunchConfig.map
		_build_world(world_rules)
	_mechs_root = Node3D.new()
	_mechs_root.name = "Mechs"
	add_child(_mechs_root)
	hud = Hud.new()
	add_child(hud)
	_pause = PauseMenu.new()
	_pause.stats_button = not _career()
	_pause.chat_button = true
	if _career():
		_pause.leave_text = "Forfeit and leave"
	add_child(_pause)
	_pause.leave_requested.connect(func() -> void: _leave(""))
	_stats_board = StatsBoard.new()
	_stats_board.session = session
	add_child(_stats_board)
	_pause.stats_requested.connect(_stats_board.open)
	_pause.locker_requested.connect(func() -> void: LockerView.open(self, session))
	_choice = ChoicePanel.new()
	_choice.session = session
	add_child(_choice)
	_vote = VotePanel.new()
	_vote.session = session
	add_child(_vote)
	controller = PlayerController.new()
	controller.enabled = false
	controller.wheel = hud.wheel
	add_child(controller)
	session.voice_failed.connect(func(reason: String) -> void: hud.flash(reason))

	session.name = "NetSession"
	session.mechs_root = _mechs_root
	session.hud = hud
	session.controller = controller
	add_child(session)
	_choice.chosen.connect(func(mech_id: String, loadout: Dictionary) -> void: session.choose(mech_id, loadout))
	_choice.ready_pressed.connect(func() -> void: session.press_ready())
	session.rejected.connect(func(reason: String) -> void: _leave("Rejected: " + reason))
	session.disconnected.connect(func(reason: String) -> void: _leave(reason))

	match LaunchConfig.mode:
		LaunchConfig.SERVER, LaunchConfig.HOST:
			var local := {}
			if LaunchConfig.mode == LaunchConfig.HOST:
				local = {"name": LaunchConfig.player_name, "mech": LaunchConfig.mech_id, "loadout": LaunchConfig.loadout, "paint": LoadoutStore.paint_for(LaunchConfig.mech_id), "paints": LoadoutStore.paints()}
			session.browser_port = LaunchConfig.browser_game_port()
			if LaunchConfig.mode == LaunchConfig.SERVER:
				session.upgrades_enabled = LaunchConfig.weapon_upgrades
			var error := session.start_server(LaunchConfig.port, LaunchConfig.ruleset_id, LaunchConfig.server_name, LaunchConfig.max_players, local, LaunchConfig.map, LaunchConfig.host)
			if error == ERR_DOES_NOT_EXIST:
				_leave("Could not start the server: unknown ruleset '%s' or map '%s'" % [LaunchConfig.ruleset_id, LaunchConfig.map])
			elif error != OK:
				_leave("Could not start the server (error %d). Is UDP port %d already in use?" % [error, LaunchConfig.port])
			else:
				session.log_event("Server '%s' (version %s) running on UDP port %d: %s, map %s, up to %d players%s" % [session.server_name, ProjectSettings.get_setting("application/config/version", "?"), LaunchConfig.port, session.rules.display_name, session.rules.map, session.max_players, "" if session.rotation.size() <= 1 else ", rotating %s (%s)" % [", ".join(session.rotation), session.host.get("rotation", "")]])
				if LaunchConfig.mode == LaunchConfig.SERVER:
					var store := XpStore.shared()
					session.log_event("Weapon XP for %d pilots kept in %s (weapon upgrades %s)" % [store.player_count(), ProjectSettings.globalize_path(store.path), "on" if session.upgrades_enabled else "off: everyone uses plain weapons"])
					if not store.save():
						session.log_event("WARNING: could not write weapon XP to %s, so nobody's XP will be saved. Let the server write to that folder (see Weapon XP in README.md)." % ProjectSettings.globalize_path(store.path.get_base_dir()))
				if LaunchConfig.mode == LaunchConfig.SERVER and LaunchConfig.web_port > 0:
					var web := WebAdmin.new()
					web.session = session
					web.password = LaunchConfig.admin_password
					web.game_root = LaunchConfig.game_folder()
					add_child(web)
					if web.listen(LaunchConfig.web_port, LaunchConfig.web_bind) == OK:
						session.log_event("Web page on TCP port %d%s" % [LaunchConfig.web_port, "" if LaunchConfig.admin_password != "" else " (admin controls off: no admin password set)"])
						if FileAccess.file_exists(web.game_root.path_join("index.html")):
							session.log_event("Play in a web browser at http://<this server>:%d/ (status page at /admin); browsers join over TCP port %d" % [LaunchConfig.web_port, LaunchConfig.browser_game_port()])
						else:
							session.log_event("No web game in %s, so the web page is just the status page" % web.game_root)
					else:
						session.log_event("Could not open the web page on TCP port %d: is it in use?" % LaunchConfig.web_port)
		LaunchConfig.PRACTICE:
			var local := {"name": LaunchConfig.player_name, "mech": LaunchConfig.mech_id, "loadout": LaunchConfig.loadout, "paint": LoadoutStore.paint(LaunchConfig.mech_id) if _career() else LoadoutStore.paint_for(LaunchConfig.mech_id), "paints": LoadoutStore.paints(), "condition": LaunchConfig.career.get("condition", {}), "upgrades": LaunchConfig.career.get("upgrades", {})}
			var error := session.start_offline(LaunchConfig.ruleset_id, local, LaunchConfig.team_size, LaunchConfig.bot_level, LaunchConfig.map, LaunchConfig.career.get("roster", []))
			if _career():
				session.team_names = LaunchConfig.career.get("team_names", session.team_names)
				session.rules.display_name = str(LaunchConfig.career.get("title", session.rules.display_name))
			if error != OK:
				_leave("Could not start the practice match (error %d)" % error)
		LaunchConfig.CLIENT:
			var error := session.start_client(LaunchConfig.address, LaunchConfig.port, LaunchConfig.player_name, LaunchConfig.mech_id, LaunchConfig.loadout)
			if error != OK:
				_leave("Could not connect (error %d)" % error)
			else:
				hud.show_message("Connecting to %s ..." % LaunchConfig.address)


func _build_world(rules: Ruleset) -> void:
	if _world_built:
		return
	_world_built = true
	_world = Node3D.new()
	_world.name = "World"
	add_child(_world)
	move_child(_world, 0)
	if rules.map == "field":
		Arena.build_match_arena(_world)
	else:
		Arena.build_canyon(_world, rules.map)
	# Story mode's weather for the week: night or fog.
	if _career() and str(LaunchConfig.career.get("weather", "")) != "":
		Arena.apply_weather(_world, str(LaunchConfig.career["weather"]))


## A new map (the rotation moved on): the old one goes at once, so nothing lands on it.
func _rebuild_world(rules: Ruleset) -> void:
	if _world != null:
		remove_child(_world)
		_world.queue_free()
		_world = null
	_world_built = false
	_build_world(rules)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not _headless() and not _pause.is_open() and not _choice.is_open():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_pause.show_locker(session != null and session.loot and session.has_local_pilot())
			if _stats_board.is_open():
				_stats_board.close()  # back to the pause menu
			else:
				_pause.toggle()
		elif event.keycode == KEY_F3:
			hud.toggle_debug()
		elif event.keycode == KEY_F10:
			_leave("")


func _process(delta: float) -> void:
	_voice_process()
	if _career():
		_career_process(delta)
		return
	# The mech-and-loadout panel is up before round 1 and in the breaks between rounds and matches.
	var between := session != null and session.rules != null and session.choice_window() and session.has_local_pilot()
	if between and not _choice.is_open() and not _pause.is_open():
		# Before round 1 the pilot has just chosen on the loadout screen; between rounds they pick again.
		var first := session.phase == NetSession.Phase.COUNTDOWN and session.round_number <= 1
		_choice.open(session.chosen_mech(), first)
	elif not between and _choice.is_open():
		_choice.close()


func _career() -> bool:
	return LaunchConfig.mode == LaunchConfig.PRACTICE and not LaunchConfig.career.is_empty()


var _career_result: Dictionary = {}
var _career_left: float = -1.0
## Story mode's order keys and the order each gives (AiPilot.COMMANDS).
const ORDER_ACTIONS := {"order_follow": "follow", "order_flank": "flank", "order_focus": "attack", "order_hold": "hold"}
var _radio_rng := RandomNumberGenerator.new()


## A computer teammate says something: it shows on the radio, and an enemy they report blips on your
## radar where they say it is.
func _on_radio_heard(line: Dictionary) -> void:
	if hud == null:
		return
	var mine := bool(line.get("mine", false))
	hud.radio.say("You" if mine else str(line["name"]), str(line["text"]), 0.0, RadioLog.YOU_COLOUR if mine else RadioLog.MATE_COLOUR)
	if line.has("enemy_at"):
		hud.report(line["enemy_at"])


## The voice menu's button has opened it already: once per press.
var _voice_held := false


## Opens the voice menu while its button is held, and sends the call picked when it's let go.
func _voice_process() -> void:
	if hud == null or session == null:
		return
	var wheel := hud.wheel
	var flying: bool = controller.enabled and is_instance_valid(controller.mech) and not controller.mech.is_dead()
	if not flying or _pause.is_open() or _choice.is_open() or _stats_board.is_open():
		wheel.close()
	elif Input.is_action_pressed("voice_menu") and not _voice_held:
		_voice_held = true
		wheel.open()
	elif wheel.is_open() and not Input.is_action_pressed("voice_menu"):
		_send_voice(wheel.release())
	if not Input.is_action_pressed("voice_menu"):
		_voice_held = false


## Story mode's orders go the way the number keys send them, with your crew's own answers.
func _send_voice(id: String) -> void:
	if id == "":
		return
	if _career() and ["follow", "flank", "attack", "hold", "free"].has(id):
		_radio_order(id)
	else:
		session.voice(id)


## Gives your teammates an order and puts it over the radio: your call, then each teammate's
## answer a moment apart (or a refusal). Nothing goes out without a target to flank, or with no
## teammate able to hear.
func _radio_order(command: String) -> void:
	var result := session.order_teammates(command, _radio_rng)
	var given := str(result["order"])
	if hud == null:
		return
	if given == "":
		hud.flash("No target in your sights" if command == "flank" else "Nobody to order")
		return
	var call := Career.radio_call(given, _radio_rng)
	session.log_radio("You", str(call["text"]))
	hud.radio.say("You", str(call["text"]), 0.0, RadioLog.YOU_COLOUR, "you/%s_%d" % [given, int(call["index"])])
	var delay := 0.9
	for reply: Dictionary in result["replies"]:
		var kind := str(reply["personality"])
		var agreed := bool(reply["agreed"])
		var line := Career.radio_reply(kind, given, agreed, _radio_rng)
		var key := given if agreed else "refuse_" + given
		session.log_radio(str(reply["name"]), str(line["text"]))
		hud.radio.say(str(reply["name"]), str(line["text"]), delay, RadioLog.MATE_COLOUR if agreed else RadioLog.REFUSE_COLOUR, "%s/%s_%d" % [kind, key, int(line["index"])])
		delay += 1.1


## Story mode: you fly the mech and guns you own, so there's no mech-and-loadout panel, and the
## breaks run straight on. When the match is won or lost the result is paid out and saved
## (Career.record_result), shown for a few seconds, and the game goes back to the career hub.
func _career_process(delta: float) -> void:
	if session == null or session.rules == null:
		return
	if session.choice_window() and session.has_local_pilot() and session.phase != NetSession.Phase.FINISHED:
		session.press_ready()
	# Orders to your teammates over the radio.
	if not _pause.is_open():
		for action: String in ORDER_ACTIONS:
			if InputMap.has_action(action) and Input.is_action_just_pressed(action):
				_radio_order(str(ORDER_ACTIONS[action]))
	if session.phase == NetSession.Phase.FINISHED and _career_result.is_empty():
		var me := session.my_result()
		var ours := int(session.team_wins[0 if int(me.get("team", 1)) == 1 else 1])
		var theirs := int(session.team_wins[1 if int(me.get("team", 1)) == 1 else 0])
		_career_result = Career.record_result(ours > theirs, [ours, theirs], int(me.get("kills", 0)), int(me.get("deaths", 0)), false, session.career_wear, session.pilot_results())
		session.result_text = "%s %d - %d\nYou earned %s (prize %s, team cut %s)" % ["VICTORY" if _career_result.get("won", false) else "DEFEAT", ours, theirs, CareerHub._cr(int(_career_result.get("paid", 0))), CareerHub._cr(int(_career_result.get("prize", 0))), CareerHub._cr(int(_career_result.get("team_cut", 0)))]
		for g: Dictionary in _career_result.get("loot", []):
			session.result_text += "\nFound: %s (%s)" % [Guns.gun_name(g), Guns.summary(g)]
		_career_left = 6.0
	if _career_left > 0.0:
		_career_left -= delta
		if _career_left <= 0.0:
			_leave("")


func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


## Leaves the match and returns to the menu, carrying a message to show there.
func _leave(message: String) -> void:
	MainMenu.pending_message = message
	session.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if LaunchConfig.mode == LaunchConfig.SERVER:
		# A dedicated server has no menu to return to.
		print(message if message != "" else "Server stopped")
		get_tree().quit(0 if message == "" else 1)
		return
	if _career():
		# Leaving a story-mode match before it's decided forfeits it: a loss, and no prize.
		if _career_result.is_empty() and not Career.next_fixture().is_empty():
			var me := session.my_result()
			Career.record_result(false, [], int(me.get("kills", 0)), int(me.get("deaths", 0)), true, session.career_wear)
		LaunchConfig.career = {}
		get_tree().change_scene_to_file("res://scenes/career_hub.tscn")
		return
	if LaunchConfig.mode == LaunchConfig.PRACTICE and MapEditor.reopen != "":
		# Testing a map from the map editor: back to the editor with the map open.
		get_tree().change_scene_to_file("res://scenes/map_editor.tscn")
		return
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
