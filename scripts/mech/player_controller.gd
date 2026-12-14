class_name PlayerController
extends Node
## Turns keyboard, mouse and gamepad input into MechControls for one mech.
## The mouse (and the gamepad's right stick) aims the head and weapons; in VR the headset or a
## controller aims instead (see Vr), and the VR controllers press the same input actions.
## Walkers, Halo handling (the default): drive like the Ghost; the mech turns by itself toward where
## the pilot looks, and A, D and the left stick's sideways axis strafe. Tank handling: A, D and the
## left stick turn the legs. The flyer: Halo flies like the Banshee, VTOL like a Battlefield jet.

@export var mouse_sensitivity: float = 0.0025
@export var stick_aim_rate: float = 2.2
## When false the pilot gives no input (for example after the match ends).
var enabled: bool = true
var mech: Mech
## The voice menu: while it's open, the mouse and the aiming stick pick a call instead of aiming.
var wheel: VoiceWheel

var _mouse_yaw: float = 0.0
var _mouse_pitch: float = 0.0
var _sprint_latched: bool = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_moved((event as InputEventMouseMotion).relative)
	elif event is InputEventMouseButton and event.pressed and mech != null and enabled and mech.sniping \
			and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		mech.zoom_scope(1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
	elif event.is_action_pressed("toggle_view") and mech != null and enabled:
		mech.toggle_view()


## The mouse moved by this many pixels: it aims, or with free look held it turns the view.
func mouse_moved(relative: Vector2) -> void:
	if wheel != null and wheel.is_open():
		wheel.point(relative)
		return
	# Moving the mouse right looks right (a negative yaw); moving it up looks up.
	# A zoomed scope slows the aim in step, so it stays steady on a far target.
	var steady := 1.0 / maxf(mech.scope_zoom, 1.0) if mech != null else 1.0
	var sensitivity := mouse_sensitivity * Settings.mouse_sens() * steady
	var yaw := -relative.x * sensitivity
	var pitch := -relative.y * sensitivity * (-1.0 if Settings.get_value("invert_y") else 1.0)
	if mech != null and mech.free_look:
		# Free look: the mouse turns the view, not the aim.
		mech.add_look(yaw, pitch)
	else:
		_mouse_yaw += yaw
		_mouse_pitch += pitch


func _physics_process(delta: float) -> void:
	if mech == null or not is_instance_valid(mech):
		return
	var c := mech.controls
	if Vr.active():
		Vr.rig.mech = mech
	var in_vr := Vr.in_cockpit(mech)
	if not enabled or mech.is_dead():
		c.clear()
		mech.free_look = false
		_mouse_yaw = 0.0
		_mouse_pitch = 0.0
		return
	c.throttle = Input.get_axis("move_back", "move_forward")
	c.turn = Input.get_axis("turn_left", "turn_right")
	c.strafe = Input.get_axis("strafe_left", "strafe_right")
	c.vertical = Input.get_axis("descend", "ascend")
	c.jump = Input.is_action_pressed("jump")
	c.sprint = Input.is_action_pressed("sprint")
	if Settings.get_value("sprint_mode") == "toggle":
		if Input.is_action_just_pressed("sprint"):
			_sprint_latched = not _sprint_latched
		c.sprint = _sprint_latched
	var flight: String = Settings.get_value("flight_handling")
	c.banshee = flight == "halo"
	c.vtol = flight == "vtol"
	var how := "walk"
	if c.vtol and mech.is_flying() and not mech.landed and mech.vtol_hover:
		# VTOL hovering on its jets: W and S rise and sink, A and D yaw, Q and E strafe, Shift pushes
		# it forward (fast enough and it becomes a jet) and Ctrl brakes.
		how = "hover"
		c.vertical = Input.get_axis("move_back", "move_forward")
		c.throttle = Input.get_action_strength("sprint") - Input.get_action_strength("descend")
		c.sprint = false
		c.jump = false
	elif c.banshee and mech.is_flying() and not mech.landed:
		# Banshee flying: the mech noses round to where you look by itself. W and S fly forward and
		# back, A and D (and Q and E) strafe, Space rises, Ctrl sinks and Shift boosts.
		how = "banshee"
		c.strafe = clampf(c.strafe + c.turn, -1.0, 1.0)
		c.turn = 0.0
		c.vertical = Input.get_axis("descend", "ascend")
		c.jump = false
	elif mech.is_flying() and not mech.landed:
		# Flying as a jet (VTOL handling, and how the computer pilots fly): W pushes the nose down and
		# S pulls it up, A and D bank, Shift and Ctrl set the speed and Space is the boost. Slowing
		# right down drops a VTOL back into a hover.
		how = "jet"
		c.vertical = Input.get_axis("move_forward", "move_back")
		c.throttle = Input.get_action_strength("sprint") - Input.get_action_strength("descend")
		c.sprint = Input.is_action_pressed("jump")
		c.jump = false
	elif mech.is_flying():
		# Landed on its feet: walk like a ground mech, and Space takes off.
		c.jump = Input.is_action_pressed("jump")
	# In VR the pilot looks round with their head, so there is no free look.
	mech.free_look = Input.is_action_pressed("free_look") and not mech.sniping and not mech.is_dead() and not in_vr
	var stick_yaw := -Input.get_axis("aim_left", "aim_right") * stick_aim_rate * delta
	var stick_pitch := Input.get_axis("aim_down", "aim_up") * stick_aim_rate * delta
	var hotas_aim := _apply_hotas(c, how, in_vr)
	stick_yaw += hotas_aim.x * delta
	stick_pitch += hotas_aim.y * delta
	if wheel != null and wheel.is_open():
		wheel.point_stick(Vector2(-stick_yaw, -stick_pitch) / (stick_aim_rate * delta), delta)
		stick_yaw = 0.0
		stick_pitch = 0.0
	if mech.free_look:
		mech.add_look(stick_yaw, stick_pitch)
		stick_yaw = 0.0
		stick_pitch = 0.0
	if in_vr:
		# In VR the guns aim where the pilot looks, or where their hand points (Options > VR).
		var turn_by := Vr.rig.aim_delta(mech)
		c.aim_yaw_delta = turn_by.x
		c.aim_pitch_delta = turn_by.y
	else:
		c.aim_yaw_delta += _mouse_yaw + stick_yaw
		c.aim_pitch_delta += _mouse_pitch + stick_pitch
	_mouse_yaw = 0.0
	_mouse_pitch = 0.0
	if Input.is_action_just_pressed("center_aim"):
		c.center_aim = true
	# Ghost handling turns the mech toward the aim; in VR, where the aim follows the head, that would
	# swing the cockpit round under the pilot's gaze, so VR always turns the legs with the controls.
	c.steer_to_aim = Settings.get_value("ground_handling") == "halo" and not in_vr
	if c.steer_to_aim and not (mech.is_flying() and not mech.landed):
		_steer_to_aim(c)
	c.fire_primary = Input.is_action_pressed("fire_primary")
	c.fire_secondary = Input.is_action_pressed("fire_secondary")
	c.fire_melee = Input.is_action_pressed("fire_melee")
	c.use_equipment = Input.is_action_pressed("use_equipment")
	c.fire_bomb = Input.is_action_pressed("fire_bomb")


## Adds the HOTAS (if one is plugged in) to the controls for how the mech is moving now ("walk",
## "hover", "banshee" or "jet"); returns how fast it aims, in radians a second (yaw, pitch).
## Walking, hovering and flying the Banshee: the throttle drives, the stick aims, the twist turns
## (Halo handling turns that into a strafe, as with A and D). Flying as a jet: the stick banks and
## pitches, the throttle sets the speed from idle (back) to full (forward), and a second aim axis aims.
func _apply_hotas(c: MechControls, how: String, in_vr: bool) -> Vector2:
	var h := Hotas.read()
	if h.is_empty():
		return Vector2.ZERO
	var rate := stick_aim_rate * float(Settings.get_value("hotas_aim_speed"))
	var stick := Vector2(h["stick_x"], h["stick_y"])
	var second := Vector2(h["aim_x"], h["aim_y"])
	# Right aims right (a negative yaw); up aims up.
	var aim := Vector2(-second.x, second.y) * rate
	if h["throttle_bound"]:
		var speed: float = h["lever"] if how == "jet" else h["drive"]
		c.throttle = clampf(c.throttle + speed, -1.0, 1.0)
	c.strafe = clampf(c.strafe + h["strafe"], -1.0, 1.0)
	if how == "jet":
		# Pull back to climb (as S does), push to dive; sideways banks.
		c.vertical = clampf(c.vertical + stick.y, -1.0, 1.0)
		c.turn = clampf(c.turn + stick.x + h["twist"], -1.0, 1.0)
		return aim
	c.vertical = clampf(c.vertical + h["climb"], -1.0, 1.0)
	if how == "banshee":
		c.strafe = clampf(c.strafe + h["twist"], -1.0, 1.0)
	else:
		c.turn = clampf(c.turn + h["twist"], -1.0, 1.0)
	if in_vr:
		# The headset aims; the stick turns instead.
		c.turn = clampf(c.turn + stick.x, -1.0, 1.0)
		return Vector2.ZERO
	# Stick right aims right (a negative yaw); pulled back aims up.
	return aim + Vector2(-stick.x, stick.y) * rate


## Ghost handling: the turn keys strafe instead, and the legs turn toward the aim, harder the
## further the aim is off the nose. While scoped (or swinging back from the scope) the mech does its
## own turning, so the pilot asks for none.
func _steer_to_aim(c: MechControls) -> void:
	c.strafe = clampf(c.strafe + c.turn, -1.0, 1.0)
	c.turn = 0.0
	if mech.sniping or mech.realigning:
		return
	var off := wrapf(mech.aim_yaw + c.aim_yaw_delta, -PI, PI)
	if absf(off) < deg_to_rad(Points.ghost("deadzone_deg")):
		return
	# A positive yaw looks left, and turning left is a negative turn.
	c.turn = -clampf(off * Points.ghost("steer_gain"), -1.0, 1.0)
