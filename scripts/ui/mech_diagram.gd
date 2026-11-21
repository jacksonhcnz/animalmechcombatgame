class_name MechDiagram
extends Control
## The health readout drawn as a picture: a black silhouette of the player's own mech, with a line
## from each area of it out to that area's health in a column at either side. Parts are grouped into
## a few areas so it stays easy to read: each limb with its joints, the body, the guns with their
## mounting, the head and the tail. Parts that are knocked out turn grey.
## Used instead of the text list unless "HUD as plain text" is on (Options > Visuals).

const LINE := Color(0.05, 0.05, 0.05)
const TEXT := Color(0.0, 0.0, 0.0)
## The thin white edge round the text and lines (the silhouette gets one from its shader).
const EDGE := Color(1.0, 1.0, 1.0, 0.95)
const EDGE_WIDTH := 3
const HURT := Color(0.78, 0.4, 0.0)
const CRITICAL := Color(0.75, 0.1, 0.08)

var _mech: Mech
var _show_parts := true
var _picture: Silhouette
## The silhouette on screen, and a layer above it for the lines and numbers.
var _image: TextureRect
var _overlay: Control
## Part id -> its copy in the silhouette, for the parts that have their own health.
var _copies: Dictionary = {}
## The areas: each an array of the part ids in it.
var _groups: Array = []
## Where each area's line starts, as a share of the picture (0..1 across and down), in the same order.
var _anchors: Array[Vector2] = []
## Part id -> its full health, to weigh the parts of an area.
var _full: Dictionary = {}
## Which parts were knocked out when the picture was last drawn.
var _lost_key: String = ""


## Shows this mech. `show_parts` is false when the ruleset has no location damage: then only the
## overall health is shown.
func bind(mech: Mech, show_parts: bool) -> void:
	_clear()
	_mech = mech
	_show_parts = show_parts
	if mech == null or mech.rig == null:
		return
	# Walkers are seen from the side, a little from the front and above, so the far legs show; the
	# flyer is seen from above, so its wings show.
	if mech.is_flying():
		# From above and a little behind, nose pointing up the picture.
		_picture = Silhouette.new(mech.rig, Vector2i(480, 440), Vector3(0.0, 1.0, 0.45), false, Vector3.FORWARD)
	else:
		_picture = Silhouette.new(mech.rig, Vector2i(560, 400), Vector3(0.82, 0.35, -0.45))
	_picture.attach(self)
	_image = _picture.make_rect()
	add_child(_image)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay.bind(_overlay))
	add_child(_overlay)
	var by_area: Dictionary = {}
	for part in mech.def["parts"]:
		var id: String = part["id"]
		if mech.damage.is_cosmetic(id):
			continue
		var copy := _picture.model.find_child("Part_" + id, true, false)
		if copy == null:
			continue
		_copies[id] = copy
		_full[id] = float(part["health"])
		var area := area_of(mech.def, id)
		if not by_area.has(area):
			by_area[area] = []
			_groups.append(by_area[area])
		by_area[area].append(id)
	for ids in _groups:
		var nodes: Array = []
		for id in ids:
			nodes.append(_copies[id])
		_anchors.append(_picture.to_pixels(_picture.centre_of(nodes)) / Vector2(_picture.viewport.size))
	_lost_key = ""


## Which area a part's health counts toward: a limb (with its joints), "body", "guns", or the part
## itself (the head, the tail).
static func area_of(mech_def: Dictionary, part_id: String) -> String:
	var parts: Dictionary = {}
	for part in mech_def["parts"]:
		parts[part["id"]] = part
	var id := part_id
	while parts.has(id):
		var kind := str(parts[id].get("kind", ""))
		if kind in ["leg", "arm", "wing", "limb"]:
			return id
		id = str(parts[id].get("parent", ""))
	var own := str(parts[part_id].get("kind", ""))
	if own == "torso":
		return "body"
	if own in ["mast", "gimbal", "pod"]:
		return "guns"
	return part_id


func _clear() -> void:
	if _picture != null:
		_picture.viewport.queue_free()
	for node in [_image, _overlay]:
		if node != null:
			node.queue_free()
	_image = null
	_overlay = null
	_picture = null
	_copies.clear()
	_groups.clear()
	_anchors.clear()
	_full.clear()


func _process(_delta: float) -> void:
	if _mech == null or not is_instance_valid(_mech) or _picture == null or not is_visible_in_tree():
		return
	var key := ""
	for id in _copies:
		if _mech.damage.is_part_disabled(id):
			key += id + ","
	if key != _lost_key:
		_lost_key = key
		for id in _copies:
			_picture.set_lost(_copies[id], _mech.damage.is_part_disabled(id))
		_picture.redraw()
	var placed := _picture.fit(_picture_area())
	if _image.position != placed.position or _image.size != placed.size:
		_image.position = placed.position
		_image.size = placed.size
	_overlay.queue_redraw()


func _font_size() -> int:
	return clampi(roundi(size.y / 21.0), 10, 18)


## The middle of the readout, between the two columns of numbers and under the title.
func _picture_area() -> Rect2:
	var font_size := _font_size()
	var column := size.x * 0.13 if _show_parts else 0.0
	return Rect2(Vector2(column + 4.0, font_size + 8.0), Vector2(size.x - column * 2.0 - 8.0, size.y - font_size - 12.0))


## Text in black with a thin white edge.
func _text(at: Vector2, text: String, font: Font, font_size: int, color: Color) -> void:
	_overlay.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, EDGE_WIDTH, EDGE)
	_overlay.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_overlay(canvas: Control) -> void:
	if canvas != _overlay:
		return  # an old layer, on its way out
	if _mech == null or not is_instance_valid(_mech) or _picture == null:
		return
	var font := get_theme_default_font()
	var font_size := _font_size()
	_text(Vector2(8.0, font_size + 4.0), "HEALTH %d%%" % roundi(_mech.damage.total_ratio() * 100.0), font, font_size, TEXT)
	if not _show_parts:
		return
	var area := _picture_area()
	var picture := Rect2(_image.position, _image.size)
	var column := size.x * 0.13

	# Share the areas between the two columns, the left-most half on the left, then stack each
	# column's numbers in the order of their areas, top to bottom, without overlapping.
	var items: Array = []
	for i in _groups.size():
		items.append([picture.position + _anchors[i] * picture.size, i])
	items.sort_custom(func(a: Array, b: Array) -> bool: return a[0].x < b[0].x)
	var half := ceili(items.size() / 2.0)
	var fits := floori(area.size.y / maxf(half, 1.0)) - 2
	var label_size := clampi(mini(font_size, fits), 8, 18)
	var spacing := minf(float(label_size) + 3.0, area.size.y / maxf(half, 1.0))
	_column(items.slice(0, half), column - 4.0, area, spacing, font, label_size, true)
	_column(items.slice(half), size.x - column + 4.0, area, spacing, font, label_size, false)


func _column(items: Array, edge: float, area: Rect2, spacing: float, font: Font, font_size: int, on_left: bool) -> void:
	if items.is_empty():
		return
	items.sort_custom(func(a: Array, b: Array) -> bool: return a[0].y < b[0].y)
	var top := area.position.y + spacing * 0.5
	var bottom := area.end.y - spacing * 0.5
	var ys: Array[float] = []
	for item in items:
		ys.append(clampf(item[0].y, top, bottom))
	for i in range(1, ys.size()):
		ys[i] = maxf(ys[i], ys[i - 1] + spacing)
	if not ys.is_empty() and ys[ys.size() - 1] > bottom:
		ys[ys.size() - 1] = bottom
		for i in range(ys.size() - 2, -1, -1):
			ys[i] = minf(ys[i], ys[i + 1] - spacing)
	for i in items.size():
		var at: Vector2 = items[i][0]
		var group: Array = _groups[items[i][1]]
		var label_at := Vector2(edge, ys[i])
		var elbow := Vector2(edge + (10.0 if on_left else -10.0), ys[i])
		var line := PackedVector2Array([at, elbow, label_at])
		_overlay.draw_circle(at, 3.4, EDGE)
		_overlay.draw_polyline(line, EDGE, 3.0, true)
		_overlay.draw_circle(at, 2.2, LINE)
		_overlay.draw_polyline(line, LINE, 1.0, true)
		var text := _health_text(group)
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var x := edge - width - 3.0 if on_left else edge + 3.0
		_text(Vector2(x, ys[i] + font_size * 0.35), text, font, font_size, _health_color(group))


## An area's health: its parts' health added up, weighed by how much each can take.
func area_ratio(group: Array) -> float:
	var have := 0.0
	var full := 0.0
	for id in group:
		have += _mech.damage.part_ratio(id) * float(_full[id])
		full += float(_full[id])
	return have / full if full > 0.0 else 0.0


func _any_lost(group: Array) -> bool:
	for id in group:
		if _mech.damage.is_part_disabled(id):
			return true
	return false


func _health_text(group: Array) -> String:
	var ratio := area_ratio(group)
	return "X" if ratio <= 0.0 else str(roundi(ratio * 100.0))


## Red as soon as any part of the area is knocked out, so a lost joint shows even on a strong limb.
func _health_color(group: Array) -> Color:
	var ratio := area_ratio(group)
	if _any_lost(group) or ratio <= 0.33:
		return CRITICAL
	return TEXT if ratio > 0.66 else HURT
