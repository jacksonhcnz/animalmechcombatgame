class_name MechPreview
extends SubViewportContainer
## A mech turning slowly on a stand, in its own little world: for the paint screen.

var _viewport: SubViewport
var _turntable: Node3D
var _mech: Mech
var mech_id: String = ""


func _init() -> void:
	stretch = true
	custom_minimum_size = Vector2(420, 320)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.8)
	env.ambient_light_energy = 0.7
	environment.environment = env
	_viewport.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 1.2
	_viewport.add_child(sun)
	_turntable = Node3D.new()
	_viewport.add_child(_turntable)
	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.fov = 35.0
	_viewport.add_child(camera)


## Shows a mech with a loadout, paint scheme and part upgrades, built again from scratch.
func show_mech(mech: String, loadout: Dictionary, scheme: String, upgrades: Dictionary = {}) -> void:
	mech_id = mech
	if _mech != null and is_instance_valid(_mech):
		_mech.free()
	_mech = Mech.create(mech, Ruleset.load_id("standard"), loadout, scheme, upgrades)
	# Only for show: it doesn't move, fall or think.
	_mech.process_mode = Node.PROCESS_MODE_DISABLED
	_mech.collision_layer = 0
	_mech.collision_mask = 0
	_turntable.add_child(_mech)
	var collider: Dictionary = _mech.def.get("collider", {})
	var size := Vector3(collider.get("size", [4, 4, 6])[0], collider.get("size", [4, 4, 6])[1], collider.get("size", [4, 4, 6])[2])
	var center := Vector3(collider.get("center", [0, 2, 0])[0], collider.get("center", [0, 2, 0])[1], collider.get("center", [0, 2, 0])[2])
	_mech.position = -center
	# Frame the whole mech: its parts can reach past its body box (a flyer's wings).
	var span := size
	for part: Dictionary in _mech.def.get("parts", []):
		var at: Array = part.get("pos", [0, 0, 0])
		var extent: Array = part.get("size", [0, 0, 0])
		span.x = maxf(span.x, (absf(float(at[0])) + float(extent[0]) * 0.5) * 2.0)
		span.z = maxf(span.z, (absf(float(at[2] - center.z)) + float(extent[2]) * 0.5) * 2.0)
	var reach := maxf(span.length() * 0.6, 4.0)
	var camera := _viewport.get_node("Camera") as Camera3D
	camera.position = Vector3(0.0, reach * 0.35, reach * 1.75)
	camera.look_at(Vector3.ZERO)


func mech() -> Mech:
	return _mech


func _process(delta: float) -> void:
	_turntable.rotate_y(delta * 0.5)
