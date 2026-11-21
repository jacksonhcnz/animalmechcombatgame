class_name CockpitInterior
extends RefCounted
## Builds the inside of a mech's cockpit, seen from the pilot's seat. Every mech has its own
## cockpit, picked by "style" in its "cockpit_frame" data:
##   "lion"        an armoured hunter's cab: plated walls and roof, a six-sided windscreen with
##                 chamfered top corners, a fringe of mane spikes along the top, gauges on the
##                 pillars and twin throttle levers.
##   "raptor"      a narrow stalker's cab: a rib-cage roof, feather slats down the walls, the sniper
##                 scope's periscope eyepiece at the top, side joysticks and a lit console strip.
##   "pterodactyl" a fighter canopy: curved canopy bows instead of a header beam, canopy rails and a
##                 throttle, with the beak out ahead like an aircraft's nose
##                 (see "nose" below, built by Mech).
##   "frame"       (or no style) the plain frame: header, pillars and roof struts.
## All of them share the console at the bottom: it slopes up from the screen's lower corners to
## the base of the windscreen, with two darker bays where the HUD readouts sit (see Hud).
##
## The numbers come from "cockpit_frame", as fractions of the screen (1 is the screen edge,
## measured from the centre): "top" is [half width, height] of the windscreen's top corners,
## "bottom" is [half width, height] of its bottom corners (height below the centre, so
## negative), "distance" is how far ahead the windscreen sits, and "beam" is the thickness of
## the structure. "nose" (optional) fixes a copy of one of the mech's own parts ahead of the
## pilot: {"part", "pos" in cockpit space, "rot_deg", "scale"}. Nothing is ever built over the
## middle of the view, round the crosshair.

## How far in front of the eyes the near ends of the roof struts and console start.
const NEAR := 0.3
## The reference screen shape. The frame is laid out for this and the sides fall off-screen on
## narrower windows.
const ASPECT := 16.0 / 9.0
const CAMERA_FOV_DEG := 80.0
const STYLES: Array[String] = ["frame", "lion", "raptor", "pterodactyl"]


## Where a screen position (x and y in -1..1 from the centre) lands at a depth, in cockpit space.
static func screen_point(nx: float, ny: float, depth: float) -> Vector3:
	var half_height := tan(deg_to_rad(CAMERA_FOV_DEG) * 0.5) * depth
	return Vector3(nx * half_height * ASPECT, ny * half_height, -depth)


## Where the console's far edge sits on the screen, as a fraction of the screen height from
## the top. The HUD uses it to place readouts on the console.
static func console_top(frame: Dictionary) -> float:
	return (1.0 - float(frame["bottom"][1])) * 0.5


static func build(frame: Dictionary, palette: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "CockpitInterior"
	var k := _Kit.new(root, frame, palette)
	# The console: a flat slope from the bottom of the screen up to the windscreen's base, with
	# two darker bays where the readouts sit.
	var console := k.quad("Console", [k.near_bl, k.near_br, k.far_br, k.far_bl], k.console_color, 0)
	console.set_meta("far_edge_y", k.far_bl.y)
	k.bay("BayLeft", 0.04, 0.47)
	k.bay("BayRight", 0.53, 0.96)
	match str(frame.get("style", "frame")):
		"lion":
			_lion(k)
		"raptor":
			_raptor(k)
		"pterodactyl":
			_pterodactyl(k)
		_:
			_plain(k)
	return root


# ------------------------------------------------------------------------------------ the cockpits

## The plain frame: header, pillars, roof struts and a lip along the console.
static func _plain(k: _Kit) -> void:
	k.beam("Header", k.far_tl, k.far_tr, k.thick, k.structure)
	k.beam("PillarLeft", k.far_bl, k.far_tl, k.thick * 1.1, k.structure)
	k.beam("PillarRight", k.far_br, k.far_tr, k.thick * 1.1, k.structure)
	k.beam("StrutLeft", k.near_tl, k.far_tl, k.thick * 1.3, k.structure)
	k.beam("StrutRight", k.near_tr, k.far_tr, k.thick * 1.3, k.structure)
	k.beam("Lip", k.far_bl, k.far_br, k.thick * 0.8, k.structure)
	for corner in [k.far_tl, k.far_tr, k.far_bl, k.far_br]:
		k.bolt(corner + Vector3(0.0, 0.0, 0.03), k.thick * 1.7)


## The lion: a heavy, armoured cab. Solid plate walls and roof close in round a six-sided
## windscreen, a row of mane spikes hangs over it, gauges sit on the pillars and two throttle
## levers rise from the console's outer corners.
static func _lion(k: _Kit) -> void:
	var plate := k.dark.darkened(0.35)
	var plate_edge := k.dark.darkened(0.1)
	var d := k.depth
	var top: Array = k.frame["top"]
	var bottom: Array = k.frame["bottom"]
	var tx := float(top[0])
	var ty := float(top[1])
	var bx := float(bottom[0])
	var by := float(bottom[1])
	# The windscreen's corners, with the top two cut off at a slant.
	var cut := 0.16
	var w_tl_in := k.at(-tx + cut, ty, d)
	var w_tr_in := k.at(tx - cut, ty, d)
	var w_tl_down := k.at(-tx, ty - cut * 1.2, d)
	var w_tr_down := k.at(tx, ty - cut * 1.2, d)

	# Armour plate: the roof, the two walls and the chamfered corners, all round the windscreen.
	k.quad("Roof", [k.near_tl, k.near_tr, w_tr_in, w_tl_in], plate, 0)
	k.quad("WallLeft", [k.near_tl, w_tl_in, w_tl_down, k.far_bl, k.near_bl], plate, 0)
	k.quad("WallRight", [k.near_tr, k.near_br, k.far_br, w_tr_down, w_tr_in], plate, 0)
	# Heavy frame round the opening.
	k.beam("Header", w_tl_in, w_tr_in, k.thick * 1.5, plate_edge)
	k.beam("ChamferLeft", w_tl_in, w_tl_down, k.thick * 1.5, plate_edge)
	k.beam("ChamferRight", w_tr_in, w_tr_down, k.thick * 1.5, plate_edge)
	k.beam("PillarLeft", k.far_bl, w_tl_down, k.thick * 1.6, plate_edge)
	k.beam("PillarRight", k.far_br, w_tr_down, k.thick * 1.6, plate_edge)
	k.beam("Lip", k.far_bl, k.far_br, k.thick * 1.2, plate_edge)
	# Seams across the roof plating, like armour panels.
	for f in [0.35, 0.7]:
		k.beam("RoofSeam", k.near_tl.lerp(w_tl_in, f), k.near_tr.lerp(w_tr_in, f), k.thick * 0.45, plate_edge)
	# The mane: a fringe of spikes hanging from the header, in the mech's main colour.
	var spikes := 9
	for i in spikes:
		var f := (float(i) + 0.5) / spikes
		var root_l := w_tl_in.lerp(w_tr_in, f - 0.5 / spikes)
		var root_r := w_tl_in.lerp(w_tr_in, f + 0.5 / spikes)
		var tip := w_tl_in.lerp(w_tr_in, f) + Vector3(0.0, -0.05 - 0.025 * float(i % 2), 0.04)
		k.tri("ManeSpike", [root_l, root_r, tip], k.primary if i % 2 == 0 else k.primary.darkened(0.2), 3)
	# Gauges on the lower pillars, facing the pilot.
	for side in [-1.0, 1.0]:
		var foot := k.at(bx * side, by, d)
		var head := k.at(tx * side, ty - cut * 1.2, d)
		for f in [0.22, 0.42]:
			k.gauge(foot.lerp(head, f) + Vector3(-side * 0.02, 0.0, 0.05), k.thick * 2.6)
	# Twin throttle levers down at the console's outer corners, outside the readout bays.
	for side in [-1.0, 1.0]:
		var base := k.at(side * 0.92, -0.86, k.depth * 0.42)
		k.lever(base, base + Vector3(-side * 0.01, 0.07, -0.02), k.thick * 0.35, k.accent)
	for corner in [w_tl_in, w_tr_in, w_tl_down, w_tr_down, k.far_bl, k.far_br]:
		k.bolt(corner + Vector3(0.0, 0.0, 0.03), k.thick * 2.0)


## The velociraptor: a narrow, ribbed cab. Thin ribs arch over the roof like a rib cage, slats run
## down the walls like feathers, the sniper's periscope eyepiece hangs from the roof, joysticks sit
## either side and a lit strip runs along the console's far edge.
static func _raptor(k: _Kit) -> void:
	var hull := k.dark.darkened(0.45)
	var rib := k.dark.lightened(0.15)
	# Walls below the windscreen's waist, so the sides stay open above for looking round.
	var waist := 0.05
	var wl_far := k.far_bl.lerp(k.far_tl, waist)
	var wr_far := k.far_br.lerp(k.far_tr, waist)
	var wl_near := k.near_bl.lerp(k.near_tl, 0.38)
	var wr_near := k.near_br.lerp(k.near_tr, 0.38)
	k.quad("WallLeft", [k.near_bl, k.far_bl, wl_far, wl_near], hull, 0)
	k.quad("WallRight", [k.near_br, wr_near, wr_far, k.far_br], hull, 0)
	# Frame: slim pillars raked back, and a header.
	k.beam("Header", k.far_tl, k.far_tr, k.thick * 0.9, rib)
	k.beam("PillarLeft", k.far_bl, k.far_tl, k.thick, rib)
	k.beam("PillarRight", k.far_br, k.far_tr, k.thick, rib)
	k.beam("Lip", k.far_bl, k.far_br, k.thick * 0.7, rib)
	# The rib cage: arches over the roof from the near struts to the windscreen.
	for f in [0.0, 0.3, 0.55, 0.8]:
		var left := k.near_tl.lerp(k.far_tl, f)
		var right := k.near_tr.lerp(k.far_tr, f)
		var crown := (left + right) * 0.5 + Vector3(0.0, 0.08 + 0.1 * (1.0 - f), 0.0)
		k.beam("Rib", left, crown, k.thick * 0.7, rib)
		k.beam("Rib", crown, right, k.thick * 0.7, rib)
	k.beam("Spine", (k.near_tl + k.near_tr) * 0.5 + Vector3(0.0, 0.18, 0.0), (k.far_tl + k.far_tr) * 0.5 + Vector3(0.0, 0.08, 0.0), k.thick * 0.8, rib)
	k.beam("StrutLeft", k.near_tl, k.far_tl, k.thick, rib)
	k.beam("StrutRight", k.near_tr, k.far_tr, k.thick, rib)
	# Feather slats down each wall, in the mech's main colour.
	for side in [-1.0, 1.0]:
		var near_low := k.near_bl if side < 0.0 else k.near_br
		var near_high := wl_near if side < 0.0 else wr_near
		var far_low := k.far_bl if side < 0.0 else k.far_br
		var far_high := wl_far if side < 0.0 else wr_far
		for i in 5:
			var f := 0.15 + 0.17 * i
			var a := near_low.lerp(far_low, f).lerp(near_high.lerp(far_high, f), 0.25)
			var b := near_low.lerp(far_low, f + 0.12).lerp(near_high.lerp(far_high, f + 0.12), 0.85)
			k.beam("Slat", a, b, k.thick * 0.55, k.primary if i % 2 == 0 else k.primary.darkened(0.25))
	# The periscope eyepiece for the tail scope, hanging from the roof.
	var scope_at := k.at(-0.3, 0.9, k.depth * 0.55)
	k.beam("PeriscopeTube", scope_at + Vector3(0.0, 0.1, 0.0), scope_at, k.thick * 1.1, hull.lightened(0.1))
	k.gauge(scope_at + Vector3(0.0, -0.01, 0.03), k.thick * 1.8)
	# Joysticks either side, and a lit strip along the console's far edge.
	for side in [-1.0, 1.0]:
		var base := k.at(side * 0.9, -0.84, k.depth * 0.42)
		k.lever(base, base + Vector3(0.0, 0.07, 0.0), k.thick * 0.35, k.accent)
	k.beam("LightStrip", k.far_bl + Vector3(0.0, 0.012, 0.02), k.far_br + Vector3(0.0, 0.012, 0.02), k.thick * 0.3, k.accent.lightened(0.35), 4)


## The pterodactyl: a fighter's bubble canopy. Curved bows arch over the top instead of a header
## beam, rails run along the canopy's sides and a throttle sits on the left. The beak is fixed out ahead by the mech (its "nose").
static func _pterodactyl(k: _Kit) -> void:
	var frame := k.dark.lightened(0.3)
	var sill := k.dark.darkened(0.4)
	var bottom: Array = k.frame["bottom"]
	var bx := float(bottom[0])
	var by := float(bottom[1])
	# Canopy sills: low walls along each side up to the rails.
	var rail_near_l := k.near_bl.lerp(k.near_tl, 0.3)
	var rail_near_r := k.near_br.lerp(k.near_tr, 0.3)
	var rail_far_l := k.at(-bx - 0.05, by + 0.08, k.depth)
	var rail_far_r := k.at(bx + 0.05, by + 0.08, k.depth)
	k.quad("SillLeft", [k.near_bl, k.far_bl, rail_far_l, rail_near_l], sill, 0)
	k.quad("SillRight", [k.near_br, rail_near_r, rail_far_r, k.far_br], sill, 0)
	k.beam("RailLeft", rail_near_l, rail_far_l, k.thick * 1.1, frame)
	k.beam("RailRight", rail_near_r, rail_far_r, k.thick * 1.1, frame)
	# Canopy bows: the front one rises from the rails' far ends and arches high over the view;
	# the others, nearer the pilot, sweep off the sides of the screen.
	k.arc("BowFront", rail_far_l, rail_far_r, 0.96, k.depth, k.thick * 0.75, frame)
	k.arc("BowRear", k.at(-1.3, -0.2, NEAR * 1.6), k.at(1.3, -0.2, NEAR * 1.6), 1.12, NEAR * 1.6, k.thick * 0.7, frame)
	# A throttle on the left sill.
	var base := k.at(-0.9, -0.8, k.depth * 0.42)
	k.lever(base, base + Vector3(0.02, 0.07, -0.02), k.thick * 0.35, k.accent)
	for corner in [rail_far_l, rail_far_r]:
		k.bolt(corner + Vector3(0.0, 0.0, 0.03), k.thick * 1.8)


# -------------------------------------------------------------------------------------- building

## The shared numbers and the pieces cockpits are built from. Every piece goes straight under the
## interior's root, unshaded and drawn over the mech's own body.
class _Kit extends RefCounted:
	var root: Node3D
	var frame: Dictionary
	var depth: float
	var thick: float
	var primary: Color
	var accent: Color
	var dark: Color
	var structure: Color
	var console_color: Color
	var far_tl: Vector3
	var far_tr: Vector3
	var far_bl: Vector3
	var far_br: Vector3
	var near_tl: Vector3
	var near_tr: Vector3
	var near_bl: Vector3
	var near_br: Vector3

	func _init(parent: Node3D, frame_def: Dictionary, palette: Dictionary) -> void:
		root = parent
		frame = frame_def
		depth = float(frame["distance"])
		thick = float(frame.get("beam", 0.06))
		primary = Color.html(palette["primary"])
		accent = Color.html(palette["accent"])
		dark = Color.html(palette["dark"])
		structure = Color(0.5, 0.52, 0.56).lerp(dark, 0.12)
		console_color = accent.darkened(0.55)
		var top: Array = frame["top"]
		var bottom: Array = frame["bottom"]
		far_tl = at(-float(top[0]), float(top[1]), depth)
		far_tr = at(float(top[0]), float(top[1]), depth)
		far_bl = at(-float(bottom[0]), float(bottom[1]), depth)
		far_br = at(float(bottom[0]), float(bottom[1]), depth)
		near_tl = at(-1.0, 1.0, NEAR)
		near_tr = at(1.0, 1.0, NEAR)
		near_bl = at(-1.0, -1.0, NEAR)
		near_br = at(1.0, -1.0, NEAR)

	func at(nx: float, ny: float, d: float) -> Vector3:
		return CockpitInterior.screen_point(nx, ny, d)

	## A flat surface with any number of corners (in order round the edge).
	func quad(piece_name: String, corners: Array, color: Color, priority: int) -> MeshInstance3D:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(1, corners.size() - 1):
			tool.add_vertex(corners[0])
			tool.add_vertex(corners[i])
			tool.add_vertex(corners[i + 1])
		tool.generate_normals()
		var node := MeshInstance3D.new()
		node.name = piece_name
		node.mesh = tool.commit()
		node.material_override = _flat(color, priority)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
		return node

	func tri(piece_name: String, corners: Array, color: Color, priority: int) -> MeshInstance3D:
		return quad(piece_name, corners, color, priority)

	## A rectangle on the console between two fractions across it, just above its surface.
	func bay(bay_name: String, from: float, to: float) -> void:
		var lift := Vector3(0.0, 0.004, 0.0)
		var nearest_a := near_bl.lerp(near_br, from).lerp(far_bl.lerp(far_br, from), 0.05) + lift
		var nearest_b := near_bl.lerp(near_br, to).lerp(far_bl.lerp(far_br, to), 0.05) + lift
		var farthest_a := near_bl.lerp(near_br, from).lerp(far_bl.lerp(far_br, from), 0.8) + lift
		var farthest_b := near_bl.lerp(near_br, to).lerp(far_bl.lerp(far_br, to), 0.8) + lift
		quad(bay_name, [nearest_a, nearest_b, farthest_b, farthest_a], accent.darkened(0.75), 1)

	## A flat-coloured box stretched between two points.
	func beam(piece_name: String, from: Vector3, to: Vector3, thickness: float, color: Color, priority: int = 2) -> MeshInstance3D:
		var node := MeshInstance3D.new()
		node.name = piece_name
		var mesh := BoxMesh.new()
		var along := to - from
		mesh.size = Vector3(thickness, thickness, maxf(along.length(), 0.001))
		node.mesh = mesh
		node.material_override = _flat(color, priority)
		var dir := along.normalized()
		var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
		node.transform = Transform3D(Basis.looking_at(dir, up), (from + to) * 0.5)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
		return node

	## A curved bow of beams from `from` up over the top to `to`, peaking at screen height `peak`,
	## at a depth.
	func arc(piece_name: String, from: Vector3, to: Vector3, peak: float, d: float, thickness: float, color: Color) -> void:
		var steps := 10
		var top_y := at(0.0, peak, d).y
		var last := from
		for i in range(1, steps + 1):
			var f := float(i) / steps
			var p := from.lerp(to, f)
			# A half-ellipse: up from the ends, flat across the top.
			var rise := sin(f * PI)
			p.y = lerpf(from.y, to.y, f) + (top_y - lerpf(from.y, to.y, f)) * sqrt(rise)
			p.z = -d
			beam(piece_name, last, p, thickness, color)
			last = p

	func bolt(pos: Vector3, diameter: float) -> void:
		_round("Bolt", pos, diameter, diameter * 0.35, Color("#d3d6da"), 6, 5)

	## A round gauge: a dark dial in a pale bezel, with a needle.
	func gauge(pos: Vector3, diameter: float) -> void:
		_round("GaugeBezel", pos, diameter, diameter * 0.2, Color("#c9ccd0"), 12, 3)
		_round("GaugeDial", pos + Vector3(0.0, 0.0, 0.004), diameter * 0.8, diameter * 0.2, Color("#141619"), 12, 4)
		beam("GaugeNeedle", pos + Vector3(0.0, 0.0, 0.008), pos + Vector3(diameter * 0.25, diameter * 0.18, 0.008), diameter * 0.06, accent.lightened(0.3), 5)

	## A lever or joystick: a shaft and a knob.
	func lever(from: Vector3, to: Vector3, thickness: float, color: Color) -> void:
		beam("LeverShaft", from, to, thickness, Color("#3a3d42"), 3)
		var knob := MeshInstance3D.new()
		knob.name = "LeverKnob"
		var sphere := SphereMesh.new()
		sphere.radius = thickness * 0.9
		sphere.height = thickness * 1.8
		sphere.radial_segments = 8
		sphere.rings = 4
		knob.mesh = sphere
		knob.material_override = _flat(color, 4)
		knob.position = to
		knob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(knob)

	func _round(piece_name: String, pos: Vector3, diameter: float, height: float, color: Color, segments: int, priority: int) -> void:
		var node := MeshInstance3D.new()
		node.name = piece_name
		var mesh := CylinderMesh.new()
		mesh.top_radius = diameter * 0.5
		mesh.bottom_radius = diameter * 0.5
		mesh.height = height
		mesh.radial_segments = segments
		mesh.rings = 1
		node.mesh = mesh
		node.material_override = _flat(color, priority)
		node.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		node.position = pos
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)

	static func _flat(color: Color, priority: int = 0) -> StandardMaterial3D:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		# Unshaded, so the cockpit reads the same whatever the sun does: it is the pilot's own.
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		if color.a < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# Always drawn over the mech's own body, which would otherwise poke through. With no depth
		# test, `priority` decides what is drawn on top of what.
		material.no_depth_test = true
		material.render_priority = priority
		return material
