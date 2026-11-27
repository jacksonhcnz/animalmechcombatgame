class_name Water
extends RefCounted
## Water on a terrain map, drawn only (it is not solid and does not slow anything): the rivers
## running along their channels, a waterfall pouring over the cliff ("waterfall": {"x"}), the
## pool at its foot ("pool": {"at", "radius", "level"}), mist where it lands and the roar of it.

const WATER_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;
uniform vec4 deep : source_color = vec4(0.16, 0.42, 0.56, 0.86);
uniform vec4 foam : source_color = vec4(0.82, 0.93, 0.97, 0.95);
uniform float speed = 0.6;
uniform float streaks = 6.0;
uniform float churn = 0.0;
varying vec2 flow_uv;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
void vertex() { flow_uv = UV; }
void fragment() {
	// The pattern slides toward larger v (downstream: v grows along the flow, and down a waterfall).
	vec2 uv = flow_uv;
	uv.y -= TIME * speed;
	float n = noise(vec2(uv.x * streaks, uv.y * 2.0)) * 0.6 + noise(vec2(uv.x * streaks * 2.7, uv.y * 5.0)) * 0.4;
	float white = smoothstep(0.55 - churn * 0.35, 0.95, n);
	vec4 colour = mix(deep, foam, clamp(white + churn * 0.25, 0.0, 1.0));
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
	ROUGHNESS = 0.15;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
"""

## The water's surface sits this far above the bottom of a river's channel.
const RIVER_FILL := 0.55


static func _material(speed: float, streaks: float, churn: float) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = WATER_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("speed", speed)
	material.set_shader_parameter("streaks", streaks)
	material.set_shader_parameter("churn", churn)
	return material


## Builds all the water of a map under `parent`. `lip_z` gives the cliff's lip at an x; on a map
## whose land carries on flat beyond its sides, `inside` gives how far in from them a point is
## (1 well inside, 0 at a side or beyond) and `beyond_height` the height of the land out there.
static func build(parent: Node3D, grid: Canyon.Grid, map_def: Dictionary, lip_z: Callable, inside: Callable = Callable(), beyond_height: Callable = Callable()) -> void:
	var holder := Node3D.new()
	holder.name = "Water"
	parent.add_child(holder)
	var fall: Dictionary = map_def.get("waterfall", {})
	var fall_x := float(fall.get("x", 0.0))
	for river: Dictionary in map_def.get("rivers", []):
		_river(holder, grid, river, fall, lip_z, inside, beyond_height)
	var pool: Dictionary = map_def.get("pool", {})
	if not pool.is_empty():
		var disc := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = float(pool["radius"])
		cylinder.bottom_radius = float(pool["radius"])
		cylinder.height = 0.1
		cylinder.radial_segments = 40
		disc.mesh = cylinder
		disc.material_override = _material(0.08, 3.0, 0.15)
		disc.position = Vector3(float(pool["at"][0]), float(pool["level"]), float(pool["at"][1]))
		disc.name = "Pool"
		holder.add_child(disc)
	if not fall.is_empty():
		_waterfall(holder, grid, map_def, fall_x, lip_z)


## A river's water: a strip down the middle of its channel at the water's level, stopping at the
## cliff's lip where the waterfall takes over.
static func _river(holder: Node3D, grid: Canyon.Grid, river: Dictionary, fall: Dictionary, lip_z: Callable, inside: Callable, beyond_height: Callable) -> void:
	var points: Array[Vector2] = []
	for point: Array in river["points"]:
		points.append(Vector2(float(point[0]), float(point[1])))
	var half := float(river["width"]) * 0.36
	var depth := float(river["depth"])
	var step := 6.0
	var centre: Array[Vector2] = []
	for k in points.size() - 1:
		var a := points[k]
		var b := points[k + 1]
		var count := maxi(1, int(a.distance_to(b) / step))
		for n in count:
			centre.append(a.lerp(b, float(n) / float(count)))
	centre.append(points[-1])
	var positions := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var travelled := 0.0
	for k in centre.size():
		var c := centre[k]
		# A river that runs over the cliff stops at the lip.
		if not fall.is_empty() and absf(c.x - float(fall.get("x", 0.0))) < 40.0 and c.y > lip_z.call(c.x) - 1.0 and k > 0 and centre[k - 1].y <= lip_z.call(c.x) - 1.0:
			break
		var dir := (centre[mini(k + 1, centre.size() - 1)] - centre[maxi(k - 1, 0)]).normalized()
		var side := Vector2(-dir.y, dir.x)
		var level := grid.height_at(c.x, c.y) + depth * RIVER_FILL
		# Toward the sides of a map whose land carries on beyond them, the channel fades out and the
		# river runs on across the flat land outside.
		if inside.is_valid():
			var fade: float = inside.call(c)
			var ground: float = grid.height_at(c.x, c.y) if fade > 0.0 else float(beyond_height.call(c))
			level = ground + depth * RIVER_FILL * fade + 0.3 * (1.0 - fade)
		if k > 0:
			travelled += c.distance_to(centre[k - 1])
		for s: float in [-1.0, 1.0]:
			var p: Vector2 = c + side * half * s
			positions.append(Vector3(p.x, level, p.y))
			uvs.append(Vector2(0.5 + 0.5 * s, travelled / 30.0))
		if k > 0:
			var base := positions.size() - 4
			indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
	if positions.size() < 4:
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var normals := PackedVector3Array()
	normals.resize(positions.size())
	normals.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var strip := MeshInstance3D.new()
	strip.name = "River"
	strip.mesh = mesh
	strip.material_override = _material(0.35, 4.0, 0.05)
	holder.add_child(strip)


## The waterfall: a curtain of falling water from the lip to the pool, mist where it lands, and
## the roar of it.
static func _waterfall(holder: Node3D, grid: Canyon.Grid, map_def: Dictionary, x: float, lip_z: Callable) -> void:
	var fall: Dictionary = map_def["waterfall"]
	var width := float(fall.get("width", 22.0))
	var top_z: float = lip_z.call(x)
	var river_depth := 3.0
	for river: Dictionary in map_def.get("rivers", []):
		river_depth = float(river["depth"])
		break
	var top_y := grid.height_at(x, top_z - 6.0) + river_depth * RIVER_FILL
	var pool: Dictionary = map_def.get("pool", {})
	var bottom_y := float(pool.get("level", 0.0))
	var bottom_z := top_z + float(fall.get("reach", 22.0))
	var positions := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var rows := 24
	for r in rows + 1:
		var f := float(r) / float(rows)
		# It leaves the lip moving forward and drops away in a curve, spreading as it falls.
		var y := lerpf(top_y, bottom_y, f)
		var z := top_z + (bottom_z - top_z) * sqrt(f) + 1.0
		var half := width * 0.5 * (1.0 + 0.35 * f)
		for s: float in [-1.0, 1.0]:
			positions.append(Vector3(x + half * s, y, z))
			uvs.append(Vector2(0.5 + 0.5 * s, f * 3.0))
			normals.append(Vector3(0.0, 0.2, 1.0).normalized())
		if r > 0:
			var base := positions.size() - 4
			indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var curtain := MeshInstance3D.new()
	curtain.name = "Waterfall"
	curtain.mesh = mesh
	curtain.material_override = _material(1.6, 9.0, 0.55)
	holder.add_child(curtain)
	# Spray and mist rising where it lands.
	var mist := CPUParticles3D.new()
	mist.name = "Mist"
	mist.amount = 70
	mist.lifetime = 3.5
	mist.preprocess = 3.5
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist.emission_box_extents = Vector3(width * 0.6, 2.0, 5.0)
	mist.direction = Vector3(0.0, 1.0, 0.4)
	mist.spread = 40.0
	mist.initial_velocity_min = 3.0
	mist.initial_velocity_max = 9.0
	mist.gravity = Vector3(0.0, -1.2, 0.0)
	mist.scale_amount_min = 4.0
	mist.scale_amount_max = 9.0
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 2.0
	puff.radial_segments = 8
	puff.rings = 4
	var puff_material := StandardMaterial3D.new()
	puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_material.albedo_color = Color(0.93, 0.97, 1.0, 0.22)
	puff.material = puff_material
	mist.mesh = puff
	var ramp := Curve.new()
	ramp.add_point(Vector2(0.0, 0.4))
	ramp.add_point(Vector2(0.5, 1.0))
	ramp.add_point(Vector2(1.0, 0.0))
	mist.scale_amount_curve = ramp
	mist.position = Vector3(x, bottom_y + 1.0, bottom_z + 2.0)
	holder.add_child(mist)
	if not DisplayServer.get_name() == "headless":
		var roar := AudioStreamPlayer3D.new()
		roar.name = "Roar"
		var clip := Sfx.stream("waterfall")
		if clip is AudioStreamOggVorbis:
			(clip as AudioStreamOggVorbis).loop = true
		roar.stream = clip
		roar.bus = "Effects"
		roar.unit_size = 45.0
		roar.max_distance = 700.0
		roar.volume_db = 2.0
		roar.autoplay = clip != null
		roar.position = Vector3(x, bottom_y + 10.0, bottom_z)
		holder.add_child(roar)
