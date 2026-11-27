class_name VrRig
extends Node
## Everything VR, while a headset is in use (see Vr for how VR is started).
##
## The headset is drawn by its own viewport (`view`, use_xr), so the game's window keeps drawing the
## menus and HUD exactly as on a monitor. In the headset:
##   - In the menus you stand in a dim room facing a big screen showing the game's window. Point at
##     it with a controller (a laser shows where) and pull the trigger to click; the thumbstick
##     scrolls.
##   - Piloting a mech, you sit in its cockpit: the cockpit model is all round you at life size and
##     the mech's world is outside the windows. The HUD floats in front of you, below eye level.
##     The guns aim where you look or where your hand points (Options > VR), and a ring marks where
##     the shots will land. Esc (the left controller's menu button) brings up the pause menu on the
##     screen in front of you, to point at as in the menus.
##   - The comfort vignette darkens the edges of the view while the mech turns or speeds up.
##   - The left controller's Y button re-centres the view on your head.
##
## Controls (Options > VR > Controls):
##   "motion": the controllers act as a gamepad. Left stick drives and strafes; right stick turns,
##             and up and down climb and sink (flyers). Right trigger fires the primary weapon, left
##             trigger the secondary, right grip is melee, left grip sprints, A jumps, B uses
##             equipment and X drops the bomb.
##   "usual":  keyboard and mouse, gamepad or HOTAS as normal; the headset is only for looking (and
##             aiming, if aiming follows the head).
##   "levers": a throttle and a joystick in the cockpit to grab (VrLevers), with the same buttons
##             as "motion"; the left stick strafes.
## The controllers press the game's own input actions, so every handling mode works as with a pad.

const ROOM_PANEL := Vector3(0.0, 0.0, -2.2)
const ROOM_PANEL_WIDTH := 2.8
const HUD_PANEL := Vector3(0.0, -0.22, -0.95)
const HUD_PANEL_WIDTH := 1.35
const PAUSE_PANEL := Vector3(0.0, -0.05, -1.1)
const PAUSE_PANEL_WIDTH := 1.5
const POINTER_REACH := 6.0
const DEADZONE := 0.15
## Seconds between scroll steps while a thumbstick is held up or down over the screen.
const SCROLL_EVERY := 0.12

## Controller buttons and the game actions they press (motion and lever controls).
const BUTTONS := {
	"right": {"trigger": "fire_primary", "grip": "fire_melee", "ax": "jump", "by": "use_equipment"},
	"left": {"trigger": "fire_secondary", "grip": "sprint", "ax": "fire_bomb"},
}
## Every action the controllers may press, so they can be let go again.
const DRIVEN: Array[String] = ["move_forward", "move_back", "strafe_left", "strafe_right", "turn_left", "turn_right",
	"ascend", "descend", "fire_primary", "fire_secondary", "fire_melee", "sprint", "jump", "use_equipment", "fire_bomb"]

## True in tests: no headset, and the hands come from `sim_hands`.
var simulated: bool = false
## The mech being piloted (set by PlayerController), or null in the menus.
var mech: Mech
var view: SubViewport
var origin: XROrigin3D
var camera: XRCamera3D
var controllers: Dictionary = {}
var levers: VrLevers
var panel: MeshInstance3D
var reticle: MeshInstance3D
var vignette: MeshInstance3D
var beam: MeshInstance3D
var dot: MeshInstance3D
## Tests: "left"/"right" -> {"pose": Transform3D (in origin space, pointing along -z), "stick":
## Vector2, "trigger": float, "grip": float, "ax", "by", "menu": bool}.
var sim_hands: Dictionary = {}
## How dark the vignette is now (0 to 1).
var vignette_strength: float = 0.0
## Where the pointer last touched the screen, in the window's pixels (or (-1, -1)).
var pointer_at: Vector2 = Vector2(-1, -1)
## How many times the view has been re-centred (tests).
var recentres: int = 0
## Tests: 1 forces "a menu is up" (the pointer works the screen), 0 forces "playing", -1 decides from
## the mouse (the game frees the mouse whenever a menu is up over a match).
var force_pointing: int = -1

var _room: Node3D
var _room_world: World3D
var _pod: Node3D
var _pod_mech: Mech
var _driven: Dictionary = {}
var _before: Dictionary = {}
var _pointer_down: bool = false
var _scroll_wait: float = 0.0
var _last_yaw: float = 0.0
var _last_velocity: Vector3 = Vector3.ZERO
var _panel_mode: String = ""


func _ready() -> void:
	_build()
	recentre()


func _build() -> void:
	view = SubViewport.new()
	view.name = "Headset"
	view.use_xr = not simulated
	view.size = Vector2i(64, 64)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.audio_listener_enable_3d = false
	_room_world = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#14181d")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.82)
	_room_world.environment = env
	view.world_3d = _room_world
	add_child(view)

	origin = XROrigin3D.new()
	origin.name = "Origin"
	view.add_child(origin)
	camera = XRCamera3D.new()
	camera.name = "Eyes"
	camera.near = 0.05
	camera.far = 4000.0
	camera.current = true
	origin.add_child(camera)
	for side in ["left", "right"]:
		var hand := XRController3D.new()
		hand.name = side.capitalize() + "Hand"
		hand.tracker = side + "_hand"
		hand.pose = "aim"
		var model := VrLevers._box(Vector3(0.035, 0.035, 0.13), VrLevers._material(Color("#3a424b")))
		model.position = Vector3(0.0, -0.01, 0.05)
		hand.add_child(model)
		origin.add_child(hand)
		controllers[side] = hand
	levers = VrLevers.new()
	levers.visible = false
	origin.add_child(levers)

	panel = MeshInstance3D.new()
	panel.name = "Screen"
	panel.mesh = QuadMesh.new()
	var screen := StandardMaterial3D.new()
	screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	screen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	screen.no_depth_test = true
	screen.render_priority = 10
	screen.cull_mode = BaseMaterial3D.CULL_DISABLED
	screen.albedo_texture = get_tree().root.get_texture()
	panel.material_override = screen
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	origin.add_child(panel)

	beam = VrLevers._box(Vector3(0.004, 0.004, 1.0), _glow(Color("#c8f560"), 0.7))
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	origin.add_child(beam)
	dot = MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.012
	ball.height = 0.024
	dot.mesh = ball
	dot.material_override = _glow(Color("#c8f560"), 1.0)
	origin.add_child(dot)

	reticle = MeshInstance3D.new()
	reticle.name = "Reticle"
	var ring := TorusMesh.new()
	ring.inner_radius = 0.8
	ring.outer_radius = 1.0
	ring.rings = 24
	ring.ring_segments = 6
	reticle.mesh = ring
	var reticle_material := _glow(Color("#c8f560"), 0.85)
	reticle_material.no_depth_test = true
	reticle_material.render_priority = 9
	reticle.material_override = reticle_material
	reticle.visible = false
	view.add_child(reticle)

	vignette = MeshInstance3D.new()
	vignette.name = "Vignette"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	vignette.mesh = quad
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, shadows_disabled;
uniform float strength = 0.0;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = vec3(0.0);
	ALPHA = smoothstep(0.35, 0.85, r) * strength;
}
"""
	var vignette_material := ShaderMaterial.new()
	vignette_material.shader = shader
	vignette_material.render_priority = 20
	vignette.material_override = vignette_material
	vignette.position = Vector3(0.0, 0.0, -0.08)
	camera.add_child(vignette)

	_room = Node3D.new()
	_room.name = "Room"
	view.add_child(_room)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(40.0, 40.0)
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.material_override = VrLevers._material(Color("#1d232a"))
	floor_node.position = Vector3(0.0, -1.3, 0.0)
	_room.add_child(floor_node)
	for i in range(-10, 11):
		for line: Array in [[Vector3(i * 2.0, -1.29, 0.0), Vector3(0.02, 0.01, 40.0)], [Vector3(0.0, -1.29, i * 2.0), Vector3(40.0, 0.01, 0.02)]]:
			var stripe := VrLevers._box(line[1], _glow(Color("#2f3a2a"), 1.0))
			stripe.position = line[0]
			_room.add_child(stripe)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	_room.add_child(light)


static func _glow(color: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func shut_down() -> void:
	_release_all()
	var root := get_tree().root if is_inside_tree() else null
	if root != null:
		root.disable_3d = false
		root.transparent_bg = false


## Puts the view back on the pilot's head: where the head is now becomes the middle of the seat.
func recentre() -> void:
	recentres += 1
	if not simulated:
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, false)


# ---------------------------------------------------------------- the hands

## A controller now: {} if it is not tracked, else {"pose": Transform3D in origin space pointing
## along -z, "stick": Vector2, "trigger": float, "grip": float, "ax", "by", "menu": bool}.
func hand(side: String) -> Dictionary:
	if simulated:
		return sim_hands.get(side, {})
	var c: XRController3D = controllers[side]
	if not c.get_is_active():
		return {}
	return {"pose": c.transform, "stick": c.get_vector2("primary"), "trigger": c.get_float("trigger"), "grip": c.get_float("grip"),
		"ax": c.is_button_pressed("ax_button"), "by": c.is_button_pressed("by_button"), "menu": c.is_button_pressed("menu_button")}


func _button(side: String, button: String) -> bool:
	var h := hand(side)
	match button:
		"trigger":
			return float(h.get("trigger", 0.0)) > 0.5
		"grip":
			return float(h.get("grip", 0.0)) > 0.6
		_:
			return bool(h.get(button, false))


## True on the frame a button goes down.
func _pressed_now(side: String, button: String) -> bool:
	var key := side + button
	var down := _button(side, button)
	var was := bool(_before.get(key, false))
	_before[key] = down
	return down and not was


# ---------------------------------------------------------------- every frame

## Whether a mech is being piloted from the headset.
func piloting() -> bool:
	return mech != null and is_instance_valid(mech) and mech.is_inside_tree() and mech.is_player


## Whether the pointer works the screen: in the menus, and while a menu is up over a match.
func pointing() -> bool:
	if not piloting():
		return true
	if force_pointing >= 0:
		return force_pointing == 1
	return Input.mouse_mode != Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if view == null:
		return
	var in_cockpit := piloting()
	var world := get_tree().root.find_world_3d() if in_cockpit else _room_world
	if view.world_3d != world:
		view.world_3d = world
	_room.visible = not in_cockpit
	var root := get_tree().root
	if not simulated:
		# The window no longer needs to draw the world while the headset does.
		root.disable_3d = in_cockpit
	root.transparent_bg = in_cockpit and not pointing()
	if in_cockpit:
		_sit_in_cockpit()
	else:
		origin.transform = Transform3D.IDENTITY
		levers.visible = false
		if _pod != null:
			_pod.visible = false
	_place_panel(in_cockpit)
	_point(delta)
	_aim_reticle(in_cockpit)
	_comfort(delta, in_cockpit)
	if _pressed_now("left", "menu"):
		_press_escape()
	if _pressed_now("left", "by"):
		recentre()


func _physics_process(_delta: float) -> void:
	if view == null:
		return
	var mode := str(Settings.get_value("vr_controls"))
	var hands := {"left": hand("left"), "right": hand("right")}
	levers.visible = piloting() and mode == "levers"
	if levers.visible:
		levers.update(hands)
	if not piloting() or pointing() or mode == "usual":
		_release_all()
		return
	var strengths := {}
	var left: Vector2 = hands["left"].get("stick", Vector2.ZERO)
	var right: Vector2 = hands["right"].get("stick", Vector2.ZERO)
	if mode == "levers":
		_axis(strengths, "move_forward", "move_back", levers.throttle)
		_axis(strengths, "turn_right", "turn_left", levers.stick.x)
		_axis(strengths, "descend", "ascend", levers.stick.y)
		_axis(strengths, "strafe_right", "strafe_left", left.x)
	else:
		_axis(strengths, "move_forward", "move_back", left.y)
		_axis(strengths, "strafe_right", "strafe_left", left.x)
		_axis(strengths, "turn_right", "turn_left", right.x)
		_axis(strengths, "ascend", "descend", right.y)
	for side in BUTTONS:
		for button in BUTTONS[side]:
			if button == "grip" and levers.visible and levers.holding(side):
				continue  # holding a lever, not pressing a button
			if _button(side, button):
				strengths[BUTTONS[side][button]] = 1.0
	for action in DRIVEN:
		var strength := float(strengths.get(action, 0.0))
		if strength > DEADZONE:
			Input.action_press(action, strength)
			_driven[action] = true
		elif _driven.has(action):
			Input.action_release(action)
			_driven.erase(action)


## Sets a pair of opposite actions from one axis (positive presses the first).
static func _axis(strengths: Dictionary, positive: String, negative: String, value: float) -> void:
	if value > 0.0:
		strengths[positive] = maxf(float(strengths.get(positive, 0.0)), value)
	elif value < 0.0:
		strengths[negative] = maxf(float(strengths.get(negative, 0.0)), -value)


func _release_all() -> void:
	for action in _driven:
		Input.action_release(action)
	_driven.clear()


## Sits the view in the cockpit: at the pilot's eyes, turning with the mech's body (the horizon
## stays level, which is kinder on the stomach than rolling and pitching with it).
func _sit_in_cockpit() -> void:
	origin.global_transform = Transform3D(Basis(Vector3.UP, mech.global_rotation.y), mech.aim_origin())
	if mech.view_third_person:
		mech.toggle_view()
	if mech.cockpit_interior != null:
		mech.cockpit_interior.visible = false  # the flat cockpit picture; the headset has the real one
	if _pod_mech != mech:
		_pod_mech = mech
		if _pod != null:
			_pod.queue_free()
		_pod = (load(CockpitInterior.MODEL) as PackedScene).instantiate() as Node3D
		_pod.name = "Cockpit"
		_pod.rotation.y = PI
		var eye := mech.cockpit_interior.eye if mech.cockpit_interior != null else CockpitInterior.EYE
		_pod.position = -CockpitInterior.eye_in_view(eye)
		origin.add_child(_pod)
		_last_yaw = mech.global_rotation.y
		_last_velocity = mech.velocity
		recentre()
	_pod.visible = true


## The screen: a big one ahead in the menus, the HUD below eye level in the cockpit, and the
## pause menu nearer and in the middle.
func _place_panel(in_cockpit: bool) -> void:
	var size := Vector2(get_tree().root.get_visible_rect().size)
	var aspect := size.y / maxf(size.x, 1.0)
	var at := ROOM_PANEL
	var width := ROOM_PANEL_WIDTH
	var mode := "room"
	if in_cockpit:
		mode = "pause" if pointing() else "hud"
		at = PAUSE_PANEL if mode == "pause" else HUD_PANEL
		width = PAUSE_PANEL_WIDTH if mode == "pause" else HUD_PANEL_WIDTH
	(panel.mesh as QuadMesh).size = Vector2(width, width * aspect)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(12.0)) if mode == "hud" else Basis.IDENTITY
	panel.transform = Transform3D(tilt, at)
	_panel_mode = mode


func panel_mode() -> String:
	return _panel_mode


## The laser pointer: the right controller (the left if the right is not tracked) points at the
## screen; the trigger clicks and the thumbstick scrolls.
func _point(delta: float) -> void:
	beam.visible = false
	dot.visible = false
	pointer_at = Vector2(-1, -1)
	if not pointing():
		_pointer_down = false
		return
	var side := "right" if not hand("right").is_empty() else ("left" if not hand("left").is_empty() else "")
	if side == "":
		return
	var pose: Transform3D = hand(side)["pose"]
	var from := pose.origin
	var dir := -pose.basis.z.normalized()
	var reach := POINTER_REACH
	var uv: Variant = panel_uv(from, dir)
	if uv != null:
		var size := Vector2(get_tree().root.get_visible_rect().size)
		pointer_at = (uv as Vector2) * size
		reach = from.distance_to(panel.transform * _uv_to_local(uv as Vector2))
		_send_motion(pointer_at)
		dot.visible = true
		dot.position = from + dir * reach
	beam.visible = true
	beam.transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.BACK).scaled(Vector3(1.0, 1.0, reach)), from + dir * reach * 0.5)
	var down := _button(side, "trigger")
	if down != _pointer_down and (uv != null or not down):
		_pointer_down = down
		if pointer_at.x >= 0.0:
			_send_click(pointer_at, down)
	_scroll_wait -= delta
	var stick: Vector2 = hand(side).get("stick", Vector2.ZERO)
	if uv != null and absf(stick.y) > 0.6 and _scroll_wait <= 0.0:
		_scroll_wait = SCROLL_EVERY
		_send_wheel(pointer_at, stick.y > 0.0)


## Where a ray (origin space) meets the screen, as UV (0 to 1 across, 0 to 1 down), or null.
func panel_uv(from: Vector3, dir: Vector3) -> Variant:
	var inverse := panel.transform.affine_inverse()
	var local_from := inverse * from
	var local_dir := inverse.basis * dir
	if absf(local_dir.z) < 0.0001:
		return null
	var t := -local_from.z / local_dir.z
	if t <= 0.0:
		return null
	var hit := local_from + local_dir * t
	var size := (panel.mesh as QuadMesh).size
	var uv := Vector2(hit.x / size.x + 0.5, 0.5 - hit.y / size.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return null
	return uv


func _uv_to_local(uv: Vector2) -> Vector3:
	var size := (panel.mesh as QuadMesh).size
	return Vector3((uv.x - 0.5) * size.x, (0.5 - uv.y) * size.y, 0.0)


func _send_motion(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if _pointer_down else 0
	get_tree().root.push_input(event, true)


func _send_click(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	get_tree().root.push_input(event, true)


func _send_wheel(at: Vector2, up: bool) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		event.pressed = pressed
		event.factor = 1.0
		event.position = at
		event.global_position = at
		get_tree().root.push_input(event, true)


## Esc: the pause menu in a match (and back out of it).
func _press_escape() -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = pressed
		Input.parse_input_event(event)


# ---------------------------------------------------------------- aiming

## Which way the pilot is aiming in the world: where they look, or where the right controller
## points (the left if the right is not tracked; the head if neither is).
func aim_direction() -> Vector3:
	if str(Settings.get_value("vr_aim")) == "hand":
		for side in ["right", "left"]:
			var h := hand(side)
			if not h.is_empty():
				return (origin.global_basis * -(h["pose"] as Transform3D).basis.z).normalized()
	return -camera.global_basis.z.normalized()


## How far the mech's aim must turn to point where the pilot is aiming: Vector2(yaw, pitch), radians,
## relative to the mech's current aim (a positive yaw is to the left).
func aim_delta(m: Mech) -> Vector2:
	var local := m.global_transform.basis.orthonormalized().inverse() * aim_direction()
	var yaw := atan2(-local.x, -local.z)
	var pitch := asin(clampf(local.y, -1.0, 1.0))
	return Vector2(wrapf(yaw - m.aim_yaw, -PI, PI), pitch - m.aim_pitch)


## A ring where the shots will land.
func _aim_reticle(in_cockpit: bool) -> void:
	reticle.visible = in_cockpit and not mech.is_dead() and mech.rules.crosshair
	if not reticle.visible:
		return
	var spot := mech.aim_point(1200.0)
	var eye := camera.global_position
	var distance := maxf(eye.distance_to(spot), 2.0)
	# The ring (a torus round its y axis) turned to face the eyes.
	reticle.global_transform = Transform3D(Basis.looking_at((eye - spot).normalized(), Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5), spot)
	reticle.scale = Vector3.ONE * distance * 0.012


# ---------------------------------------------------------------- comfort

## Darkens the edges of the view while the mech turns fast or speeds up and slows down.
func _comfort(delta: float, in_cockpit: bool) -> void:
	var wanted := 0.0
	if in_cockpit and bool(Settings.get_value("vr_vignette")) and delta > 0.0:
		var yaw := mech.global_rotation.y
		var turn_rate := absf(wrapf(yaw - _last_yaw, -PI, PI)) / delta
		var change := (mech.velocity - _last_velocity).length() / delta
		_last_yaw = yaw
		_last_velocity = mech.velocity
		wanted = clampf(turn_rate * 0.45 + change * 0.025, 0.0, 0.85)
	if bool(Settings.get_value("vr_vignette")):
		vignette_strength = move_toward(vignette_strength, wanted, delta * (4.0 if wanted > vignette_strength else 1.5))
	else:
		vignette_strength = 0.0
	(vignette.material_override as ShaderMaterial).set_shader_parameter("strength", vignette_strength)
	vignette.visible = vignette_strength > 0.01
