extends SceneTree
## Films a mech's movement for checking animation by eye: a side-on camera follows it through a
## scripted run (stand, walk, run, stop, jump, crouch, crouch-walk, melee, turn) on the flat test
## field, saving numbered frames. tools/anim_preview.sh turns them into a strip and a GIF.
##
##   xvfb-run -a godot --path . --fixed-fps 60 --rendering-driver opengl3 --resolution 960x540 \
##     --script tools/anim_preview.gd -- --mech=velociraptor --out=/tmp/anim/velociraptor
##
## --fixed-fps 60 matters: without it a slow render lets several physics steps run between saved
## frames, and quick moves (a melee strike) fall between them.
## Options: --mech=ID, --out=FOLDER, --every=N (save every Nth physics frame, default 3),
## --only=walk,run,... (just those parts of the run), --view=side|front|three_quarter,
## --zoom=1.4 (further out, e.g. to keep a lunging strike in shot), --ahead=2 (aim the camera this
## many metres in front of the mech).

const STEPS := [
	# [name, seconds, throttle, sprint, jump at (s, or -1), crouch, melee at (s, or -1), turn]
	["stand", 0.8, 0.0, false, -1.0, false, -1.0, 0.0],
	["walk", 2.4, 0.4, false, -1.0, false, -1.0, 0.0],
	["run", 2.4, 1.0, true, -1.0, false, -1.0, 0.0],
	["stop", 1.4, 0.0, false, -1.0, false, -1.0, 0.0],
	["jump", 2.2, 0.6, false, 0.4, false, -1.0, 0.0],
	["crouch", 1.4, 0.0, false, -1.0, true, -1.0, 0.0],
	["crouch_walk", 2.0, 0.6, false, -1.0, true, -1.0, 0.0],
	["stand_up", 1.0, 0.0, false, -1.0, false, -1.0, 0.0],
	["melee", 1.4, 0.0, false, -1.0, false, 0.2, 0.0],
	["turn", 2.4, 0.8, false, -1.0, false, -1.0, 1.0],
]

var _mech: Mech
var _camera: Camera3D
var _out := "/tmp/anim"
var _every := 3
var _view := "side"
var _frame := 0
var _label: Label


func _initialize() -> void:
	_run()


func _arg(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % name):
			return arg.get_slice("=", 1)
	return fallback


func _run() -> void:
	var mech_id := _arg("mech", "lion")
	_out = _arg("out", "/tmp/anim/" + mech_id)
	_every = int(_arg("every", "3"))
	_view = _arg("view", "side")
	var only := _arg("only", "").split(",", false)
	DirAccess.make_dir_recursive_absolute(_out)
	for file in DirAccess.get_files_at(_out):
		DirAccess.remove_absolute(_out.path_join(file))
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	_build_floor(world)
	var rules := Ruleset.load_id("standard")
	_mech = Mech.create(mech_id, rules, {"primary": "", "secondary": "", "equipment": "none", "perk": "none"})
	world.add_child(_mech)
	_mech.global_position = Vector3(0, 2, 0)
	if _mech.is_flying():
		_mech._land()
	_camera = Camera3D.new()
	_camera.fov = 34.0
	world.add_child(_camera)
	_camera.make_current()
	var canvas := CanvasLayer.new()
	root.add_child(canvas)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 22)
	canvas.add_child(_label)
	for i in 30:
		await physics_frame
	for step in STEPS:
		if not only.is_empty() and not only.has(step[0]):
			continue
		await _do(step)
	quit()


func _do(step: Array) -> void:
	var name: String = step[0]
	var seconds: float = step[1]
	var c := _mech.controls
	var t := 0.0
	var struck := false
	while t < seconds:
		c.throttle = float(step[2])
		c.sprint = bool(step[3])
		c.turn = float(step[7])
		c.vertical = -1.0 if bool(step[5]) else 0.0
		# Held for a few frames, so the mech sees it whatever order the frames run in.
		c.jump = float(step[4]) >= 0.0 and t >= float(step[4]) and t < float(step[4]) + 0.12
		if float(step[6]) >= 0.0 and t >= float(step[6]) and not struck:
			struck = true
			for weapon in _mech.weapons:
				if weapon.is_melee():
					_mech.animator.start_strike(weapon.mount_id)
					break
		await physics_frame
		t += 1.0 / float(Engine.physics_ticks_per_second)
		_follow()
		if OS.get_environment("ANIM_DEBUG") != "" and name == "jump":
			print("%.2f y=%.2f vy=%.1f floor=%s jump=%s can=%s cd=%.2f snipe=%s realign=%s" % [t, _mech.global_position.y, _mech.velocity.y, _mech.is_on_floor(), c.jump, _mech.can_jump(), _mech._jump_cooldown, _mech.sniping, _mech.realigning])
		_frame += 1
		if _frame % _every == 0:
			_label.text = "%s  %s  %.1f m/s" % [_mech.def.get("name", ""), name.replace("_", " "), Vector2(_mech.velocity.x, _mech.velocity.z).length()]
			await process_frame
			var image := root.get_texture().get_image()
			image.save_png(_out.path_join("%05d_%s.png" % [_frame, name]))
	c.jump = false


## A wide flat floor with a 2 m checker (so a sliding foot shows against it), sky and sun.
func _build_floor(world: Node3D) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.7, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.82)
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	world.add_child(sun)
	var image := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for x in 64:
		for y in 64:
			image.set_pixel(x, y, Color(0.42, 0.5, 0.42) if (x / 32 + y / 32) % 2 == 0 else Color(0.5, 0.58, 0.5))
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.uv1_triplanar = true
	material.uv1_scale = Vector3(0.25, 0.25, 0.25)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000, 2, 4000)
	shape.shape = box
	shape.position.y = -1.0
	floor.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000, 4000)
	mesh.mesh = plane
	mesh.material_override = material
	floor.add_child(mesh)
	world.add_child(floor)


## How big the mech is: its longest reach from the middle, and its height, from the parts.
func _size() -> Vector2:
	var reach := 1.0
	var low := INF
	var high := -INF
	for part in _mech.def["parts"]:
		var pos: Array = part["pos"]
		var size: Array = part.get("size", [0, 0, 0])
		reach = maxf(reach, maxf(absf(float(pos[0])) + float(size[0]) * 0.5, absf(float(pos[2])) + float(size[2]) * 0.5))
		low = minf(low, float(pos[1]) - float(size[1]) * 0.5)
		high = maxf(high, float(pos[1]) + float(size[1]) * 0.5)
	return Vector2(reach, high - low)


func _follow() -> void:
	# Follows along the ground only (where it stood last), so a jump shows as leaving it.
	var size := _size()
	var at := Vector3(_mech.global_position.x, _mech.animator._ground_y, _mech.global_position.z)
	if _mech.is_flying():
		at.y = _mech.global_position.y - size.y * 0.5
	var distance := size.x * (1.4 if _mech.is_flying() else 2.6) * float(_arg("zoom", "1"))
	at += -_mech.global_transform.basis.z * float(_arg("ahead", "0"))
	var side := _mech.global_transform.basis.x
	var offset := side * distance + Vector3.UP * size.y * 0.5
	match _view:
		"front":
			offset = -_mech.global_transform.basis.z * distance + Vector3.UP * size.y * 0.5
		"three_quarter":
			offset = (side - _mech.global_transform.basis.z).normalized() * distance + Vector3.UP * size.y
	_camera.global_position = at + offset
	_camera.look_at(at + Vector3.UP * size.y * 0.55, Vector3.UP)
