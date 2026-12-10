class_name AllyMarkers
extends Control
## Teammates are marked, not painted: a small lime chevron over each teammate's mech with their
## name, seen through walls, so a mech without one is an enemy. Only in team play (a free-for-all
## has no teammates); the marker shrinks and fades with distance so it doesn't hide the fight.

const COLOR := Color("#c8f04a")
const NEAR := 40.0
const FAR := 400.0

## [{"at": Vector2, "name": String, "scale": float, "alpha": float}] in this control's coordinates.
var _marks: Array[Dictionary] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## The point a marker sits on: a little above the top of the mech's body.
static func marker_point(mech: Mech) -> Vector3:
	var collider: Dictionary = mech.def.get("collider", {})
	var size: Array = collider.get("size", [3, 4, 3])
	var center: Array = collider.get("center", [0, 2, 0])
	return mech.global_position + Vector3.UP * (float(center[1]) + float(size[1]) * 0.5 + 1.5)


## The mechs `mech`'s pilot should see marked: its living teammates.
static func teammates_of(mech: Mech) -> Array[Mech]:
	var found: Array[Mech] = []
	if mech == null or not is_instance_valid(mech) or not mech.is_inside_tree():
		return found
	for node in mech.get_tree().get_nodes_in_group("mechs"):
		var other := node as Mech
		if other != null and other != mech and is_instance_valid(other) and other.team == mech.team and not other.is_dead():
			found.append(other)
	return found


func refresh(mech: Mech, camera: Camera3D, to_local_point: Callable) -> void:
	_marks.clear()
	if mech != null and camera != null:
		for other in teammates_of(mech):
			var point := marker_point(other)
			if camera.is_position_behind(point):
				continue
			var distance := camera.global_position.distance_to(point)
			var t := clampf((distance - NEAR) / (FAR - NEAR), 0.0, 1.0)
			_marks.append({
				"at": to_local_point.call(camera.unproject_position(point)),
				"name": other.pilot_name,
				"scale": lerpf(1.0, 0.6, t),
				"alpha": lerpf(0.95, 0.55, t),
				"lift": 0.0,
			})
	# Names of teammates standing close together are stacked rather than drawn over each other.
	_marks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["at"] as Vector2).y > (b["at"] as Vector2).y)
	for i in _marks.size():
		for j in i:
			var gap: Vector2 = (_marks[i]["at"] as Vector2) - (_marks[j]["at"] as Vector2)
			if absf(gap.x) < 90.0 and absf(gap.y + float(_marks[i]["lift"]) - float(_marks[j]["lift"])) < 16.0:
				_marks[i]["lift"] = float(_marks[j]["lift"]) + 16.0
	queue_redraw()


func marks() -> Array[Dictionary]:
	return _marks


func _draw() -> void:
	var font := UiKit.mono_font()
	for mark in _marks:
		var at: Vector2 = mark["at"]
		var size := 9.0 * float(mark["scale"])
		if size < 1.0 or not at.is_finite():
			continue  # too small (or off in the distance) to draw: a chevron that size can't be filled
		var color := Color(COLOR, float(mark["alpha"]))
		var chevron := PackedVector2Array([at + Vector2(-size, -size * 1.1), at + Vector2(0, 0), at + Vector2(size, -size * 1.1), at + Vector2(0, -size * 0.45)])
		draw_colored_polygon(chevron, Color(0, 0, 0, 0.5 * float(mark["alpha"])), PackedVector2Array(), null)
		var inner := PackedVector2Array()
		for p in chevron:
			inner.append(at + (p - at) * 0.82 + Vector2(0, -1))
		draw_colored_polygon(inner, color)
		var name := str(mark["name"])
		if name != "":
			var font_size := roundi(12 * float(mark["scale"]) + 2)
			var width := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var spot := at + Vector2(-width * 0.5, -size * 1.4 - 4 - float(mark["lift"]))
			draw_string_outline(font, spot, name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0, 0, 0, 0.6 * float(mark["alpha"])))
			draw_string(font, spot, name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
