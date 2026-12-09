extends SceneTree
## Plays a long 3v3 practice match and prints, every 30 s of game time, what might grow over
## time: nodes, objects, memory, per-frame cost, which node types pile up in the match, and (when
## rendering) draw calls and sounds playing. Run with:
##   godot --headless --path . --fixed-fps 60 --script tools/soak_probe.gd -- [minutes] [map] [bot mech]
## or rendered as the browser game is (Compatibility renderer):
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --fixed-fps 60 --script tools/soak_probe.gd -- [minutes]

var _minutes := 8.0
## Optional third argument: every bot flies this mech (as a story-mode roster), e.g. pterodactyl,
## or "lion/pterodactyl": your side's mech (carrying AA guns) / the other side's.
var _all_mech := ""
var _phys_sum := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args[0].is_valid_float():
		_minutes = float(args[0])
	if args.size() > 1:
		LaunchConfig.map = args[1]
	if args.size() > 2:
		_all_mech = args[2]
	_run()


func _census(node: Node, counts: Dictionary) -> void:
	var key := node.get_class()
	var script: Script = node.get_script()
	if script != null and script.get_global_name() != "":
		key = script.get_global_name()
	counts[key] = counts.get(key, 0) + 1
	for child in node.get_children():
		_census(child, counts)


func _run() -> void:
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 3
	LaunchConfig.bot_level = "hard"
	LaunchConfig.mech_id = "lion"
	LaunchConfig.player_name = "Soak"
	LaunchConfig.loadout = {}
	if _all_mech != "":
		var roster := []
		# "lion/pterodactyl": your side flies the first (with AA guns), theirs the second.
		var sides := _all_mech.split("/")
		for i in 5:
			var mech_id := sides[0] if i < 2 or sides.size() == 1 else sides[1]
			var aa := sides.size() > 1 and i < 2
			roster.append({"name": "Bot %d" % i, "mech": mech_id, "team": 1 if i < 2 else 2, "loadout": {"primary": "aa_gun" if aa else "machine_gun", "secondary": "lockon_rockets" if aa else "rocket_pod"}})
		LaunchConfig.mech_id = sides[0]
		LaunchConfig.career = {"roster": roster}
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 120:
		await physics_frame
	scene.session.press_ready()
	var first := {}
	var frames := int(_minutes * 60.0 * 60.0)
	var sample := 60 * 30
	var worst_us := 0
	var total_us := 0
	var last := Time.get_ticks_usec()
	for f in frames:
		await physics_frame
		var now := Time.get_ticks_usec()
		var spent := now - last
		last = now
		worst_us = max(worst_us, spent)
		total_us += spent
		_phys_sum += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		if f % sample == 0:
			var counts := {}
			_census(scene, counts)
			if first.is_empty():
				first = counts.duplicate()
			var grew := []
			for key in counts:
				var d: int = counts[key] - int(first.get(key, 0))
				if d > 5:
					grew.append("%s+%d" % [key, d])
			var playing := 0
			for player in scene.find_children("*", "AudioStreamPlayer3D", true, false):
				if (player as AudioStreamPlayer3D).playing:
					playing += 1
			print("  draws=%d objs=%d prims=%d vmem=%.0fMB sounds_playing=%d fps=%.0f" % [
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, playing,
				Performance.get_monitor(Performance.TIME_FPS)])
			print("t=%4ds phase=%d nodes=%d objects=%d orphans=%d mem=%.1fMB avg=%.2fms worst=%.1fms grew: %s" % [
				f / 60, scene.session.phase,
				Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				Performance.get_monitor(Performance.OBJECT_COUNT),
				Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
				total_us / 1000.0 / sample,
				worst_us / 1000.0, ", ".join(grew)])
			print("  physics step avg=%.2fms" % (_phys_sum * 1000.0 / sample))
			_phys_sum = 0.0
			worst_us = 0
			total_us = 0
	quit(0)
