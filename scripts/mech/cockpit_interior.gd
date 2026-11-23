class_name CockpitInterior
extends Node3D
## The inside of a mech's cockpit, seen from the pilot's seat: the cockpit pod model
## (assets/models/cockpit.glb, made in Blender), the same for every mech. It has a blue hull with
## a big windscreen and side and roof windows, the seat, side consoles with throttle grips and a
## centre console with switches and gauges.
##
## The pod is drawn in a little scene of its own (its own world, light and camera at the pilot's
## eyes) and laid over the view, below the HUD, like a picture with see-through windows. So the
## ground and the mech's own body never poke through it, and it stays fixed on the screen while the
## pilot looks around, as the old drawn cockpits did. It only needs drawing again when the window
## changes size or it comes back into view.
##
## From the mech's "cockpit_frame" data:
##   "eye"  (optional) where the pilot's eyes are in the model, in Blender's coordinates
##          [x right, y forward is negative, z up], EYE unless set. Moving it forward opens up
##          the view; moving it back shows more of the cockpit.
##   "nose" (optional) a copy of one of the mech's own parts fixed out ahead of the pilot, like an
##          aircraft's nose (the pterodactyl's beak). Mech builds it and it goes into the pod's
##          scene (add_nose), out past the windscreen and drawn with the cockpit.

const MODEL := "res://assets/models/cockpit.glb"
## Just in front of the headrest, at head height, in Blender's coordinates.
const EYE := Vector3(0.0, -0.2, 1.6)
## Matches the cockpit camera, so the pod lines up with the world seen through it.
const CAMERA_FOV_DEG := 80.0
## The HUD readouts sit on the lower part of the screen, over the console, from this far down.
const CONSOLE_TOP := 0.74
## Where the HUD's health and weapon readouts sit across the screen in cockpit view (from, to as
## fractions of the width): over the side consoles, leaving the centre console clear.
const READOUTS_LEFT := Vector2(0.08, 0.38)
const READOUTS_RIGHT := Vector2(0.62, 0.92)
## Drawn under the HUD (layer 1) and every menu.
const LAYER := -1

var eye: Vector3 = EYE
var _layer: CanvasLayer
var _view: SubViewport
var _camera: Camera3D
var _pod: Node3D


## Where the HUD's readouts start, as a fraction of the screen height from the top.
static func console_top(_frame: Dictionary) -> float:
	return CONSOLE_TOP


static func build(frame: Dictionary, _palette: Dictionary) -> CockpitInterior:
	var cockpit := CockpitInterior.new()
	cockpit.name = "CockpitInterior"
	if frame.has("eye"):
		var e: Array = frame["eye"]
		cockpit.eye = Vector3(float(e[0]), float(e[1]), float(e[2]))
	cockpit._build()
	return cockpit


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "CockpitLayer"
	_layer.layer = LAYER
	add_child(_layer)
	_view = SubViewport.new()
	_view.name = "CockpitView"
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_layer.add_child(_view)
	var picture := TextureRect.new()
	picture.name = "CockpitPicture"
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.texture = _view.get_texture()
	_layer.add_child(picture)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.78, 0.82, 0.95)
	environment.ambient_light_energy = 0.35
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	_view.add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_energy = 1.1
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(25.0), 0.0)
	_view.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_energy = 0.35
	fill.rotation = Vector3(deg_to_rad(-20.0), deg_to_rad(160.0), 0.0)
	_view.add_child(fill)

	# The model faces Blender's -Y, which comes in as +Z: turn it round to face -Z like the camera,
	# and move it so the eye is at the camera.
	_pod = (load(MODEL) as PackedScene).instantiate() as Node3D
	_pod.name = "Pod"
	_pod.rotation.y = PI
	_pod.position = -eye_in_view(eye)
	_view.add_child(_pod)
	_camera = Camera3D.new()
	_camera.name = "PilotEyes"
	_camera.fov = CAMERA_FOV_DEG
	_camera.near = 0.05
	_camera.far = 20.0
	_camera.current = true
	_view.add_child(_camera)


## Where a point given in Blender's coordinates ends up once the pod is turned to face -Z,
## before it is moved to put the eye at the camera.
static func eye_in_view(blender_point: Vector3) -> Vector3:
	# Blender (x, y, z) comes in as (x, z, -y); turning half way round flips x and z.
	return Vector3(-blender_point.x, blender_point.z, blender_point.y)


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _layer != null:
		_layer.visible = is_visible_in_tree()
		if _layer.visible:
			_redraw()


## Matches the picture to the window and draws it again.
func _fit() -> void:
	if not is_inside_tree():
		return
	var size := Vector2i(get_viewport().get_visible_rect().size)
	_view.size = Vector2i(maxi(size.x, 1), maxi(size.y, 1))
	_redraw()


func _redraw() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


## Turns the pilot's head inside the cockpit (free look): x is up and down, y left and right.
func look(head: Vector3) -> void:
	if _camera == null or _camera.rotation == head:
		return
	_camera.rotation = head
	_redraw()


## Fixes the mech's nose (a copy of one of its parts, already placed in cockpit space: x right,
## y up, -z ahead of the eyes) into the pod's scene, so it is drawn with the cockpit, out past the
## windscreen.
func add_nose(nose: Node3D) -> void:
	_view.add_child(nose)
	_redraw()


## The mech's nose in the pod's scene, if it has one.
func nose() -> Node3D:
	return _view.get_node_or_null("Nose") as Node3D


## The pod scene: its own world with the model, lights and the pilot's-eye camera (for tests).
func view() -> SubViewport:
	return _view


func pilot_camera() -> Camera3D:
	return _camera


func pod() -> Node3D:
	return _pod


## Whether the pod is showing on screen.
func showing() -> bool:
	return _layer != null and _layer.visible
