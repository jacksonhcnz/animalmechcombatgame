class_name Surface
extends RefCounted
## The realistic look: materials that add detail on top of the flat colours the maps and mechs are
## built with, and the light they are seen in.
##
## Nothing here needs image files. Detail comes from one tiling noise texture, made when the game
## starts, read in world space from three sides (so rock is streaked across a cliff face and grass
## is mottled across the ground), and from bumps worked out per pixel from the same noise, so no
## mesh needs tangents. All of it runs in both renderers (Forward+ on desktop, Compatibility in a
## browser); the costlier light (soft shadowing in corners, haze you can see light through) is
## desktop only and follows the graphics quality.

## Kinds of surface, as the ground shader's `kind`: natural ground (grass, sand and rock by slope),
## built things (concrete, steel, painted blocks), and bark and leaves (the boundary trees).
const GROUND := 0
const BUILT := 1
const PLANT := 2

static var _noise: ImageTexture
static var _shader: Shader
static var _materials: Dictionary = {}


## Whether to use the detailed materials: not on a dedicated server (nothing is drawn there).
static func enabled() -> bool:
	return DisplayServer.get_name() != "headless" or Decor.force


## Whether the desktop renderer is in use (it can draw the costlier light).
static func desktop_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


## A tiling cloud of noise, 0 to 1, shared by every detailed material.
static func noise() -> ImageTexture:
	if _noise == null:
		var source := FastNoiseLite.new()
		source.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		source.frequency = 0.012
		source.fractal_type = FastNoiseLite.FRACTAL_FBM
		source.fractal_octaves = 5
		source.fractal_gain = 0.55
		source.seed = 7
		# Made here and now, not in the background as a NoiseTexture2D is, so the first frames
		# already have it.
		var image := source.get_seamless_image(512, 512, false, false, 0.1, true)
		image.convert(Image.FORMAT_RGBA8)
		image.generate_mipmaps()
		_noise = ImageTexture.create_from_image(image)
	return _noise


## The material for map geometry coloured by its vertices, of a `kind` (GROUND, BUILT or PLANT).
## Where the detailed look is off, a plain vertex-colour material as before.
static func material(kind: int, two_sided := false) -> Material:
	var key := "%d_%s_%s" % [kind, two_sided, enabled()]
	if _materials.has(key):
		return _materials[key]
	var made: Material
	if enabled():
		var shaded := ShaderMaterial.new()
		if kind == BUILT:
			if _built_shader == null:
				_built_shader = Shader.new()
				_built_shader.code = _code(BUILT, false)
			shaded.shader = _built_shader
		else:
			shaded.shader = _ground_shader(two_sided)
		shaded.set_shader_parameter("detail", noise())
		shaded.set_shader_parameter("kind", kind)
		_set_photos(shaded)
		made = shaded
	else:
		var plain := StandardMaterial3D.new()
		plain.vertex_color_use_as_albedo = true
		plain.roughness = 1.0
		if two_sided:
			plain.cull_mode = BaseMaterial3D.CULL_DISABLED
		made = plain
	_materials[key] = made
	return made


static var _two_sided_shader: Shader


static func _ground_shader(two_sided: bool) -> Shader:
	if two_sided and _two_sided_shader != null:
		return _two_sided_shader
	if not two_sided and _shader != null:
		return _shader
	var shader := Shader.new()
	shader.code = _code(GROUND, two_sided)
	if two_sided:
		_two_sided_shader = shader
	else:
		_shader = shader
	return shader


static var _built_shader: Shader


## The shader code for a kind of surface: natural ground (and plants) read the grass, sand and
## rock photos; built things read only the concrete. Each takes no more textures than it needs,
## as a browser's renderer has few to spare.
static func _code(kind: int, two_sided: bool) -> String:
	var code := GROUND_CODE.replace("CULL_MODE", "cull_disabled" if two_sided else "cull_back")
	return code.replace("PHOTO_SAMPLERS", "#define BUILT\n" if kind == BUILT else "#define GROUND\n")


## Shared helpers for the shaders: noise read from three sides by world position, and a bump from
## a height worked out per pixel (no tangents needed).
const COMMON := """
uniform sampler2D detail : hint_default_white, filter_linear_mipmap, repeat_enable;

float tri_noise(vec3 p, vec3 w) {
	return texture(detail, p.zy).r * w.x + texture(detail, p.xz).r * w.y + texture(detail, p.xy).r * w.z;
}

vec3 blend_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / max(dot(w, vec3(1.0)), 0.0001);
}

// Tilts the view-space normal by the slope of `h` across the screen (bump mapping from screen
// derivatives), `amount` deep.
vec3 bumped(vec3 view_pos, vec3 normal, float h, float amount) {
	vec3 dpdx = dFdx(view_pos);
	vec3 dpdy = dFdy(view_pos);
	vec3 r1 = cross(dpdy, normal);
	vec3 r2 = cross(normal, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	return normalize(abs(det) * normal - amount * grad);
}
"""


const GROUND_CODE := """shader_type spatial;
render_mode CULL_MODE;
uniform int kind = 0;
PHOTO_SAMPLERS// Each texture's average colour: the texture is divided by it and multiplied by the map's own
// colour, so a map keeps its palette and the photo gives it grain.
// (in linear light, and as stored, for a renderer that reads textures without converting them).
uniform vec3 grass_mean_linear = vec3(0.5);
uniform vec3 sand_mean_linear = vec3(0.5);
uniform vec3 rock_mean_linear = vec3(0.5);
uniform vec3 built_mean_linear = vec3(0.5);
uniform vec3 grass_mean_stored = vec3(0.5);
uniform vec3 sand_mean_stored = vec3(0.5);
uniform vec3 rock_mean_stored = vec3(0.5);
uniform vec3 built_mean_stored = vec3(0.5);
// The photos as layers of two arrays (colour and bumps): 0 grass, 1 sand, 2 rock, 3 concrete.
// One array each, not a texture each, as a browser's renderer has few texture slots to spare.
uniform sampler2DArray photos : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray photo_normals : filter_linear_mipmap, repeat_enable;
""" + COMMON + """
// A photo laid on the ground from above, at two sizes blended so its repeats do not show.
vec3 top_color(float layer, vec3 p, float scale) {
	return mix(texture(photos, vec3(p.xz * scale, layer)).rgb, texture(photos, vec3(p.zx * (scale * 0.37) + 0.31, layer)).rgb, 0.45);
}

// A normal map laid from above, turned into a world-space normal on surface normal `n`.
vec3 top_normal(float layer, vec3 p, float scale, vec3 n, float depth) {
	vec3 t = texture(photo_normals, vec3(p.xz * scale, layer)).xyz * 2.0 - 1.0;
	t.xy *= depth;
	return normalize(vec3(t.x + n.x, abs(t.z) * n.y, -t.y + n.z));
}

vec3 tri_color(float layer, vec3 p, vec3 w, float scale) {
	return texture(photos, vec3(p.zy * scale, layer)).rgb * w.x + texture(photos, vec3(p.xz * scale, layer)).rgb * w.y + texture(photos, vec3(p.xy * scale, layer)).rgb * w.z;
}

// A normal map laid from three sides (whiteout blend), as a world-space normal.
vec3 tri_normal(float layer, vec3 p, vec3 n, vec3 w, float scale, float depth) {
	vec3 tx = texture(photo_normals, vec3(p.zy * scale, layer)).xyz * 2.0 - 1.0;
	vec3 ty = texture(photo_normals, vec3(p.xz * scale, layer)).xyz * 2.0 - 1.0;
	vec3 tz = texture(photo_normals, vec3(p.xy * scale, layer)).xyz * 2.0 - 1.0;
	tx.xy *= depth; ty.xy *= depth; tz.xy *= depth;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
}

void fragment() {
	vec3 grass_mean = OUTPUT_IS_SRGB ? grass_mean_stored : grass_mean_linear;
	vec3 sand_mean = OUTPUT_IS_SRGB ? sand_mean_stored : sand_mean_linear;
	vec3 rock_mean = OUTPUT_IS_SRGB ? rock_mean_stored : rock_mean_linear;
	vec3 built_mean = OUTPUT_IS_SRGB ? built_mean_stored : built_mean_linear;
	// World position and normal, from the view.
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 w = blend_weights(n);
	vec3 base = COLOR.rgb;
	float fine = tri_noise(world_pos * 0.31, w);
	float mid = tri_noise(world_pos * 0.055, w);
	float large = tri_noise(world_pos * 0.0071, w);
	float dist = length(VERTEX);
	float near = 1.0 - smoothstep(30.0, 220.0, dist);
	vec3 col;
	vec3 wn = n;
	float h = 0.0;
	float rough;
#ifdef BUILT
	if (kind == 1) {
		// Built: concrete, with blotches and rain streaks down the sides.
		float streak = texture(detail, vec2((world_pos.x + world_pos.z) * 0.35, world_pos.y * 0.015)).r;
		// Two sizes of the photo blended, so its stains do not repeat in rows along a wall.
		vec3 photo = mix(tri_color(3.0, world_pos, w, 0.22), tri_color(3.0, world_pos.zyx + 17.0, w, 0.083), 0.5) / built_mean;
		col = base * mix(vec3(1.0), photo, 0.6) * (0.93 + 0.14 * mid);
		col *= mix(1.0, 0.82 + 0.18 * smoothstep(0.25, 0.75, streak), (1.0 - abs(n.y)) * 0.8);
		wn = tri_normal(3.0, world_pos, n, w, 0.22, 0.8);
		rough = 0.72 + 0.2 * mid;
	} else
#endif
	if (kind == 2) {
		// Bark and needles: grain and clumps.
		col = base * (0.7 + 0.55 * fine);
		h = fine;
		rough = 0.9;
	} else {
#ifdef GROUND
		// Natural ground: rock on steep faces, cracked and layered; grass or sand elsewhere,
		// with drier patches over wide areas.
		float rock = 1.0 - smoothstep(0.6, 0.82, n.y);
		float green = smoothstep(0.0, 0.12, base.g - max(base.r, base.b));
		vec3 soil_photo = vec3(1.0);
		vec3 soil_n = n;
		if (green > 0.01) {
			soil_photo = top_color(0.0, world_pos, 0.33) / grass_mean;
			soil_n = top_normal(0.0, world_pos, 0.33, n, 1.0);
		}
		if (green < 0.99) {
			vec3 sp = top_color(1.0, world_pos, 0.25) / sand_mean;
			vec3 sn = top_normal(1.0, world_pos, 0.25, n, 1.0);
			soil_photo = mix(sp, soil_photo, green);
			soil_n = normalize(mix(sn, soil_n, green));
		}
		// Bring out the photo's light and dark (its fine detail is soft once it is mipmapped).
		soil_photo = max(vec3(0.0), vec3(1.0) + (soil_photo - vec3(1.0)) * 1.7);
		vec3 dry = base * vec3(1.18, 1.05, 0.72);
		vec3 soil = mix(base, mix(base, dry, 0.55), smoothstep(0.5, 0.78, large) * green);
		soil *= mix(vec3(1.0), soil_photo, 0.9) * (0.86 + 0.28 * mid);
		vec3 stone = base;
		vec3 stone_n = n;
		if (rock > 0.01) {
			float layers = tri_noise(vec3(world_pos.x * 0.04, world_pos.y * 0.55, world_pos.z * 0.04), w);
			vec3 photo = tri_color(2.0, world_pos, w, 0.16) / rock_mean;
			stone = base * mix(vec3(1.0), photo, 0.9) * (0.75 + 0.45 * layers);
			stone_n = tri_normal(2.0, world_pos, n, w, 0.16, 1.2);
		}
		col = mix(soil, stone, rock);
		wn = normalize(mix(soil_n, stone_n, rock));
		rough = mix(0.96, 0.84, rock);
#else
		col = base;
		rough = 0.9;
#endif
	}
	// Close by the photo's bumps show; far off they fade, and the noise's bumps fade too.
	wn = normalize(mix(n, wn, 0.35 + 0.65 * near));
	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	vec3 view_n = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	NORMAL = h > 0.0 ? bumped(VERTEX, view_n, h, 0.35 * near) : view_n;
}
"""


## The photo textures (Poly Haven, CC0) for each kind of surface, as {uniform: path}.
const PHOTOS := {
	"grass": "res://assets/textures/leafy_grass/leafy_grass",
	"sand": "res://assets/textures/coast_sand_01/coast_sand_01",
	"rock": "res://assets/textures/rock_face_03/rock_face_03",
	"built": "res://assets/textures/concrete_wall_003/concrete_wall_003",
}
static var _photo_cache: Dictionary = {}


static var _photo_arrays: Array = []


## Sets the photo arrays and each photo's average colour on a ground material.
static func _set_photos(shaded: ShaderMaterial) -> void:
	if _photo_arrays.is_empty():
		var colors: Array[Image] = []
		var bumps: Array[Image] = []
		var means := {}
		for key: String in ["grass", "sand", "rock", "built"]:
			var albedo: Texture2D = load(str(PHOTOS[key]) + "_diff_1k.jpg")
			var normal: Texture2D = load(str(PHOTOS[key]) + "_nor_gl_1k.jpg")
			means[key] = _mean(albedo)
			colors.append(_layer(albedo))
			bumps.append(_layer(normal))
		var color_array := Texture2DArray.new()
		color_array.create_from_images(colors)
		var bump_array := Texture2DArray.new()
		bump_array.create_from_images(bumps)
		_photo_arrays = [color_array, bump_array, means]
	shaded.set_shader_parameter("photos", _photo_arrays[0])
	shaded.set_shader_parameter("photo_normals", _photo_arrays[1])
	for key: String in (_photo_arrays[2] as Dictionary):
		shaded.set_shader_parameter(key + "_mean_linear", _photo_arrays[2][key][0])
		shaded.set_shader_parameter(key + "_mean_stored", _photo_arrays[2][key][1])


## A photo as one layer of an array: plain 8-bit colour, 1024 square, with mipmaps.
static func _layer(texture: Texture2D) -> Image:
	var image := texture.get_image()
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	if image.get_width() != 1024 or image.get_height() != 1024:
		image.resize(1024, 1024)
	image.generate_mipmaps()
	return image


## A texture's average colour: [in linear light, as stored].
static func _mean(texture: Texture2D) -> Array[Vector3]:
	var image := texture.get_image()
	if image == null:
		return [Vector3(0.5, 0.5, 0.5), Vector3(0.5, 0.5, 0.5)]
	if image.is_compressed():
		image.decompress()
	var linear := Vector3.ZERO
	var stored := Vector3.ZERO
	var steps := 24
	for y in steps:
		for x in steps:
			var c := image.get_pixel(int((x + 0.5) * image.get_width() / steps), int((y + 0.5) * image.get_height() / steps))
			var l := c.srgb_to_linear()
			linear += Vector3(l.r, l.g, l.b)
			stored += Vector3(c.r, c.g, c.b)
	var n := float(steps * steps)
	return [linear / n, stored / n]


## Dresses an Environment and its sun for the realistic look: film-like exposure, ambient light
## and reflections from the sky, a little bloom, and on desktop soft shadowing in corners and
## light haze, both following the graphics quality ("low", "medium" or "high").
static func dress_environment(environment: Environment, sun: DirectionalLight3D, quality: String) -> void:
	if not enabled():
		return
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.0
	environment.tonemap_white = 6.0
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_sky_contribution = 0.85
	environment.ambient_light_energy = 0.8
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.1
	environment.adjustment_saturation = 1.22
	environment.glow_enabled = quality != "low"
	environment.glow_intensity = 0.45
	environment.glow_strength = 0.9
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.1
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	if desktop_renderer() and quality != "low":
		environment.ssao_enabled = true
		environment.ssao_radius = 1.6
		environment.ssao_intensity = 1.6
		environment.ssao_power = 1.4
		environment.ssao_detail = 0.6
		environment.ssao_light_affect = 0.15
		if quality == "high":
			environment.ssil_enabled = true
			environment.ssil_radius = 4.0
			environment.ssil_intensity = 0.8
			environment.volumetric_fog_enabled = true
			environment.volumetric_fog_density = 0.0016
			environment.volumetric_fog_albedo = Color("#dfe8ee")
			environment.volumetric_fog_anisotropy = 0.6
			environment.volumetric_fog_length = 160.0
			environment.volumetric_fog_ambient_inject = 0.25
			environment.volumetric_fog_sky_affect = 0.0
	# Warm, strong sunlight, which the exposure brings back down: brighter highlights and
	# deeper shade than before.
	sun.light_color = Color("#fff1dc")
	sun.light_energy = 1.55
	sun.light_angular_distance = 0.6
	sun.shadow_blur = 1.2
	sun.light_volumetric_fog_energy = 1.4


## Moves the mechs' paint shader towards painted metal: see Mech._pieces_shader.
const PAINT_CODE := """
	// Painted armour and bare metal: alpha 1 is paint, 0.5 bare metal, 0 a glowing light. Paint
	// is scuffed, a little dirtier low down and lightly bumped; bare metal is bright and smooth.
	vec3 p = model_pos;
	vec3 w = blend_weights(model_normal);
	float fine = tri_noise(p * 0.45, w);
	float mid = tri_noise(p * 0.12, w);
	float metal = 1.0 - smoothstep(0.4, 0.6, abs(paint - 0.5) * 2.0);
	float worn = smoothstep(0.82, 0.9, tri_noise(p * 0.7, w)) * (1.0 - metal);
	float grime = (1.0 - smoothstep(-0.2, 1.4, world_y)) * 0.25 + (1.0 - mid) * 0.06;
	vec3 col = color * (0.97 + 0.05 * fine) * (0.95 + 0.1 * mid);
	col = mix(col, vec3(0.42, 0.42, 0.42), worn * 0.7);
	col *= 1.0 - grime * (1.0 - metal);
	ALBEDO = col;
	METALLIC = mix(0.15, 0.85, max(metal, worn));
	ROUGHNESS = mix(0.42 + 0.3 * mid, 0.3 + 0.15 * fine, max(metal, worn));
	SPECULAR = 0.5;
	NORMAL = bumped(VERTEX, NORMAL, worn, 0.015);
"""
