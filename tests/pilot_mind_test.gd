extends SceneTree
## Computer pilots know only what they've seen, heard or been told; their traits and styles change
## how they fight; they talk over a team radio that's kept as a chat log. Run with:
##   godot --headless --path . --script tests/pilot_mind_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	ChatLog.dir = "user://test_chat_logs"
	create_timer(150.0).timeout.connect(func() -> void:
		printerr("FAIL: pilot mind test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(10)
	_range.controller.set_physics_process(false)
	_test_traits()
	await _test_senses()
	await _test_radio()
	await _test_firing()
	_range.queue_free()
	await _frames(5)
	await _test_session()
	_test_chat_log()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _mind(style: String = "charger", value: float = 70.0) -> PilotMind:
	var traits := {}
	for id in PilotMind.trait_ids():
		traits[id] = value
	return PilotMind.new("Tester", traits, style)


func _mech(team: int, at: Vector3, yaw: float = 0.0) -> Mech:
	var mech := Mech.create("lion", _range.rules, {})
	mech.team = team
	_range.add_child(mech)
	mech.set_physics_process(false)
	mech.global_position = at + Vector3.UP * (mech.spawn_height() - Mech.SPAWN_DROP)
	mech.rotation.y = yaw
	return mech


func _look(mind: PilotMind, me: Mech, enemies: Array[Mech], seconds: float) -> void:
	for i in int(seconds * 60.0):
		mind.sense(me, enemies, 1.0 / 60.0)


func _test_traits() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ratings := {}
	for level in ["easy", "normal", "hard"]:
		var sum := 0
		for i in 30:
			sum += PilotMind.rating(PilotMind.roll_traits(level, rng))
		ratings[level] = sum / 30
	_check(ratings["easy"] < ratings["normal"] - 10 and ratings["normal"] < ratings["hard"] - 10, "harder levels roll better pilots (%s)" % [ratings])
	var sharp := _mind("charger", 90.0).level()
	var dull := _mind("charger", 20.0).level()
	_check(float(sharp["aim_error_deg"]) < float(dull["aim_error_deg"]) and float(sharp["reaction"]) < float(dull["reaction"]), "better traits aim closer and react faster")
	_check(_mind("marksman").range_mult() > _mind("charger").range_mult(), "a marksman fights from further off than a charger")
	var styles := {}
	for i in 60:
		styles[PilotMind.roll_style(rng)] = true
	_check(styles.size() == (GameData.ai_table()["styles"] as Dictionary).size(), "every style turns up")
	var losing := _mind("charger", 99.0)
	for i in 8:
		losing.on_round_over(false)
		losing.on_round_start(i + 2)
	_check(losing.style != "charger" or losing.rounds_lost < 2, "a smart pilot who keeps losing changes how they fight")
	_check(losing.morale < 0.0, "and loses heart")


func _test_senses() -> void:
	var me := _mech(1, Vector3(0, 0, 60))
	var ahead := _mech(2, Vector3(0, 0, -20))
	var behind := _mech(2, Vector3(0, 0, 160))
	var wall := StaticBody3D.new()
	wall.collision_layer = Mech.LAYER_WORLD
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(60, 60, 2)
	wall.add_child(shape)
	_range.add_child(wall)
	wall.global_position = Vector3(0, 0, 500)
	await _frames(3)
	var all: Array[Mech] = [ahead, behind]
	var mind := _mind()
	mind.on_spawn(me)
	_check(mind.pick_target(me.global_position) == null, "a fresh pilot knows of nobody")
	_look(mind, me, all, 2.0)
	_check(mind.in_sight(ahead) and mind.pick_target(me.global_position) == ahead, "it spots an enemy in front of it")
	_check(not mind.known.has(behind) and mind.where(behind) == Vector3.INF, "but knows nothing of the one behind it")
	# A wall goes up between them, and the enemy moves off behind it.
	wall.global_position = Vector3(0, 0, 20)
	await _frames(3)
	var last := ahead.global_position
	ahead.global_position += Vector3(40, 0, 0)
	wall.global_position = Vector3(20, 0, 20)
	(shape.shape as BoxShape3D).size = Vector3(200, 60, 2)
	await _frames(3)
	_look(mind, me, all, 2.0)
	_check(not mind.in_sight(ahead), "it can't see through a wall")
	_check(mind.where(ahead).distance_to(last) < 5.0, "and only remembers where the enemy was, not where it went")
	_look(mind, me, all, 60.0)
	_check(mind.pick_target(me.global_position) == null, "in time it gives up on that")
	# Being hit gives away roughly where from.
	_check(not mind.known.has(behind), "the one behind is still unknown")
	me.last_attacker = behind
	me.take_hit("torso", 60.0)
	me.last_attacker = behind
	_look(mind, me, all, 0.1)
	_check(mind.known.has(behind) and not mind.in_sight(behind), "a hit gives the shooter away")
	_check(mind.where(behind).distance_to(behind.global_position) < 20.0, "roughly")
	# Hearing.
	var ears := _mind()
	ears.on_spawn(me)
	Sfx.events.append({"id": 100000, "pos": behind.global_position, "team": 2, "range": 250.0, "time": Time.get_ticks_msec() / 1000.0, "clip": ""})
	_look(ears, me, all, 0.3)
	_check(ears.known.has(behind) and ears.known[behind]["how"] == "heard", "it hears a shot behind it")
	Sfx.events.clear()
	var spot := mind.search_point(me, Vector2(200, 200), 0.1)
	_check(spot != Vector3.INF and absf(spot.x) <= 200.0 and absf(spot.z) <= 200.0, "with nobody to fight it goes looking on the map")
	for thing in [me, ahead, behind, wall]:
		thing.queue_free()
	await _frames(2)


func _test_radio() -> void:
	var scout := _mind("scout", 95.0)
	var friend := _mind("wingman", 95.0)
	scout.name = "Sky"
	friend.name = "Ground"
	var eyes := _mech(1, Vector3(0, 0, 60))
	var blind := _mech(1, Vector3(40, 0, 60), PI)
	var enemy := _mech(2, Vector3(0, 0, -20))
	await _frames(3)
	var net := TeamComms.new(1)
	var lines: Array[Dictionary] = []
	net.said.connect(func(line: Dictionary) -> void: lines.append(line))
	net.members = [scout, friend]
	scout.comms = net
	friend.comms = net
	scout.on_spawn(eyes)
	friend.on_spawn(blind)
	var all: Array[Mech] = [enemy]
	for i in 900:
		scout.sense(eyes, all, 1.0 / 60.0)
		friend.sense(blind, all, 1.0 / 60.0)
		if lines.is_empty():
			_check(not friend.known.has(enemy), "a teammate knows nothing before it's said") if i % 300 == 0 else null
		net.step(1.0 / 60.0)
		if not lines.is_empty():
			break
	_check(not lines.is_empty() and lines[0]["name"] == "Sky" and lines[0].has("enemy_at"), "the one who sees the enemy calls it out (%s)" % [lines])
	_check(not lines.is_empty() and not str(lines[0]["text"]).contains("{"), "in words, with the gaps filled in")
	_check(friend.known.has(enemy) and friend.known[enemy]["how"] == "told", "and the teammate now knows about it")
	_check(friend.where(enemy).distance_to(enemy.global_position) < 10.0, "from the report")
	var alone := TeamComms.new(2)
	alone.members = [scout]
	alone.said.connect(func(_line: Dictionary) -> void: _check(false, "nobody talks to themselves"))
	alone.say(scout, "start")
	alone.step(1.0)
	for thing in [eyes, blind, enemy]:
		thing.queue_free()
	await _frames(2)


## Whether a pilot of each level gets round to firing at an enemy in plain view.
func _test_firing() -> void:
	for level in ["easy", "hard"]:
		var me := _mech(1, Vector3(0, 0, 60))
		var enemy := _mech(2, Vector3(0, 0, 0))
		await _frames(3)
		me.set_physics_process(true)
		var pilot := AiPilot.new(level)
		pilot.mind = _mind("charger", 25.0 if level == "easy" else 80.0)
		pilot.on_spawn()
		var fired := false
		var all: Array[Mech] = [enemy]
		for i in 480:
			pilot.think(me, all, 1.0 / 60.0)
			fired = fired or me.controls.fire_primary or me.controls.fire_secondary
			if fired:
				break
			await physics_frame
		_check(fired, "%s pilots open fire on an enemy they can see" % level)
		me.queue_free()
		enemy.queue_free()
		await _frames(2)


func _test_session() -> void:
	var world := Node3D.new()
	root.add_child(world)
	Arena.build_canyon(world, "cliff_falls")
	var mechs := Node3D.new()
	world.add_child(mechs)
	var s := NetSession.new()
	s.mechs_root = mechs
	world.add_child(s)
	await process_frame
	s.start_offline("practice_match", {"name": "Me", "mech": "lion", "loadout": {}}, 3, "normal", "cliff_falls")
	var minds := 0
	for slot: NetSession.Slot in s._slots.values():
		if slot.pilot != null:
			minds += 1
			_check(slot.pilot.mind != null and Loadout.fits(GameData.get_entry("mechs", slot.mech_id), slot.loadout), "%s has a mind of its own and guns that fit" % slot.pilot_name)
	_check(minds == 5, "every computer pilot has a mind")
	_check(s.rules.swap_ends, "practice matches swap ends")
	var me: NetSession.Slot = s._slots[s.my_id]
	me.is_local = false  # no controller or HUD here
	var spots: Array[Vector3] = []
	for round_number in 4:
		s._set_phase(NetSession.Phase.COUNTDOWN)
		spots.append(me.mech.global_position)
		s._set_phase(NetSession.Phase.ACTIVE)
		for i in 120:
			s._run_radio(0.05)
		s._set_phase(NetSession.Phase.ROUND_OVER)
	for i in 3:
		_check(spots[i].distance_to(spots[i + 1]) > 60.0, "you start somewhere else in round %d (%s, %s)" % [i + 2, spots[i].round(), spots[i + 1].round()])
	_check(spots[0].distance_to(spots[2]) < 60.0, "and back at the first end the round after")
	_check(s.chat != null and s.chat.has_talk(), "the pilots say something at the start of a round")
	_check(ChatLog.live == s.chat, "the match's log can be read while it's on")
	s.stop()
	_check(ChatLog.live == null and not ChatLog.saved().is_empty(), "and is saved at the end")
	world.queue_free()
	await _frames(3)


func _test_chat_log() -> void:
	for file in ChatLog.saved():
		DirAccess.remove_absolute(ChatLog.dir.path_join(file))
	var log := ChatLog.new("Test map", ["Blues", "Reds"])
	_check(log.save() == "", "a match where nobody spoke leaves no file")
	log.note("Round 1 starts", 1, 0.0)
	log.add(1, "Ash", "Contact!", 1, 65.0)
	log.add(2, "Briar", "Secret plan.", 1, 66.0)
	_check(log.text().contains("[1:05]  Blues / Ash: Contact!") and log.text().contains("Secret"), "the log says who said what, and when")
	_check(not log.text(1).contains("Secret"), "the other team's talk can be left out while the match is on")
	var path := log.save()
	_check(path != "" and ChatLog.read(ChatLog.saved()[0]) == log.text(), "it's saved as a text file")
	for i in ChatLog.KEEP + 3:
		log.save()
	_check(ChatLog.saved().size() == ChatLog.KEEP, "only the last %d are kept" % ChatLog.KEEP)
	var view := ChatLogView.open(root)
	_check(view._shown.contains("Contact!"), "the Chat logs screen shows the newest")
	view.free()
	for file in ChatLog.saved():
		DirAccess.remove_absolute(ChatLog.dir.path_join(file))
	DirAccess.remove_absolute(ChatLog.dir)
