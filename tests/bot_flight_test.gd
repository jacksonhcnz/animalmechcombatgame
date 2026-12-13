extends SceneTree
## A computer pilot's flyer gets back into the air: from a stall that leaves it on the ground, and
## from a spawn with a teammate standing right in its way. Run with:
##   godot --headless --path . --script tests/bot_flight_test.gd

const STEP := 1.0 / 60.0

var _checks := 0
var _failures := 0
var _bot: Mech
var _other: Mech
var _enemy: Mech
var _pilot: AiPilot


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: bot flight test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _spawn(world: Node3D, mech_id: String, at: Vector3) -> Mech:
	var mech := Mech.create(mech_id, Ruleset.load_id("standard"))
	world.add_child(mech)
	mech.position = at
	return mech


## Flies the bot for up to `seconds` and returns how long it took to be properly airborne: off its
## feet, not stalled and 10 m up (INF if it never was).
func _time_to_air(seconds: float) -> float:
	var enemies: Array[Mech] = [_enemy]
	for i in int(seconds / STEP):
		_pilot.think(_bot, enemies, STEP)
		await physics_frame
		if not _bot.landed and not _bot.stalled and _bot.global_position.y > 10.0:
			return i * STEP
	return INF


## Puts the bot on the ground at the origin, belly down with no speed, as after flying into something.
func _stall_on_ground() -> void:
	_pilot = AiPilot.new("hard")
	_bot.global_position = Vector3(0.0, 1.0, 0.0)
	_bot.rotation = Vector3.ZERO
	_bot.velocity = Vector3.ZERO
	_bot.landed = false
	_bot.stalled = true
	_bot.air_speed = 1.8
	_bot.flight_pitch = 0.0
	_bot.flight_roll = 0.0
	_bot._sink = 0.0
	_bot._takeoff_grace = 0.0


func _run() -> void:
	await physics_frame
	var world := Node3D.new()
	root.add_child(world)
	Arena.add_block(world, Vector3(0.0, -2.0, 0.0), Vector3(2000.0, 4.0, 2000.0), Color.GRAY)
	_bot = _spawn(world, "pterodactyl", Vector3(0.0, 2.0, 0.0))
	_enemy = _spawn(world, "lion", Vector3(0.0, 3.0, -300.0))
	_other = _spawn(world, "lion", Vector3(200.0, 3.0, 200.0))
	for i in 60:
		await physics_frame

	_stall_on_ground()
	var took := await _time_to_air(6.0)
	_check(took < 4.0, "stalled on the open ground, it is airborne again within 4 s (%.1f)" % took)

	# A teammate is standing where it would take off, as the next spawn point in front is.
	_other.global_position = Vector3(0.0, 3.0, -12.0)
	_stall_on_ground()
	_bot._land()
	took = await _time_to_air(6.0)
	_check(took < 4.0, "with a teammate in front it takes off round them within 4 s (%.1f)" % took)

	# Having already flown into them and dropped, nose against them.
	_stall_on_ground()
	_bot.global_position.z = -7.0
	took = await _time_to_air(8.0)
	_check(took < 6.0, "fallen against a teammate it gets away within 6 s (%.1f)" % took)
	_other.global_position = Vector3(200.0, 3.0, 200.0)

	# Only the wings go: damage they can't take would otherwise carry on into the body.
	_bot.rules.damage_spill = 0.0
	_bot.take_hit("wing_l", 9999.0)
	_stall_on_ground()
	took = await _time_to_air(8.0)
	_check(took < 6.0, "it still takes off with one wing gone (%.1f)" % took)

	# With both gone it can't fly: it fights on foot instead of hopping.
	_bot.take_hit("wing_r", 9999.0)
	_stall_on_ground()
	took = await _time_to_air(3.0)
	_check(took == INF and _bot.landed, "with both wings gone it stays on its feet")

	print("bot_flight_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
