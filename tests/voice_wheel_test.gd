extends SceneTree
## The voice menu: holding the middle mouse button and moving toward a call picks it, and computer
## teammates hear it, answer and act on it. Run with:
##   godot --headless --path . --script tests/voice_wheel_test.gd

var _checks := 0
var _failures := 0
var _heard: Array[Dictionary] = []
var _reasons: Array[String] = []


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func() -> void:
		printerr("FAIL: voice wheel test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _run() -> void:
	InputSetup.ensure_actions()
	await _test_wheel()
	await _test_calls()
	print("voice_wheel_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_wheel() -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_MIDDLE
	press.pressed = true
	_check(press.is_action("voice_menu"), "the middle mouse button opens it")
	var wheel := VoiceWheel.new()
	root.add_child(wheel)
	var pad := PlayerController.new()
	pad.wheel = wheel
	root.add_child(pad)
	await process_frame
	_check(not wheel.is_open() and not wheel.visible, "closed to start with")
	for i in VoiceWheel.CALLS.size():
		wheel.open()
		pad.mouse_moved(Vector2.from_angle(-PI / 2.0 + TAU * i / VoiceWheel.CALLS.size()) * 60.0)
		_check(wheel.release() == VoiceWheel.CALLS[i]["id"], "moving toward %s picks it" % VoiceWheel.CALLS[i]["id"])
	_check(pad._mouse_yaw == 0.0 and pad._mouse_pitch == 0.0, "the mouse doesn't aim while it's open")
	wheel.open()
	wheel.point(Vector2(4, 4))
	_check(wheel.release() == "", "letting go in the middle sends nothing")
	pad.mouse_moved(Vector2(10, 0))
	_check(pad._mouse_yaw != 0.0, "the mouse aims again once it's closed")
	wheel.open()
	wheel.point_stick(Vector2(1, 0), 0.016)
	wheel.point_stick(Vector2.ZERO, 0.1)
	_check(wheel.picked() == 2, "a stick let go keeps its pick a moment")
	wheel.point_stick(Vector2.ZERO, 0.4)
	_check(wheel.release() == "", "then drops it")
	for id in VoiceWheel.ids():
		_check(not (PilotMind.table()["radio"]["voice"].get(id, []) as Array).is_empty(), "%s has words" % id)
	wheel.queue_free()
	pad.queue_free()


func _say(s: NetSession, id: String) -> void:
	var me: NetSession.Slot = s._slots[s.my_id]
	me.voice_at = -100000
	me.is_local = true
	_heard.clear()
	_reasons.clear()
	s.voice(id)
	me.is_local = false  # no controller or HUD here


func _test_calls() -> void:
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
	s.radio_heard.connect(func(line: Dictionary) -> void: _heard.append(line))
	s.voice_failed.connect(func(reason: String) -> void: _reasons.append(reason))
	var me: NetSession.Slot = s._slots[s.my_id]
	me.is_local = false
	s.set_physics_process(false)
	s._set_phase(NetSession.Phase.COUNTDOWN)
	s._set_phase(NetSession.Phase.ACTIVE)
	s._run_radio(0.0)
	s._radio_of(me.team).clear()
	var mates: Array[NetSession.Slot] = []
	var foes: Array[NetSession.Slot] = []
	for slot: NetSession.Slot in s._slots.values():
		slot.mech.set_physics_process(false)
		if slot != me:
			(mates if slot.team == me.team else foes).append(slot)
	_check(mates.size() == 2, "two computer teammates")
	for id: String in ["follow", "hold"]:
		_say(s, id)
		_check(_heard.size() == 1 and _heard[0]["mine"] and str(_heard[0]["text"]) != "", "you hear yourself say %s" % id)
		_check(mates.all(func(m: NetSession.Slot) -> bool: return m.pilot.command == id and m.pilot.leader == me.mech), "both teammates %s" % id)
		_check(foes.all(func(m: NetSession.Slot) -> bool: return m.pilot.command == ""), "the other team doesn't")
	me.is_local = true
	for i in 60:
		s._run_radio(0.1)
	me.is_local = false
	_check(_heard.any(func(l: Dictionary) -> bool: return l["kind"] == "order" and not l["mine"]), "and a teammate answers")
	_say(s, "free")
	var given := s.order_teammates("follow")
	_check(given["order"] == "follow" and given["replies"].size() == 2 and mates.all(func(m: NetSession.Slot) -> bool: return m.pilot.command == "follow" and m.pilot.leader == me.mech), "story mode's orders need no order before the match")
	_say(s, "free")
	_check(mates.all(func(m: NetSession.Slot) -> bool: return m.pilot.command == ""), "weapons free lets them go")
	_say(s, "help")
	_check(mates.any(func(m: NetSession.Slot) -> bool: return m.pilot.mind.plan.get("do", "") == "help" and m.pilot.mind.mate.mech == me.mech), "a teammate comes to help")
	# An enemy out in the open in front, high up, and everyone else of theirs far below the aim.
	var foe := foes[0].mech
	me.mech.global_position = Vector3(0, 150, 0)
	me.mech.rotation = Vector3.ZERO
	for other in foes:
		other.mech.global_position = Vector3(0, 150, 300)
	foe.global_position = me.mech.global_position + me.mech.aim_direction() * 60.0
	await physics_frame
	for mate in mates:
		mate.pilot.mind.known.clear()
	_say(s, "spotted")
	_check(_heard.size() == 1 and _heard[0].has("enemy_at") and str(_heard[0]["text"]).contains(str(foe.def["name"])), "you call out the enemy you're aiming at")
	_check(mates.all(func(m: NetSession.Slot) -> bool: return m.pilot.mind.known.has(foe)), "and your teammates know where it is")
	_say(s, "attack")
	_check(mates.all(func(m: NetSession.Slot) -> bool: return m.pilot.command == "attack" and m.pilot.focus == foe), "attack sends them at it")
	_say(s, "flank")
	_check(mates.size() == 2 and mates[0].pilot.flank_side == -mates[1].pilot.flank_side, "flank sends them round different sides")
	var wall := StaticBody3D.new()
	wall.collision_layer = Mech.LAYER_WORLD
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	(shape.shape as SphereShape3D).radius = 12.0
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = me.mech.global_position + me.mech.aim_direction() * 30.0
	await physics_frame
	await physics_frame
	_say(s, "spotted")
	_check(_heard.is_empty() and _reasons.size() == 1, "nobody can be called out through a wall")
	s.voice("thanks")
	s.voice("thanks")
	_say(s, "nonsense")
	_check(_heard.is_empty(), "only the menu's own calls go out")
	_say(s, "thanks")
	me.is_local = true
	var before := _heard.size()
	s.voice("thanks")
	_check(before == 1 and _heard.size() == 1, "calls can't be sent faster than the radio allows")
	me.is_local = false
	s.stop()
	world.queue_free()
	await process_frame
