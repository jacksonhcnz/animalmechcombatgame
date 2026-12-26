extends SceneTree
## Works out the small detail pieces on each mech (bolts and rivet rows, vents, panel seams,
## small lights, hydraulic lines, joint hubs, tail collars, wing ribs) and writes them to a JSON
## file: {mech: {part: [pieces]}}. tools/mech_detail.py runs this and puts the pieces into
## data/mechs/*.json, marked "detail": true, replacing the last lot.
##
## Each piece is placed on the part's real surface: a ray is cast at the part's own shaped pieces
## (not its hitbox) and the piece is laid flat on what it hits, so nothing floats or sinks. Left
## and right parts get the same pieces, mirrored. Needs a screen (xvfb-run) to read the shapes.
##
##   xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy \
##     --script tools/mech_detail.gd -- OUT.json [mech ...]

var _tris: Array = []
var _box := AABB()
var _rng := RandomNumberGenerator.new()
var _out: Array = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() > 0 else "/tmp/mech_detail.json"
	var mechs: Array = args.slice(1) if args.size() > 1 else ["lion", "velociraptor", "pterodactyl"]
	var result := {}
	for mech_id: String in mechs:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mechs/%s.json" % mech_id))
		var parts := {}
		for part: Dictionary in data["parts"]:
			if not part.has("visual"):
				continue
			var base: Array = []
			for piece: Dictionary in part["visual"]:
				if not piece.get("detail", false):
					base.append(piece)
			_tris = _triangles(base)
			if _tris.is_empty():
				continue
			_box = _bounds()
			_out = []
			_rng.seed = hash(mech_id + _side_free(str(part["id"])))
			_dress(mech_id, part)
			if not _out.is_empty():
				parts[part["id"]] = _out
		result[mech_id] = parts
		var count := 0
		for k: String in parts:
			count += (parts[k] as Array).size()
		print("%s: %d detail pieces on %d parts" % [mech_id, count, parts.size()])
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(result))
	file.close()
	quit()


func _side_free(id: String) -> String:
	for suffix in ["_l", "_r", "_fl", "_fr", "_rl", "_rr"]:
		if id.ends_with(suffix):
			return id.substr(0, id.length() - suffix.length()) + ("_f" if suffix.begins_with("_f") else ("_r" if suffix.length() == 3 else ""))
	return id


## Which side of the mech a part is on: -1 left, 1 right, 0 middle.
func _side(part: Dictionary) -> float:
	var x := float(part["pos"][0])
	return signf(x) if absf(x) > 0.2 else 0.0


# --------------------------------------------------------------------------- recipes

func _dress(mech_id: String, part: Dictionary) -> void:
	var side := _side(part)
	var out := side if side != 0.0 else 1.0
	var sides: Array = [out] if side != 0.0 else [-1.0, 1.0]
	var size := _box.size
	match str(part["kind"]):
		"torso":
			for sx: float in sides:
				_rivet_row(Vector3(sx, 0, 0), 0.86, 0.1, 0.9, 0.42, 0.13)
				_rivet_row(Vector3(sx, 0, 0), 0.18, 0.12, 0.88, 0.42, 0.13)
				_vent(Vector3(sx, 0, 0), 0.3 if mech_id != "pterodactyl" else 0.55, 0.52, minf(size.z * 0.22, 0.9), minf(size.y * 0.22, 0.6))
				_seam(Vector3(sx, 0, 0), 0.62, 0.3, 0.72)
				_seam(Vector3(sx, 0, 0), 0.08 if mech_id == "lion" else 0.82, 0.3, 0.72)
				_light(Vector3(sx, 0, 0), 0.06, 0.7, "eye")
			_hatch(Vector3.UP, 0.5, 0.55, minf(size.x * 0.32, 0.8))
			_rivet_row(Vector3.UP, 0.12, 0.2, 0.8, 0.45, 0.12, true)
			_rivet_row(Vector3.UP, 0.88, 0.2, 0.8, 0.45, 0.12, true)
			_light(Vector3.BACK, 0.25, 0.7, "accent")
			_light(Vector3.BACK, 0.75, 0.7, "accent")
			# The back: a vent between the lights and bolts along the top.
			_vent(Vector3.BACK, 0.5, 0.45, minf(size.x * 0.3, 0.7), minf(size.y * 0.2, 0.45))
			_rivet_row(Vector3.BACK, 0.82, 0.2, 0.8, 0.4, 0.12, false, true)
			# The belly: two dark panels with bolts, and a pair of small lights (seen from below).
			for u in [0.32, 0.68]:
				_panel(Vector3.DOWN, u, 0.5, minf(size.z * 0.25, 1.0), minf(size.x * 0.4, 0.9))
			_light(Vector3.DOWN, 0.15, 0.35, "eye", true)
			_light(Vector3.DOWN, 0.15, 0.65, "eye", true)
		"head":
			for sx: float in sides:
				_rivet_row(Vector3(sx, 0, 0), 0.78, 0.35, 0.9, 0.3, 0.1)
				_lens(Vector3(sx, 0, 0), 0.72, 0.42, minf(size.y * 0.16, 0.26))
				_seam(Vector3(sx, 0, 0), 0.5, 0.25, 0.75)
			_vent(Vector3.UP, 0.5, 0.78, minf(size.x * 0.35, 0.6), minf(size.z * 0.12, 0.35), true)
			_rivet_row(Vector3.UP, 0.6, 0.25, 0.75, 0.3, 0.1, true)
			_bolt_at(Vector3.DOWN, 0.5, 0.3, 0.12)
			_bolt_at(Vector3.DOWN, 0.5, 0.7, 0.12)
		"leg", "limb", "arm":
			var long_axis := _long_axis()
			if long_axis == 1:
				# An upright limb: a hydraulic line up its back, bolts and a seam on its outer face.
				_hydraulic(Vector3.BACK, size.y * 0.62)
				for sx: float in sides:
					_bolt_at(Vector3(sx, 0, 0), 0.5, 0.86, 0.15)
					_bolt_at(Vector3(sx, 0, 0), 0.5, 0.14, 0.15)
					_bolt_at(Vector3(sx, 0, 0), 0.25, 0.86, 0.11)
					_bolt_at(Vector3(sx, 0, 0), 0.75, 0.86, 0.11)
					_seam_across(Vector3(sx, 0, 0), 0.5)
				# A coloured trim strip down the front edge.
				_strip(Vector3.FORWARD, 0.5, 0.25, 0.75, "accent")
			elif long_axis == 2 and size.y > 0.15:
				# A foot, paw or other part lying along the mech: bolts along its top, a toe seam.
				_rivet_row(Vector3.UP, 0.5, 0.2, 0.8, 0.35, 0.12, true)
				_seam_across(Vector3.UP, 0.3, true)
				for sx: float in sides:
					_bolt_at(Vector3(sx, 0, 0), 0.6, 0.5, 0.11)
		"joint":
			for sx: float in sides:
				_hub(Vector3(sx, 0, 0), minf(size.y, size.z) * 0.42)
			if side != 0.0:
				_hub(Vector3(-out, 0, 0), minf(size.y, size.z) * 0.3)
		"tail":
			# A collar only on a slim, round-ish segment (not a fanned tail or a tuft).
			if size.z > size.x * 1.5 and size.x > 0.3 and size.y > 0.2 and maxf(size.x, size.y) < minf(size.x, size.y) * 1.4:
				_collar(0.18, _girth(0.18))
				_rivet_row(Vector3.UP, 0.5, 0.35, 0.85, 0.32, 0.1, true)
		"wing":
			_ribs(out)
			_ribs(out, true)
			_wing_light(out)
			_rivet_row(Vector3.DOWN, 0.18, 0.15, 0.85, 0.35, 0.1, true)
		"pod", "mast", "gimbal":
			for sx: float in sides:
				_bolt_at(Vector3(sx, 0, 0), 0.25, 0.5, 0.12)
				_bolt_at(Vector3(sx, 0, 0), 0.75, 0.5, 0.12)


func _long_axis() -> int:
	var s := _box.size
	if s.y >= s.x and s.y >= s.z:
		return 1
	return 2 if s.z >= s.x else 0


# --------------------------------------------------------------------------- pieces

## A row of rivets on a face from u0 to u1 (along it), at height v, `pitch` metres apart.
## `along_x` runs the row across the mech instead of along it (for top faces).
func _rivet_row(face: Vector3, v: float, u0: float, u1: float, pitch: float, diameter: float, along_x := false, _front_back := false) -> void:
	var span := (_box.size.x if along_x or _axis_of(face) == 2 else _box.size.z) * (u1 - u0)
	var count := maxi(2, floori(span / pitch) + 1)
	for k in count:
		var u := lerpf(u0, u1, float(k) / float(count - 1))
		if along_x:
			_bolt_at(face, u, v, diameter, true)
		else:
			_bolt_at(face, u, v, diameter)


## A hex bolt head standing on the surface.
func _bolt_at(face: Vector3, u: float, v: float, diameter: float, swap := false) -> void:
	var hit := _sample(face, u, v, swap)
	if hit.is_empty():
		return
	_put("hex", [diameter, diameter * 0.4], hit, "metal", diameter * 0.15)


## A vent: a dark frame with black slats across it.
func _vent(face: Vector3, u: float, v: float, width: float, height: float, swap := false) -> void:
	var hit := _sample(face, u, v, swap)
	if hit.is_empty() or not _flat_enough(face, u, v, width, height, swap):
		return
	_put("box", [width, height, 0.05], hit, "dark", 0.01)
	var slats := maxi(3, floori(height / 0.12))
	for k in slats:
		var off := (float(k) + 0.5) / float(slats) - 0.5
		_put("box", [width * 0.86, height / float(slats) * 0.45, 0.08], hit, "black", 0.01, Vector2(0.0, off * height * 0.86))


## A hatch on top: a dark panel with a bolt at each corner.
func _hatch(face: Vector3, u: float, v: float, width: float) -> void:
	var hit := _sample(face, u, v, true)
	if hit.is_empty() or not _flat_enough(face, u, v, width, width, true):
		return
	_put("box", [width, width, 0.05], hit, "dark", 0.01)
	_put("box", [width * 0.7, 0.05, 0.07], hit, "black", 0.01, Vector2(0.0, width * 0.2))
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		_put("hex", [0.09, 0.05], hit, "metal", 0.01, corner * width * 0.4, true)


## A thin black seam up a face at u, from v0 to v1, where the surface there is flat enough.
func _seam(face: Vector3, u: float, v0: float, v1: float) -> void:
	var a := _sample(face, u, v0)
	var b := _sample(face, u, v1)
	if a.is_empty() or b.is_empty():
		return
	var axis := _axis_of(face)
	if absf(a["p"][axis] - b["p"][axis]) > 0.05 or (a["n"] as Vector3).dot(b["n"]) < 0.97:
		return
	var middle := {"p": (a["p"] + b["p"]) * 0.5, "n": ((a["n"] as Vector3) + (b["n"] as Vector3)).normalized()}
	_put("box", [0.035, (a["p"] as Vector3).distance_to(b["p"]), 0.03], middle, "black", 0.005)


## A seam across a face at height v (or along it, for a top face).
func _seam_across(face: Vector3, v: float, swap := false) -> void:
	var a := _sample(face, 0.2, v, swap)
	var b := _sample(face, 0.8, v, swap)
	if a.is_empty() or b.is_empty():
		return
	var axis := _axis_of(face)
	if absf(a["p"][axis] - b["p"][axis]) > 0.05:
		return
	var middle := {"p": (a["p"] + b["p"]) * 0.5, "n": ((a["n"] as Vector3) + (b["n"] as Vector3)).normalized()}
	_put("box", [(a["p"] as Vector3).distance_to(b["p"]), 0.035, 0.03], middle, "black", 0.005)


## A dark panel with a bolt at each corner (a belly plate).
func _panel(face: Vector3, u: float, v: float, length: float, width: float) -> void:
	var hit := _sample(face, u, v)
	if hit.is_empty() or not _flat_enough(face, u, v, length, width):
		return
	_put("box", [length, width, 0.05], hit, "dark", 0.01)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		_put("hex", [0.1, 0.05], hit, "metal", 0.01, Vector2(corner.x * length * 0.42, corner.y * width * 0.4))


## A coloured strip down a face at u, from v0 to v1, where it is flat enough.
func _strip(face: Vector3, u: float, v0: float, v1: float, tone: String) -> void:
	var a := _sample(face, u, v0)
	var b := _sample(face, u, v1)
	if a.is_empty() or b.is_empty():
		return
	var axis := _axis_of(face)
	if absf(a["p"][axis] - b["p"][axis]) > 0.06:
		return
	var middle := {"p": (a["p"] + b["p"]) * 0.5, "n": ((a["n"] as Vector3) + (b["n"] as Vector3)).normalized()}
	_put("box", [minf(_box.size.x * 0.35, 0.2), (a["p"] as Vector3).distance_to(b["p"]), 0.03], middle, tone, 0.005)


## A small running light.
func _light(face: Vector3, u: float, v: float, tone: String, swap := false) -> void:
	var hit := _sample(face, u, v, swap)
	if hit.is_empty():
		return
	_put("box", [0.16, 0.1, 0.06], hit, "black", 0.01)
	_put("box", [0.11, 0.06, 0.08], hit, tone, 0.01)


## A sensor lens: a black ring with a glowing middle.
func _lens(face: Vector3, u: float, v: float, diameter: float) -> void:
	var hit := _sample(face, u, v)
	if hit.is_empty():
		return
	_put("cylinder", [diameter, 0.07], hit, "black", 0.01)
	_put("cylinder", [diameter * 0.5, 0.1], hit, "eye", 0.01)


## A hydraulic line up a limb's back: a silver rod with black clamps at each end.
func _hydraulic(face: Vector3, length: float) -> void:
	var hit := _sample(face, 0.5, 0.5)
	if hit.is_empty():
		return
	var n: Vector3 = hit["n"]
	var at: Vector3 = hit["p"] + n * 0.06
	var radius := 0.035
	_out.append(_piece("cylinder", [radius * 2.0, length], at, Basis.IDENTITY, "metal"))
	for end in [-0.42, 0.42]:
		_out.append(_piece("box", [0.14, 0.07, 0.12], at + Vector3(0, length * float(end), 0) - n * 0.02, Basis.IDENTITY, "black"))


## A joint hub: a silver cap with a ring of bolts.
func _hub(face: Vector3, diameter: float) -> void:
	var hit := _sample(face, 0.5, 0.5)
	if hit.is_empty():
		return
	_put("cylinder", [diameter, 0.08], hit, "metal", 0.02)
	_put("cylinder", [diameter * 0.45, 0.12], hit, "black", 0.02)
	for k in 6:
		var a := TAU * float(k) / 6.0
		_put("hex", [diameter * 0.12, 0.1], hit, "black", 0.0, Vector2(cos(a), sin(a)) * diameter * 0.36)


## A black collar round a tail segment, near its front.
func _collar(at: float, across: float) -> void:
	var centre := _box.get_center()
	var z := lerpf(_box.position.z, _box.end.z, at)
	var basis := Basis(Vector3.RIGHT, PI * 0.5)
	_out.append(_piece("cylinder", [across * 0.98, 0.12], Vector3(centre.x, centre.y, z), basis, "black"))


## How thick a segment is across at a share `at` of its length: the widest of its outline there,
## found by casting rays in from both sides and from above and below.
func _girth(at: float) -> float:
	var left := _sample(Vector3.LEFT, at, 0.5)
	var right := _sample(Vector3.RIGHT, at, 0.5)
	var top := _sample(Vector3.UP, at, 0.5)
	var bottom := _sample(Vector3.DOWN, at, 0.5)
	if left.is_empty() or right.is_empty() or top.is_empty() or bottom.is_empty():
		return minf(_box.size.x, _box.size.y)
	return maxf(right["p"].x - left["p"].x, top["p"].y - bottom["p"].y) + 0.06


## Ribs along a wing's top, from root to tip.
func _ribs(out: float, below := false) -> void:
	var face := Vector3.DOWN if below else Vector3.UP
	for u in [0.3, 0.62]:
		var a := _sample(face, 0.15 if out > 0 else 0.85, u, true, true)
		var b := _sample(face, 0.85 if out > 0 else 0.15, u, true, true)
		if a.is_empty() or b.is_empty() or absf(a["p"].y - b["p"].y) > 0.12:
			continue
		var middle := {"p": (a["p"] + b["p"]) * 0.5, "n": face}
		var length := (a["p"] as Vector3).distance_to(b["p"])
		_put("box", [length, 0.06, 0.04], middle, "dark", 0.01, Vector2.ZERO, false, true)


## A light at a wing's outer edge.
func _wing_light(out: float) -> void:
	var hit := _sample(Vector3(out, 0, 0), 0.35, 0.5)
	if hit.is_empty():
		return
	_put("box", [0.22, 0.1, 0.12], hit, "eye", 0.02)


# --------------------------------------------------------------------------- surface

func _axis_of(face: Vector3) -> int:
	return 0 if face.x != 0.0 else (1 if face.y != 0.0 else 2)


## Casts a ray in at a face of the part's bounds, at (u, v) across the face, and returns the first
## surface it meets: {p, n}. On a side face (x) u runs along z and v up y; on the top or bottom (y)
## u runs along z and v along x, or with `swap` u along x and v along z; on the front or back (z)
## u runs along x and v up y. `deep` takes the hit nearest the far side (for thin wings).
func _sample(face: Vector3, u: float, v: float, swap := false, _deep := false) -> Dictionary:
	var lo := _box.position
	var hi := _box.end
	var origin: Vector3
	var axis := _axis_of(face)
	match axis:
		0:
			origin = Vector3(hi.x + 1.0 if face.x > 0 else lo.x - 1.0, lerpf(lo.y, hi.y, v), lerpf(lo.z, hi.z, u))
		1:
			if swap:
				origin = Vector3(lerpf(lo.x, hi.x, u), hi.y + 1.0 if face.y > 0 else lo.y - 1.0, lerpf(lo.z, hi.z, v))
			else:
				origin = Vector3(lerpf(lo.x, hi.x, v), hi.y + 1.0 if face.y > 0 else lo.y - 1.0, lerpf(lo.z, hi.z, u))
		_:
			origin = Vector3(lerpf(lo.x, hi.x, u), lerpf(lo.y, hi.y, v), hi.z + 1.0 if face.z > 0 else lo.z - 1.0)
	var dir := -face.normalized()
	var best := INF
	var found := {}
	for tri: Array in _tris:
		var hit: Variant = Geometry3D.ray_intersects_triangle(origin, dir, tri[0], tri[1], tri[2])
		if hit == null:
			continue
		var d := origin.distance_to(hit)
		if d < best:
			var n := (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized() as Vector3
			if n.dot(face) < 0.0:
				n = -n
			best = d
			found = {"p": hit, "n": n}
	# Only on a surface that faces out the way we looked, not an edge seen side-on.
	if found.is_empty() or (found["n"] as Vector3).dot(face.normalized()) < 0.75:
		return {}
	return found


## Whether a patch `width` by `height` round (u, v) is flat (all four corners within 4 cm).
func _flat_enough(face: Vector3, u: float, v: float, width: float, height: float, swap := false) -> bool:
	var axis := _axis_of(face)
	var size := _box.size
	var du := width * 0.5 / maxf(size.z if axis != 2 and not swap else size.x, 0.01)
	var dv := height * 0.5 / maxf(size.y if axis != 1 else (size.x if not swap else size.z), 0.01)
	var depth: Array[float] = []
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2.ZERO]:
		var hit := _sample(face, u + c.x * du, v + c.y * dv, swap)
		if hit.is_empty():
			return false
		depth.append(float(hit["p"][axis]))
	return depth.max() - depth.min() < 0.04


## Lays a piece flat on a surface hit: a box [across, up, depth] or a cylinder/hex [diameter, length]
## standing out along the surface's normal, sunk `embed` into it, moved by `offset` (across, up)
## along the surface. `flat_x` turns "across" to run along x (for top faces).
func _put(shape: String, size: Array, hit: Dictionary, tone: String, embed: float, offset := Vector2.ZERO, flat_x := false, span_x := false) -> void:
	var n: Vector3 = hit["n"]
	# A frame on the surface: across, up and out.
	var up := Vector3.UP if absf(n.y) < 0.9 else Vector3.FORWARD
	if span_x and absf(n.y) >= 0.9:
		up = Vector3.FORWARD
	var across := up.cross(n).normalized()
	up = n.cross(across).normalized()
	if flat_x:
		var swap := across
		across = up
		up = swap
	var depth := float(size[1]) if shape != "box" else float(size[2])
	var at: Vector3 = hit["p"] + n * (depth * 0.5 - embed) + across * offset.x + up * offset.y
	var basis: Basis
	if shape == "box":
		basis = Basis(across, up, n)
	else:
		# Cylinders run along their own y: point it out of the surface.
		basis = Basis(across, n, -up)
	if basis.determinant() < 0.0:
		basis.x = -basis.x
	_out.append(_piece(shape, size, at, basis, tone))


func _piece(shape: String, size: Array, at: Vector3, basis: Basis, tone: String) -> Dictionary:
	var euler := basis.orthonormalized().get_euler()
	var piece := {
		"shape": shape, "pos": [snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)],
		"tone": tone, "detail": true,
	}
	var dims: Array = []
	for value in size:
		dims.append(snappedf(float(value), 0.001))
	if shape == "box":
		piece["size"] = dims
	else:
		piece["size"] = [dims[0], dims[1], dims[0]]
	var rot := Vector3(rad_to_deg(euler.x), rad_to_deg(euler.y), rad_to_deg(euler.z))
	if not rot.is_zero_approx():
		piece["rot_deg"] = [snappedf(rot.x, 0.01), snappedf(rot.y, 0.01), snappedf(rot.z, 0.01)]
	return piece


# --------------------------------------------------------------------------- the part's shape

## Every triangle of a part's shaped pieces, in the part's own frame (as Mech draws them).
func _triangles(pieces: Array) -> Array:
	var tris: Array = []
	for piece: Dictionary in pieces:
		var size := _v3(piece["size"]) if piece.has("size") else Vector3.ONE
		var mesh: Mesh
		match piece.get("shape", "box"):
			"plate":
				mesh = Mech._plate_mesh(piece["points"], float(piece["thickness"]), float(piece.get("round", 0.0)), piece.get("holes", []))
			"sphere":
				var sphere := SphereMesh.new()
				sphere.radius = size.x * 0.5
				sphere.height = size.x
				sphere.radial_segments = 16
				sphere.rings = 8
				mesh = sphere
			"cylinder", "hex":
				var cylinder := CylinderMesh.new()
				cylinder.top_radius = size.x * 0.5
				cylinder.bottom_radius = size.x * 0.5
				cylinder.height = size.y
				cylinder.radial_segments = 6 if piece["shape"] == "hex" else 16
				cylinder.rings = 1
				mesh = cylinder
			_:
				var box := BoxMesh.new()
				box.size = size
				mesh = box
		var rot := _v3(piece.get("rot_deg", [0.0, 0.0, 0.0]))
		var place := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z))), _v3(piece.get("pos", [0.0, 0.0, 0.0])))
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		Mech._append_triangles(mesh, place, vertices, normals)
		for k in range(0, vertices.size(), 3):
			tris.append([vertices[k], vertices[k + 1], vertices[k + 2]])
	return tris


func _bounds() -> AABB:
	var box := AABB(_tris[0][0], Vector3.ZERO)
	for tri: Array in _tris:
		for p: Vector3 in tri:
			box = box.expand(p)
	return box


func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
