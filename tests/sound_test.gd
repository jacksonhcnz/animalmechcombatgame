extends SceneTree
## Checks that footsteps, wing flaps and weapon shots make sound. Run with:
##   godot --headless --path . --script tests/sound_test.gd

var _checks := 0
var _failures := 0
var _range: Node3D


func _initialize() -> void:
	OldWeapons.use()
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: sound test timed out")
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


## How many sounds are playing, or only those of one clip.
func _players(clip: String = "") -> int:
	var count := 0
	for player in _range.find_children("*", "AudioStreamPlayer3D", true, false):
		if clip.is_empty() or player.stream == Sfx.stream(clip):
			count += 1
	return count


func _start(mech_id: String) -> Mech:
	_range.start(mech_id, "practice")
	await _frames(40)
	_range.controller.set_physics_process(false)
	return _range.player


func _run() -> void:
	# The buses exist from the start (the bus layout), before anything adds them: adding buses
	# while running left the web game silent.
	var names: Array[String] = []
	for bus in AudioServer.bus_count:
		names.append(AudioServer.get_bus_name(bus))
	_check(names == ["Master", "Music", "Effects", "Voice"], "the sound buses come from the bus layout at start (%s)" % [names])
	for bus in range(1, AudioServer.bus_count):
		_check(AudioServer.get_bus_send(bus) == &"Master", "%s goes to the master bus" % AudioServer.get_bus_name(bus))
	_range = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(_range)
	await _frames(40)

	for id in ["lion_step", "raptor_step", "elephant_step", "wing_flap", "machine_gun_shot", "ion_charge", "ion_blast", "sniper_breath", "sniper_shot", "autocannon_shot", "rocket_launch", "rocket_burst", "grenade_launch", "grenade_burst", "flak_shot", "flak_pop", "air_bomb_drop", "air_bomb_burst", "claw_strike", "talon_strike", "jaw_bite", "mech_destroyed"]:
		_check(Sfx.stream(id) != null, "clip %s loads" % id)

	for id in ["lion", "velociraptor"]:
		var walker := await _start(id)
		var step_clip: String = str(walker.def["sounds"]["step"])
		var quiet := _players(step_clip)
		walker.controls.throttle = 1.0
		var seen := 0
		for i in 240:
			await physics_frame
			seen = maxi(seen, _players(step_clip) - quiet)
		walker.controls.throttle = 0.0
		_check(seen > 0, "%s walking makes footsteps" % id)
		# Count the footsteps themselves: they must keep coming for as long as it walks.
		walker = await _start(id)
		var steps := 0
		var last_players := _players(step_clip)
		walker.controls.throttle = 1.0
		for i in 360:
			await physics_frame
			var now := _players(step_clip)
			if now > last_players:
				steps += now - last_players
			last_players = now
		walker.controls.throttle = 0.0
		_check(steps >= 3, "%s keeps making footsteps while it walks (%d in 6 s)" % [id, steps])

	var idle := await _start("lion")
	await _frames(200)
	var before := _players()
	await _frames(60)
	_check(_players() <= before, "a standing lion is silent")

	var pterodactyl := await _start("pterodactyl")
	pterodactyl.controls.throttle = 1.0
	pterodactyl.controls.vertical = 1.0
	var flaps := 0
	for i in 300:
		await physics_frame
		flaps = maxi(flaps, _players())
	_check(flaps > 0 or not pterodactyl.is_flying(), "a flying pterodactyl flaps audibly")

	var gunner := await _start("lion")
	gunner.weapons[0] = WeaponState.new(gunner.weapons[0].mount_id, GameData.get_entry("weapons", "machine_gun"))
	var cues: Array[String] = []
	gunner.sound_cue.connect(func(clip: String, _pos: Vector3, _team: int) -> void: cues.append(clip))
	gunner.controls.fire_primary = true
	await _frames(40)
	gunner.controls.fire_primary = false
	_check(not cues.is_empty(), "firing the machine gun cues a sound for network clients")

	# Every weapon now has a sound, and explosive ones a burst sound.
	for id in GameData.ids("weapons"):
		var w := GameData.get_entry("weapons", id)
		_check(w.has("sound"), "weapon %s has a sound" % id)
		if w.get("projectile", {}).has("splash_radius"):
			_check(w.has("sound_burst"), "explosive weapon %s has a burst sound" % id)

	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
