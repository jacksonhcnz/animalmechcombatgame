extends Node3D
## The test range: an open field of low-poly flat-colour blocks with dummy mechs to shoot at.
## Used to try every mech, weapon and ruleset offline.
##
## Keys: 1/2/3 pick Lion/Velociraptor/Pterodactyl, F1/F2/F4/F5 pick Practice/Standard/Hardcore/Arcade,
## F3 developer overlay, R restart, L change and edit loadouts, Esc opens the pause menu (resume or main menu), click to capture the mouse.

const MECH_KEYS := {KEY_1: "lion", KEY_2: "velociraptor", KEY_3: "pterodactyl"}
const RULESET_KEYS := {KEY_F1: "practice", KEY_F2: "standard", KEY_F4: "hardcore", KEY_F5: "arcade"}
const ALTITUDE_LIMIT := 120.0
const FIELD_HALF := 380.0
const RESPAWN_DELAY := 4.0

## Dummy mechs: [mech id, x, z, height above ground (0 = default)].
const TARGETS := [
	["lion", -40.0, -60.0, 0.0],
	["velociraptor", 0.0, -45.0, 0.0],
	["lion", 40.0, -60.0, 0.0],
	["velociraptor", -25.0, -95.0, 0.0],
	["pterodactyl", -20.0, -120.0, 18.0],
	["pterodactyl", 30.0, -110.0, 26.0],
]

var player: Mech
var targets: Array[Mech] = []
var rules: Ruleset
var hud: Hud
var controller: PlayerController
var player_mech_id: String = "lion"
var ruleset_id: String = "practice"

var _time_left: float = 0.0
var _match_over: bool = false
var _generation: int = 0
var _mechs_root: Node3D
var _pause: PauseMenu
var _loadouts: CanvasLayer


func _ready() -> void:
	GameSettings.load_settings()
	InputSetup.ensure_actions()
	_build_environment()
	_mechs_root = Node3D.new()
	_mechs_root.name = "Mechs"
	add_child(_mechs_root)
	hud = Hud.new()
	add_child(hud)
	_pause = PauseMenu.new()
	_pause.loadouts_button = true
	add_child(_pause)
	_pause.loadouts_requested.connect(open_loadouts)
	_pause.leave_requested.connect(func() -> void:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	controller = PlayerController.new()
	add_child(controller)
	start(player_mech_id, ruleset_id)


## (Re)starts the range with a mech and a ruleset.
func start(mech_id: String, new_ruleset_id: String) -> void:
	_generation += 1
	player_mech_id = mech_id
	ruleset_id = new_ruleset_id
	rules = Ruleset.load_id(ruleset_id)
	for child in _mechs_root.get_children():
		child.queue_free()
	targets.clear()
	_match_over = false
	_time_left = rules.match_time

	player = Mech.create(player_mech_id, rules, LoadoutStore.active_loadout(player_mech_id), LoadoutStore.paint_for(player_mech_id), {"guns": LockerProgress.fitted(LoadoutStore.active_loadout(player_mech_id))})
	player.team = 1
	player.altitude_limit = ALTITUDE_LIMIT
	_mechs_root.add_child(player)
	# The range floor is flat: no need for a match's drop onto the ground.
	player.global_position = Vector3(0.0, player.spawn_height() - Mech.SPAWN_DROP, 40.0)
	player.make_player()
	player.destroyed.connect(_on_player_destroyed)
	controller.mech = player
	controller.enabled = true

	for spec in TARGETS:
		_spawn_target(spec)

	hud.bind(player, rules)
	hud.set_timer(_time_left if rules.match_time > 0.0 else -1.0)


func _process(delta: float) -> void:
	if rules != null and rules.match_time > 0.0 and not _match_over:
		_time_left = maxf(0.0, _time_left - delta)
		hud.set_timer(_time_left)
		if _time_left <= 0.0:
			_match_over = true
			controller.enabled = false
			hud.show_message("TIME UP\nPress R to restart")
	if hud.debug_visible:
		var alive := 0
		for target in targets:
			if is_instance_valid(target) and not target.is_dead():
				alive += 1
		hud.set_debug_extra("Targets alive %d / %d\nPosition %s" % [alive, targets.size(), player.global_position.round()])


func _unhandled_input(event: InputEvent) -> void:
	if _loadouts != null:
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not _pause.is_open():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_pause.toggle()
		elif event.keycode == KEY_F3:
			hud.toggle_debug()
		elif event.keycode == KEY_BRACKETLEFT or event.keycode == KEY_BRACKETRIGHT:
			var step := GameSettings.HEAD_BOB_STEP
			GameSettings.set_head_bob(GameSettings.head_bob + (step if event.keycode == KEY_BRACKETRIGHT else -step))
			GameSettings.save_settings()
			hud.flash("Head bob %d%%" % roundi(GameSettings.head_bob * 100.0))
		elif event.keycode == KEY_L:
			open_loadouts()
		elif event.keycode == KEY_R:
			start(player_mech_id, ruleset_id)
		elif MECH_KEYS.has(event.keycode):
			start(MECH_KEYS[event.keycode], ruleset_id)
		elif RULESET_KEYS.has(event.keycode):
			start(player_mech_id, RULESET_KEYS[event.keycode])


## Opens the loadout screen over the range; closing it restarts the range with the mech and
## loadout that is selected there.
func open_loadouts() -> void:
	if _loadouts != null:
		return
	_pause.close()
	_loadouts = CanvasLayer.new()
	_loadouts.layer = 25
	var screen := LoadoutMenu.new()
	screen.embedded = true
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loadouts.add_child(screen)
	add_child(_loadouts)
	controller.enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	screen.back_requested.connect(close_loadouts)


func close_loadouts() -> void:
	if _loadouts == null:
		return
	_loadouts.queue_free()
	_loadouts = null
	start(LaunchConfig.mech_id, ruleset_id)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _spawn_target(spec: Array) -> void:
	var target := Mech.create(spec[0], rules)
	target.team = 2
	target.altitude_limit = ALTITUDE_LIMIT
	_mechs_root.add_child(target)
	if spec[3] > 0.0:
		target.landed = false  # placed in the air: it flies rather than standing on the ground
	var height: float = spec[3] if spec[3] > 0.0 else target.spawn_height() - Mech.SPAWN_DROP
	target.global_position = Vector3(spec[1], height, spec[2])
	target.rotation.y = PI
	targets.append(target)
	var generation := _generation
	target.destroyed.connect(func(dead: Mech) -> void: _respawn_later(spec, dead, generation))


func _respawn_later(spec: Array, dead: Mech, generation: int) -> void:
	await get_tree().create_timer(RESPAWN_DELAY).timeout
	if generation != _generation:
		return
	targets.erase(dead)
	if is_instance_valid(dead):
		dead.queue_free()
	_spawn_target(spec)


func _on_player_destroyed(_mech: Mech) -> void:
	controller.enabled = false
	hud.show_message("DESTROYED\nPress R to restart")


func _build_environment() -> void:
	# A field with a fixed scatter of blocks, kept clear of the spawn and the targets.
	var clear: Array[Rect2] = [Rect2(-80.0, -150.0, 160.0, 220.0)]
	Arena.build(self, FIELD_HALF, 70, clear, 20261113)
