class_name MapEditor
extends Node3D
## The map editor: build a map from blocks on a grid, in the style of a racing game's track editor.
## Pick a block from the palette at the bottom, and it follows the mouse over the grid as a ghost:
## left click places it (hold and drag to paint a row), R turns it, Q and E change the layer it is
## placed on, and X switches to the eraser. With mirror on (M), every block is placed again at the
## other end of the map, so both teams get the same ground. Maps are saved in the player's own
## folder (MapStore) and the Test button plays one at once against a computer pilot.

## The map to open when the editor next starts (set when testing, so leaving the test comes back).
static var reopen: String = ""

const CAMERA_MIN := 20.0
const CAMERA_MAX := 2200.0
const PICK_LAYER := 1 << 19
## The last is as big as Crater Town (1820 m across).
const SIZES: Array[int] = [32, 48, 64, 80, 228]
const HELP := "Left click: place (drag to paint)   R / Shift+R: turn   Q / E: layer down / up   X: eraser   M: mirror   F: pick the block under the mouse\nRight drag: orbit   Middle drag or WASD: pan   Wheel: zoom   Ctrl+Z / Ctrl+Y: undo / redo   Ctrl+S: save"

var map_def: Dictionary
var kind: String = "half_wall"
var turn: int = 0
var layer_index: int = 0
var eraser: bool = false
var mirror: bool = true
var dirty: bool = false

var _cells: Dictionary = {}        # Vector3i -> the block (Array) there
var _nodes: Dictionary = {}        # block key -> its StaticBody3D (drawn mesh and pick shape)
var _undo: Array = []
var _redo: Array = []

var _camera: Camera3D
var _focus := Vector3.ZERO
var _yaw := 0.6
var _pitch := -0.85
var _distance := 260.0
var _orbiting := false
var _panning := false
var _painting := false
var _last_painted: Array = []
var _shell: Node3D
var _grid_lines: MeshInstance3D
var _ghost: MeshInstance3D
var _mirror_ghost: MeshInstance3D
var _ghost_ok_material: StandardMaterial3D
var _ghost_bad_material: StandardMaterial3D
var _ghost_mirror_material: StandardMaterial3D
var _hover_block: Array = []
var _hover_valid := false

var _ui: Control
var _name_edit: LineEdit
var _status: Label
var _message: Label
var _palette: HBoxContainer
var _tabs: HBoxContainer
var _category: String = "Cover"
var _mirror_button: Button
var _eraser_button: Button
var _popup: PanelContainer


func _ready() -> void:
	Settings.apply_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Arena.add_environment(self)
	_camera = Camera3D.new()
	_camera.far = 4000.0
	_camera.fov = 55.0
	add_child(_camera)
	_make_ghost_materials()
	_ghost = MeshInstance3D.new()
	add_child(_ghost)
	_mirror_ghost = MeshInstance3D.new()
	add_child(_mirror_ghost)
	_build_ui()
	var start := reopen
	reopen = ""
	if start != "" and not MapStore.load_map(start).is_empty():
		open_map(start)
	else:
		new_map("New map", 48, "square")


# ---------------------------------------------------------------- the map

func new_map(name: String, size: int, shape: String) -> void:
	map_def = BlockMap.new_map(MapStore.id_for(name), name, size, shape)
	_load_def()
	_say("New %d × %d %s map. Place a north and a south spawn pad, then build." % [size, size, shape])


func open_map(id: String) -> void:
	var def := MapStore.load_map(id)
	if def.is_empty():
		_say("Could not open %s" % id)
		return
	map_def = def.duplicate(true)
	_load_def()
	_say("Opened %s" % map_def.get("name", id))


func _load_def() -> void:
	for node: Node in _nodes.values():
		node.queue_free()
	_nodes.clear()
	_cells.clear()
	_undo.clear()
	_redo.clear()
	var blocks: Array = map_def.get("blocks", [])
	map_def["blocks"] = []
	for block: Array in blocks:
		if BlockMap.fits(map_def, block) and _free(block, []):
			_add(block)
	dirty = false
	layer_index = 0
	if _name_edit != null:
		_name_edit.text = str(map_def.get("name", ""))
	_build_shell()
	var half := BlockMap.half_extent(map_def)
	_focus = Vector3.ZERO
	_distance = clampf(maxf(half.x, half.y) * 1.5, CAMERA_MIN, CAMERA_MAX)
	_update_camera()
	_refresh_ghost_mesh()
	_update_status()


## The floor and edge (and the grid lines, which follow the layer being built on).
func _build_shell() -> void:
	if _shell != null:
		_shell.queue_free()
	_shell = Node3D.new()
	add_child(_shell)
	var shell := BlockMap.Geometry.new()
	BlockMap._floor(shell, map_def)
	BlockMap._edge(shell, map_def)
	_shell.add_child(shell.mesh_instance())
	_grid_lines = MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grid_lines.material_override = material
	_shell.add_child(_grid_lines)
	_draw_grid()


func _draw_grid() -> void:
	var lines := ImmediateMesh.new()
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	var n := BlockMap.grid_size(map_def)
	var half := BlockMap.half_extent(map_def)
	var c := BlockMap.cell()
	var y := layer_index * BlockMap.layer() + 0.08
	var color := Color(0.86, 0.95, 0.42, 0.55) if layer_index == 0 else Color(0.45, 0.85, 1.0, 0.7)
	var round := BlockMap.is_round(map_def)
	var r := BlockMap.radius(map_def)
	# On a big map every cell's line would blur into a haze from afar: there, every fourth line
	# (32 m) is drawn clearly and the ones between faintly.
	var big := maxi(n.x, n.y) > 96
	var faint := Color(color, color.a * 0.2)
	for i in n.x + 1:
		var x := -half.x + i * c
		var reach := sqrt(maxf(r * r - x * x, 0.0)) if round else half.y
		if reach > 0.5:
			var tone := faint if big and i % 4 != 0 else color
			lines.surface_set_color(tone)
			lines.surface_add_vertex(Vector3(x, y, -reach))
			lines.surface_set_color(tone)
			lines.surface_add_vertex(Vector3(x, y, reach))
	for k in n.y + 1:
		var z := -half.y + k * c
		var reach := sqrt(maxf(r * r - z * z, 0.0)) if round else half.x
		if reach > 0.5:
			var tone := faint if big and k % 4 != 0 else color
			lines.surface_set_color(tone)
			lines.surface_add_vertex(Vector3(-reach, y, z))
			lines.surface_set_color(tone)
			lines.surface_add_vertex(Vector3(reach, y, z))
	lines.surface_end()
	_grid_lines.mesh = lines


static func _key(block: Array) -> String:
	return "%s,%d,%d,%d,%d" % [block[0], block[1], block[2], block[3], block[4]]


## Whether every cell a block needs is empty (cells of the blocks in `ignore` count as empty).
func _free(block: Array, ignore: Array) -> bool:
	for c in BlockMap.cells_of(block):
		if _cells.has(c) and not ignore.has(_cells[c]):
			return false
	return true


func _add(block: Array) -> void:
	map_def["blocks"].append(block)
	for c in BlockMap.cells_of(block):
		_cells[c] = block
	var geometry := BlockMap.Geometry.new()
	BlockMap.add_block(geometry, map_def, block)
	var body := StaticBody3D.new()
	body.collision_layer = PICK_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(geometry.faces if not geometry.faces.is_empty() else geometry.positions)
	shape.shape = concave
	body.add_child(shape)
	body.add_child(geometry.mesh_instance())
	body.set_meta("block", block)
	add_child(body)
	_nodes[_key(block)] = body


func _remove(block: Array) -> void:
	var at := -1
	for n in map_def["blocks"].size():
		if map_def["blocks"][n] == block:
			at = n
			break
	if at < 0:
		return
	var stored: Array = map_def["blocks"][at]
	map_def["blocks"].remove_at(at)
	for c in BlockMap.cells_of(stored):
		if _cells.get(c) == stored:
			_cells.erase(c)
	var key := _key(stored)
	if _nodes.has(key):
		_nodes[key].queue_free()
		_nodes.erase(key)


## Does one edit (blocks added and removed), keeping it for undo.
func _apply(added: Array, removed: Array, record: bool = true) -> void:
	for block: Array in removed:
		_remove(block)
	for block: Array in added:
		_add(block)
	if record:
		_undo.append([added, removed])
		_redo.clear()
		if _undo.size() > 500:
			_undo.pop_front()
	dirty = true
	_update_status()


func undo() -> void:
	if _undo.is_empty():
		return
	var step: Array = _undo.pop_back()
	_apply(step[1], step[0], false)
	_redo.append(step)


func redo() -> void:
	if _redo.is_empty():
		return
	var step: Array = _redo.pop_back()
	_apply(step[0], step[1], false)
	_undo.append(step)


## The blocks a placement puts down: the block, and its mirror at the other end with mirror on.
## Empty if it does not fit.
func placement(block: Array) -> Array:
	if not BlockMap.fits(map_def, block) or not _free(block, []):
		return []
	if not mirror:
		return [block]
	var twin := BlockMap.mirror_of(map_def, block)
	var cells := BlockMap.cells_of(block)
	if twin[0] == block[0] and BlockMap.cells_of(twin) == cells:
		return [block]  # it stands across the middle and is its own mirror
	for c in BlockMap.cells_of(twin):
		if cells.has(c):
			return []  # the block and its mirror would overlap on the middle line
	if not BlockMap.fits(map_def, twin) or not _free(twin, []):
		return []
	return [block, twin]


func place(block: Array) -> bool:
	var blocks := placement(block)
	if blocks.is_empty():
		return false
	_apply(blocks, [])
	return true


## Removes a block (and its mirror, with mirror on and the mirror there).
func erase(block: Array) -> void:
	var removed := [block]
	if mirror:
		var twin := BlockMap.mirror_of(map_def, block)
		for c in BlockMap.cells_of(twin):
			if _cells.get(c) == twin and twin != block:
				removed.append(_cells[c])
				break
	_apply([], removed)


func save() -> bool:
	var name := _name_edit.text.strip_edges()
	if name == "":
		name = "Untitled"
	map_def["name"] = name
	map_def["id"] = MapStore.id_for(name)
	var error := MapStore.save(map_def)
	if error != OK:
		_say("Could not save (error %d)" % error)
		return false
	dirty = false
	var problems := BlockMap.play_problems(map_def.duplicate(true))
	_say("Saved %s to %s%s" % [name, ProjectSettings.globalize_path(MapStore.path_for(map_def["id"])), "" if problems.is_empty() else ".  Before it can be played: " + "; ".join(problems)])
	_update_status()
	return true


## Saves the map and plays it at once against a computer pilot; leaving the match comes back here.
func test() -> void:
	var problems := BlockMap.play_problems(map_def.duplicate(true))
	if not problems.is_empty():
		_say("Not ready to test: " + "; ".join(problems))
		return
	if not save():
		return
	reopen = str(map_def["id"])
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 1
	LaunchConfig.map = reopen
	if LaunchConfig.player_name == "":
		LaunchConfig.player_name = "Pilot"
	LaunchConfig.loadout = LoadoutStore.choice_for(LaunchConfig.mech_id)
	get_tree().change_scene_to_file("res://scenes/match.tscn")


# ---------------------------------------------------------------- input

func _focused_on_text() -> bool:
	return get_viewport().gui_get_focus_owner() is LineEdit


func _unhandled_input(event: InputEvent) -> void:
	if _popup != null:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_RIGHT:
				_orbiting = button.pressed
			MOUSE_BUTTON_MIDDLE:
				_panning = button.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					_distance = clampf(_distance * 0.88, CAMERA_MIN, CAMERA_MAX)
					_update_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					_distance = clampf(_distance / 0.88, CAMERA_MIN, CAMERA_MAX)
					_update_camera()
			MOUSE_BUTTON_LEFT:
				_painting = button.pressed
				_last_painted = []
				if button.pressed:
					get_viewport().gui_release_focus()
					_click(button.position)
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _orbiting:
			_yaw -= motion.relative.x * 0.006
			_pitch = clampf(_pitch - motion.relative.y * 0.006, -1.5, -0.12)
			_update_camera()
		elif _panning:
			var scale := _distance * 0.0016
			var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
			var back := Vector3(sin(_yaw), 0.0, cos(_yaw))
			_focus -= (right * motion.relative.x + back * motion.relative.y) * scale
			_clamp_focus()
			_update_camera()
		_hover(motion.position)
		if _painting:
			_click(motion.position)
	elif event is InputEventKey and event.pressed and not _focused_on_text():
		_key_pressed(event as InputEventKey)


func _key_pressed(key: InputEventKey) -> void:
	if key.ctrl_pressed or key.meta_pressed:
		match key.keycode:
			KEY_Z:
				if key.shift_pressed:
					redo()
				else:
					undo()
			KEY_Y:
				redo()
			KEY_S:
				save()
		_hover(get_viewport().get_mouse_position())
		return
	match key.keycode:
		KEY_R:
			turn = posmod(turn + (-1 if key.shift_pressed else 1), 4)
			_refresh_ghost_mesh()
		KEY_E, KEY_PAGEUP:
			set_layer(layer_index + 1)
		KEY_Q, KEY_PAGEDOWN:
			set_layer(layer_index - 1)
		KEY_X:
			set_eraser(not eraser)
		KEY_M:
			set_mirror(not mirror)
		KEY_F:
			_pick_under_mouse()
		KEY_ESCAPE:
			if eraser:
				set_eraser(false)
	_hover(get_viewport().get_mouse_position())
	_update_status()


func _process(delta: float) -> void:
	if _focused_on_text() or _popup != null:
		return
	var move := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	if move != Vector2.ZERO and not Input.is_key_pressed(KEY_CTRL):
		var speed := _distance * (2.4 if Input.is_key_pressed(KEY_SHIFT) else 1.0) * delta
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		var back := Vector3(sin(_yaw), 0.0, cos(_yaw))
		_focus += (right * move.x + back * move.y) * speed
		_clamp_focus()
		_update_camera()
		_hover(get_viewport().get_mouse_position())


func _clamp_focus() -> void:
	var half := BlockMap.half_extent(map_def)
	_focus.x = clampf(_focus.x, -half.x, half.x)
	_focus.z = clampf(_focus.z, -half.y, half.y)
	_focus.y = layer_index * BlockMap.layer()


func _update_camera() -> void:
	var offset := Vector3(sin(_yaw) * cos(_pitch), -sin(_pitch), cos(_yaw) * cos(_pitch)) * _distance
	_camera.look_at_from_position(_focus + offset, _focus, Vector3.UP)


func set_layer(value: int) -> void:
	layer_index = clampi(value, 0, 40)
	_focus.y = layer_index * BlockMap.layer()
	_update_camera()
	_draw_grid()
	_update_status()


func set_eraser(on: bool) -> void:
	eraser = on
	_eraser_button.button_pressed = on
	_ghost.visible = not on
	_mirror_ghost.visible = false
	_update_status()


func set_mirror(on: bool) -> void:
	mirror = on
	_mirror_button.button_pressed = on
	_update_status()


func select(id: String) -> void:
	kind = id
	set_eraser(false)
	_category = str(BlockMap.block_def(id).get("category", _category))
	_fill_palette()
	_refresh_ghost_mesh()
	_update_status()


## The point on the layer being built on under the mouse, if the mouse is over it.
func _layer_point(screen: Vector2) -> Variant:
	var from := _camera.project_ray_origin(screen)
	var dir := _camera.project_ray_normal(screen)
	var plane := Plane(Vector3.UP, layer_index * BlockMap.layer())
	return plane.intersects_ray(from, dir)


## The placed block under the mouse, or [] if there is none.
func _block_under(screen: Vector2) -> Array:
	var from := _camera.project_ray_origin(screen)
	var query := PhysicsRayQueryParameters3D.create(from, from + _camera.project_ray_normal(screen) * 5000.0, PICK_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit["collider"].has_meta("block"):
		return hit["collider"].get_meta("block")
	return []


## The block to place with the ghost over this point: centred on the cell under the mouse.
func block_at(point: Vector3) -> Array:
	var c := BlockMap.cell_at(map_def, point)
	var f := BlockMap.footprint(kind, turn)
	return [kind, c.x - (f.x - 1) / 2, layer_index, c.y - (f.z - 1) / 2, turn]


func _hover(screen: Vector2) -> void:
	if eraser or map_def.is_empty():
		_ghost.visible = false
		_mirror_ghost.visible = false
		return
	var point: Variant = _layer_point(screen)
	if point == null:
		_ghost.visible = false
		_mirror_ghost.visible = false
		return
	_hover_block = block_at(point)
	var blocks := placement(_hover_block)
	_hover_valid = not blocks.is_empty()
	_ghost.visible = true
	_ghost.transform = BlockMap.block_transform(map_def, _hover_block)
	_ghost.material_override = _ghost_ok_material if _hover_valid else _ghost_bad_material
	_mirror_ghost.visible = mirror and blocks.size() == 2
	if _mirror_ghost.visible:
		_mirror_ghost.transform = BlockMap.block_transform(map_def, blocks[1])


func _click(screen: Vector2) -> void:
	if eraser:
		var block := _block_under(screen)
		if not block.is_empty() and block != _last_painted:
			_last_painted = block
			erase(block)
		return
	var point: Variant = _layer_point(screen)
	if point == null:
		return
	var block := block_at(point)
	if block == _last_painted:
		return
	if place(block):
		_last_painted = block
	_hover(screen)


## Takes the kind, turn and layer of the placed block under the mouse.
func _pick_under_mouse() -> void:
	var block := _block_under(get_viewport().get_mouse_position())
	if block.is_empty():
		return
	turn = int(block[4])
	set_layer(int(block[2]))
	select(str(block[0]))


# ---------------------------------------------------------------- ghost

func _make_ghost_materials() -> void:
	_ghost_ok_material = _ghost_material(Color(0.55, 1.0, 0.45, 0.55))
	_ghost_bad_material = _ghost_material(Color(1.0, 0.3, 0.25, 0.55))
	_ghost_mirror_material = _ghost_material(Color(0.5, 0.8, 1.0, 0.35))


static func _ghost_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	return material


func _refresh_ghost_mesh() -> void:
	var shape := BlockMap.Geometry.new()
	BlockMap.add_block(shape, map_def, [kind, 0, 0, 0, turn], true)
	# The footprint's outline on the floor of the layer, so the cells it takes are plain to see.
	# (The ghost is drawn unturned and the node turns it, so this is the unturned footprint.)
	var f := BlockMap.footprint(kind, 0)
	var half := Vector3(f.x, 0, f.z) * BlockMap.cell() * 0.5
	shape.box(Transform3D.IDENTITY, Vector3(-half.x, 0.02, -half.z), Vector3(half.x, 0.12, half.z), Color.WHITE, false, false)
	var mesh := shape.mesh_instance().mesh
	_ghost.mesh = mesh
	_mirror_ghost.mesh = mesh
	_mirror_ghost.material_override = _ghost_mirror_material
	_hover(get_viewport().get_mouse_position())


# ---------------------------------------------------------------- the panels

func _build_ui() -> void:
	var layer_node := CanvasLayer.new()
	add_child(layer_node)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer_node.add_child(_ui)

	var top := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 10)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_ui.add_child(top)
	var bar := UiKit.hbox(top, 8)
	bar.add_child(UiKit.mono("Map editor"))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Map name"
	UiKit.style_input(_name_edit)
	# The name box takes what room is left, so the bar fits narrower windows.
	_name_edit.custom_minimum_size = Vector2(140, 34)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.add_theme_font_size_override("font_size", UiKit.BODY_SIZE)
	bar.add_child(_name_edit)
	for item: Array in [["New", _show_new], ["Open", _show_open], ["Save", func() -> void: save()], ["Test", test]]:
		var b := UiKit.outline_button(item[0], item[1]) if item[0] != "Test" else UiKit.primary_button(item[0], item[1])
		_small(b, Vector2(76, 34))
		bar.add_child(b)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(8, 0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(gap)
	_mirror_button = _toggle("Mirror (M)", true, func(on: bool) -> void: set_mirror(on))
	bar.add_child(_mirror_button)
	_eraser_button = _toggle("Eraser (X)", false, func(on: bool) -> void: set_eraser(on))
	bar.add_child(_eraser_button)
	for item: Array in [["Undo", undo], ["Redo", redo]]:
		var b := UiKit.outline_button(item[0], func() -> void:
			item[1].call()
			_update_status())
		_small(b, Vector2(70, 34))
		bar.add_child(b)
	var leave := UiKit.primary_button("Main menu", _exit)
	leave.name = "MainMenu"
	_small(leave, Vector2(120, 34))
	bar.add_child(leave)

	var bottom := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 10)
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ui.add_child(bottom)
	var column := UiKit.vbox(bottom, 4)
	_status = UiKit.mono("", UiKit.LIME, UiKit.CAPTION_SIZE)
	column.add_child(_status)
	_tabs = UiKit.hbox(column, 6)
	for category: String in BlockMap.catalog().get("categories", []):
		var tab := UiKit.link_button(category, UiKit.DIM, func() -> void:
			_category = category
			_fill_palette(), true)
		tab.set_meta("category", category)
		tab.add_theme_font_size_override("font_size", UiKit.SMALL_SIZE)
		_tabs.add_child(tab)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 46)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_palette = HBoxContainer.new()
	_palette.add_theme_constant_override("separation", 6)
	scroll.add_child(_palette)
	var help := UiKit.label(HELP, UiKit.CAPTION_SIZE, UiKit.DIM)
	column.add_child(help)
	_message = UiKit.label("", UiKit.SMALL_SIZE, UiKit.TEXT)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_message)
	_fill_palette()


func _toggle(text: String, on: bool, changed: Callable) -> Button:
	var b := UiKit.outline_button(text, func() -> void: pass)
	b.toggle_mode = true
	b.button_pressed = on
	_small(b, Vector2(124, 34))
	b.toggled.connect(changed)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = UiKit.LIME_SOFT
	pressed.border_color = UiKit.LIME
	pressed.set_border_width_all(1)
	pressed.set_corner_radius_all(4)
	b.add_theme_stylebox_override("pressed", pressed)
	return b


static func _small(b: Button, minimum: Vector2, font_size: int = 14) -> void:
	b.custom_minimum_size = minimum
	b.add_theme_font_size_override("font_size", font_size)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	for style in ["normal", "hover", "pressed", "focus"]:
		var box: StyleBox = b.get_theme_stylebox(style)
		if box != null:
			var copy := box.duplicate() as StyleBox
			copy.content_margin_left = 8
			copy.content_margin_right = 8
			copy.content_margin_top = 4
			copy.content_margin_bottom = 4
			b.add_theme_stylebox_override(style, copy)


func _fill_palette() -> void:
	if _palette == null:
		return
	for tab: Button in _tabs.get_children():
		tab.add_theme_color_override("font_color", UiKit.LIME if tab.get_meta("category") == _category else UiKit.DIM)
	for child in _palette.get_children():
		child.queue_free()
	for block: Dictionary in BlockMap.catalog().get("blocks", []):
		if str(block.get("category", "")) != _category:
			continue
		var id := str(block["id"])
		var size: Array = block["size"]
		var text := "%s\n%d×%d, %d m" % [block.get("name", id), int(size[0]), int(size[2]), int(float(size[1]) * BlockMap.layer())]
		var b := UiKit.primary_button(text, select.bind(id)) if id == kind else UiKit.outline_button(text, select.bind(id))
		_small(b, Vector2(104, 44), 12)
		_palette.add_child(b)


func _update_status() -> void:
	if _status == null or map_def.is_empty():
		return
	var tool := "ERASER" if eraser else "%s, turned %d°" % [BlockMap.block_def(kind).get("name", kind), turn * 90]
	var n := BlockMap.grid_size(map_def)
	_status.text = "%s   /   Layer %d (%d m)   /   Mirror %s   /   %d blocks   /   %d × %d %s%s" % [
		tool, layer_index, int(layer_index * BlockMap.layer()), "on" if mirror else "off", map_def["blocks"].size(), n.x, n.y,
		str(map_def.get("shape", "square")), "   /   unsaved" if dirty else ""]


func _say(text: String) -> void:
	if _message != null:
		_message.text = text


func _exit() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _close_popup() -> void:
	if _popup != null:
		_popup.queue_free()
		_popup = null


func _open_popup(title: String) -> VBoxContainer:
	_close_popup()
	_popup = UiKit.panel(UiKit.PANEL, UiKit.LIME, 22)
	_popup.set_anchors_preset(Control.PRESET_CENTER)
	_popup.custom_minimum_size = Vector2(460, 0)
	_ui.add_child(_popup)
	var box := UiKit.vbox(_popup, 10)
	box.add_child(UiKit.heading(title, UiKit.PANEL_TITLE_SIZE))
	_popup.resized.connect(func() -> void:
		if _popup != null:
			_popup.position = (_ui.size - _popup.size) * 0.5)
	return box


func _show_new() -> void:
	var box := _open_popup("New map")
	var name_edit := LineEdit.new()
	name_edit.text = "New map"
	UiKit.style_input(name_edit)
	box.add_child(UiKit.mono("Name", UiKit.DIM, UiKit.CAPTION_SIZE))
	box.add_child(name_edit)
	box.add_child(UiKit.mono("Size (cells of 8 m)", UiKit.DIM, UiKit.CAPTION_SIZE))
	var size_pick := OptionButton.new()
	for s in SIZES:
		size_pick.add_item("%d × %d  (%d m across%s)" % [s, s, int(s * BlockMap.cell()), ", Crater Town size" if s == SIZES[-1] else ""])
	size_pick.select(1)
	UiKit.style_input(size_pick)
	box.add_child(size_pick)
	box.add_child(UiKit.mono("Shape", UiKit.DIM, UiKit.CAPTION_SIZE))
	var shape_pick := OptionButton.new()
	shape_pick.add_item("Square, walled")
	shape_pick.add_item("Round, under a dome")
	UiKit.style_input(shape_pick)
	box.add_child(shape_pick)
	var row := UiKit.hbox(box, 10)
	row.add_child(UiKit.primary_button("Create", func() -> void:
		var name := name_edit.text.strip_edges()
		_close_popup()
		new_map(name if name != "" else "New map", SIZES[size_pick.selected], "round" if shape_pick.selected == 1 else "square")))
	row.add_child(UiKit.outline_button("Cancel", _close_popup))


func _show_open() -> void:
	var box := _open_popup("Open a map")
	var ids := MapStore.ids()
	if ids.is_empty():
		box.add_child(UiKit.label("No saved maps yet.", UiKit.BODY_SIZE, UiKit.DIM))
	for id in ids:
		var row := UiKit.hbox(box, 8)
		var def := MapStore.load_map(id)
		var name_label := UiKit.label("%s   %s" % [def.get("name", id), "(%d blocks)" % def.get("blocks", []).size()], UiKit.BODY_SIZE)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		row.add_child(UiKit.outline_button("Open", func() -> void:
			_close_popup()
			open_map(id)))
		row.add_child(UiKit.link_button("Delete", UiKit.DIM, func() -> void:
			MapStore.delete(id)
			_show_open()))
	box.add_child(UiKit.outline_button("Close", _close_popup))
