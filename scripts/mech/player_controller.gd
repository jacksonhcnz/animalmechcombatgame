class_name PlayerController
extends Node
## Turns keyboard, mouse and gamepad input into MechControls for one mech.
## The mouse (and the gamepad's right stick) aims the head and weapons.
## Ghost handling (the default): the mech turns by itself toward where the pilot looks, and A, D
## and the left stick's sideways axis strafe. Classic handling: A, D and the left stick turn the legs.

@export var mouse_sensitivity: float = 0.0025
@export var stick_aim_rate: float = 2.2
## When false the pilot gives no input (for example after the match ends).
var enabled: bool = true
var mech: Mech

var _mouse_yaw: float = 0.0
var _mouse_pitch: float = 0.0
var _sprint_latched: bool = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Moving the mouse right looks right (a negative yaw); moving it up looks up.
		# A zoomed scope slows the aim in step, so it stays steady on a far target.
		var steady := 1.0 / maxf(mech.scope_zoom, 1.0) if mech != null else 1.0
		var sensitivity := mouse_sensitivity * Settings.mouse_sens() * steady
		_mouse_yaw -= event.relative.x * sensitivity
		_mouse_pitch -= event.relative.y * sensitivity * (-1.0 if Settings.get_value("invert_y") else 1.0)
	elif event is InputEventMouseButton and event.pressed and mech != null and enabled and mech.sniping \
			and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		mech.zoom_scope(1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
	elif event.is_action_pressed("toggle_view") and mech != null and enabled:
		mech.toggle_view()


func _physics_process(delta: float) -> void:
	if mech == null or not is_instance_valid(mech):
		return
	var c := mech.controls
	if not enabled or mech.is_dead():
		c.clear()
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
	if mech.is_flying() and not mech.landed:
		# Flying: W pushes the nose down and S pulls it up, Shift and Ctrl set the speed and
		# Space is the boost.
		c.vertical = Input.get_axis("move_forward", "move_back")
		c.throttle = Input.get_action_strength("sprint") - Input.get_action_strength("descend")
		c.sprint = Input.is_action_pressed("jump")
		c.jump = false
	elif mech.is_flying():
		# Landed on its feet: walk like a ground mech, and Space takes off.
		c.jump = Input.is_action_pressed("jump")
	c.aim_yaw_delta += _mouse_yaw - Input.get_axis("aim_left", "aim_right") * stick_aim_rate * delta
	c.aim_pitch_delta += _mouse_pitch + Input.get_axis("aim_down", "aim_up") * stick_aim_rate * delta
	_mouse_yaw = 0.0
	_mouse_pitch = 0.0
	if Input.is_action_just_pressed("center_aim"):
		c.center_aim = true
	c.steer_to_aim = Settings.get_value("control_style") == "ghost"
	if c.steer_to_aim and not (mech.is_flying() and not mech.landed):
		_steer_to_aim(c)
	c.fire_primary = Input.is_action_pressed("fire_primary")
	c.fire_secondary = Input.is_action_pressed("fire_secondary")
	c.fire_melee = Input.is_action_pressed("fire_melee")
	c.use_equipment = Input.is_action_pressed("use_equipment")
	c.fire_bomb = Input.is_action_pressed("fire_bomb")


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
