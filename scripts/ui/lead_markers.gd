class_name LeadMarkers
extends Control
## The Targeting Computer's markers. For each enemy in sight, a small diamond for each gun marks
## where to aim to hit it if it keeps its speed and direction, in that gun's tracer colour, joined
## to the enemy by a thin line. Put the crosshair on a diamond and fire: the diamond fills in when
## the aim is on it (close enough for the computer to send the shot there).

const SIZE := 7.0

## [{"from": Vector2, "to": Vector2, "color": Color, "locked": bool}] in this control's coordinates.
var _marks: Array[Dictionary] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Works the markers out again for `mech` seen through `camera`; `to_local_point` turns a screen
## point into this control's coordinates.
func refresh(mech: Mech, camera: Camera3D, to_local_point: Callable) -> void:
	_marks.clear()
	if mech != null and camera != null and Targeting.has_computer(mech) and not mech.is_dead() and not mech.sniping:
		var origin := mech.aim_origin()
		var direction := mech.aim_direction()
		var lock := float(Targeting.settings(mech).get("lock_m", 3.0))
		var guns: Array[WeaponState] = []
		var seen := {}
		for weapon in mech.weapons:
			if Targeting.leads_for(weapon) and mech.damage.mount_online(weapon.mount_id) and not seen.has(weapon.def.get("id", "")):
				seen[weapon.def.get("id", "")] = true
				guns.append(weapon)
		if not guns.is_empty():
			for target in Targeting.targets(mech):
				var body := Targeting.target_point(target)
				if camera.is_position_behind(body):
					continue
				var from: Vector2 = to_local_point.call(camera.unproject_position(body))
				for weapon in guns:
					var point: Variant = Targeting.lead(mech, weapon, target)
					if point == null or camera.is_position_behind(point):
						continue
					var offset: Vector3 = point - origin
					var along := offset.dot(direction)
					var locked := along > 0.0 and (offset - direction * along).length() <= lock
					_marks.append({
						"from": from,
						"to": to_local_point.call(camera.unproject_position(point)),
						"color": Color.html(str(weapon.def.get("tracer_color", "#ffffff"))),
						"locked": locked,
					})
	queue_redraw()


func _draw() -> void:
	for mark in _marks:
		var color: Color = mark["color"]
		var to: Vector2 = mark["to"]
		draw_line(mark["from"], to, Color(color, 0.45), 1.5, true)
		var size := SIZE * (1.4 if mark["locked"] else 1.0)
		var diamond := PackedVector2Array([to + Vector2(0, -size), to + Vector2(size, 0), to + Vector2(0, size), to + Vector2(-size, 0)])
		if mark["locked"]:
			draw_colored_polygon(diamond, Color(color, 0.85))
		diamond.append(diamond[0])
		draw_polyline(diamond, Color(0, 0, 0, 0.6), 4.0, true)
		draw_polyline(diamond, color, 2.0, true)
