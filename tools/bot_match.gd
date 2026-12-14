extends SceneTree
## Plays whole matches between computer pilots, faster than real time, to see how they do: prints the
## chat log, the result, how often each pilot knew of an enemy, and how long the rounds took. Run with:
##   godot --headless --fixed-fps 60 --path . --script tools/bot_match.gd -- <map> [level] [matches] [quiet]

var _session: NetSession
var _quiet := false


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var map := args[0] if args.size() > 0 else "mesa_basin"
	var level := args[1] if args.size() > 1 else "normal"
	var matches := int(args[2]) if args.size() > 2 else 1
	_quiet = args.size() > 3
	ChatLog.dir = SaveDir.file("bot_match_logs")
	LoadoutStore.path = SaveDir.file("bot_match_loadouts.json")
	InputSetup.ensure_actions()
	for n in matches:
		await _play(map, level)
	quit()


func _play(map: String, level: String) -> void:
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 3
	LaunchConfig.bot_level = level
	LaunchConfig.map = map
	LaunchConfig.player_name = "Bot Flint"
	LaunchConfig.mech_id = ["lion", "velociraptor", "pterodactyl"][randi() % 3]
	LaunchConfig.loadout = {}
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 3:
		await physics_frame
	_session = scene.session
	_session.controller.set_physics_process(false)
	_session.controller.set_process(false)
	_session.bots_only = true
	var me: Variant = _session._slots[_session.my_id]
	me.pilot = AiPilot.new(level)
	_session._give_bot_map(me)
	_session._give_mind(me, level)
	for slot: Variant in _session._slots.values():
		var m: PilotMind = slot.pilot.mind
		print("%s  team %d  %s  %s  rating %d  %s + %s" % [slot.pilot_name, slot.team, slot.mech_id, m.style, PilotMind.rating(m.traits), slot.loadout["primary"], slot.loadout["secondary"]])
	var clock := 0.0
	var aware := {}
	var began := 0.0
	var first := -1.0
	var last_phase: int = -1
	while _session.phase != NetSession.Phase.FINISHED and clock < 2400.0:
		await physics_frame
		clock += 1.0 / 60.0
		if int(clock * 60.0) % 3600 == 0:
			printerr("%.0f s (real %.0f) phase %d round %d left %.0f" % [clock, Time.get_ticks_msec() / 1000.0, _session.phase, _session.round_number, _session.time_left])
		if _session.choice_window():
			_session._phase_left = minf(_session._phase_left, 0.5)
		if _session.phase != last_phase:
			if _session.phase == NetSession.Phase.ACTIVE:
				began = clock
				first = -1.0
			elif last_phase == NetSession.Phase.ACTIVE:
				print("round %d: %.0f s, first contact at %.0f s, score %s" % [_session.round_number, clock - began, first, _session.team_wins])
			last_phase = _session.phase
		if _session.phase == NetSession.Phase.ACTIVE:
			for slot: Variant in _session._slots.values():
				if slot.mech == null or not is_instance_valid(slot.mech) or slot.mech.is_dead():
					continue
				var m: PilotMind = slot.pilot.mind
				var row: Array = aware.get_or_add(slot.pilot_name, [0, 0, 0])
				row[0] += 1
				if not m.known.is_empty():
					row[1] += 1
				for enemy: Mech in m.known:
					if m.in_sight(enemy):
						row[2] += 1
						if first < 0.0:
							first = clock - began
						break
	print("round %d: %.0f s, first contact at %.0f s, score %s" % [_session.round_number, clock - began, first, _session.team_wins])
	for slot: Variant in _session._slots.values():
		var row: Array = aware.get(slot.pilot_name, [1, 0, 0])
		print("%s: %d kills, %d deaths; knew of an enemy %d%% of the time, saw one %d%%; ended %s, morale %.2f" % [slot.pilot_name, slot.kills, slot.deaths, 100 * row[1] / row[0], 100 * row[2] / row[0], slot.pilot.mind.style, slot.pilot.mind.morale])
	for i in 200:
		await physics_frame
	_session.save_chat()
	if not _quiet and not ChatLog.saved().is_empty():
		print(ChatLog.read(ChatLog.saved()[0]))
	scene.queue_free()
	for i in 5:
		await physics_frame
