class_name CountermeasureEffect
extends Node3D
## What a countermeasure looks like: a fan of burning flares arcing up and falling away, glowing
## and lighting the ground, or a smoke screen billowing out into a grey cloud that thins away.
## Also the Thruster's blast, a side-blade slash and the flash of a shot stopped by a shield.

const FLARE_COUNT := 6
const FLARE_LIFE := 3.2
const SMOKE_PUFFS := 16

var _what := ""
var _age := 0.0
var _life := 1.0
## Flares: [node, launch velocity]. Smoke: [node, offset at full size, size].
var _parts: Array = []
var _light: OmniLight3D
var _radius := 14.0


func setup(what: String, _at: Vector3, extra: Vector3) -> void:
	_what = what
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if what == "thrust":
		_setup_thrust(extra, rng)
		return
	if what == "slash":
		_setup_slash(extra)
		return
	if what == "shield_hit":
		_setup_flash()
		return
	if what == "flares":
		_life = FLARE_LIFE
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = Color(1.0, 0.85, 0.55)
		glow.emission_enabled = true
		glow.emission = Color(1.0, 0.6, 0.2)
		glow.emission_energy_multiplier = 4.0
		var ball := SphereMesh.new()
		ball.radius = 0.6
		ball.height = 1.2
		ball.radial_segments = 8
		ball.rings = 4
		for i in FLARE_COUNT:
			var flare := MeshInstance3D.new()
			flare.mesh = ball
			flare.material_override = glow
			flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(flare)
			# Fanned out round the throw, each its own way.
			var spread := Vector3(rng.randf_range(-7.0, 7.0), rng.randf_range(-3.0, 4.0), rng.randf_range(-7.0, 7.0))
			_parts.append([flare, extra + spread])
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.65, 0.3)
		_light.light_energy = 6.0
		_light.omni_range = 30.0
		add_child(_light)
	else:
		_radius = maxf(2.0, extra.x)
		_life = maxf(1.0, extra.y)
		var ball := SphereMesh.new()
		ball.radius = 0.5
		ball.height = 1.0
		ball.radial_segments = 10
		ball.rings = 6
		for i in SMOKE_PUFFS:
			var puff := MeshInstance3D.new()
			puff.mesh = ball
			var grey := StandardMaterial3D.new()
			var shade := rng.randf_range(0.55, 0.75)
			grey.albedo_color = Color(shade, shade, shade * 1.02, 0.0)
			grey.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			grey.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			puff.material_override = grey
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(puff)
			var offset := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.35, 0.7), rng.randf_range(-1.0, 1.0)).normalized() * rng.randf_range(0.1, 0.75) * _radius
			var size := _radius * rng.randf_range(0.75, 1.15)
			_parts.append([puff, offset, size])


static func _glow(color: Color, energy: float, alpha: float = 1.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


## The Thruster: a bright blast and a jet of flame thrown out behind the charge.
func _setup_thrust(dir: Vector3, rng: RandomNumberGenerator) -> void:
	_life = 0.7
	var ball := SphereMesh.new()
	ball.radius = 0.8
	ball.height = 1.6
	ball.radial_segments = 8
	ball.rings = 4
	for i in 10:
		var puff := MeshInstance3D.new()
		puff.mesh = ball
		puff.material_override = _glow(Color(1.0, 0.55 + 0.3 * rng.randf(), 0.2), 3.0, 0.9)
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(puff)
		var back := -dir * rng.randf_range(14.0, 30.0) + Vector3(rng.randf_range(-3.0, 3.0), rng.randf_range(-1.0, 3.0), rng.randf_range(-3.0, 3.0))
		_parts.append([puff, back])
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.6, 0.3)
	_light.light_energy = 8.0
	_light.omni_range = 26.0
	add_child(_light)


## A side-blade slash: a pale fan swept out from the body on one side. `extra` is (side, body yaw, reach).
func _setup_slash(extra: Vector3) -> void:
	_life = 0.25
	var side := extra.x
	var reach := extra.z + 0.8
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 10
	for k in steps:
		var a0 := deg_to_rad(lerpf(20.0, 165.0, float(k) / steps))
		var a1 := deg_to_rad(lerpf(20.0, 165.0, float(k + 1) / steps))
		var inner := 1.6
		var p0 := Vector3(side * sin(a0), 0.0, -cos(a0))
		var p1 := Vector3(side * sin(a1), 0.0, -cos(a1))
		for p in [p0 * inner, p0 * reach, p1 * reach, p0 * inner, p1 * reach, p1 * inner]:
			surface.set_normal(Vector3.UP)
			surface.add_vertex(p)
	var fan := MeshInstance3D.new()
	fan.mesh = surface.commit()
	fan.material_override = _glow(Color(0.85, 0.95, 1.0), 2.0, 0.55)
	fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fan.rotation.y = extra.y
	add_child(fan)
	_parts.append([fan, Vector3.ZERO])


## A shot or blade stopped by a shield: a quick blue flash.
func _setup_flash() -> void:
	_life = 0.3
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 10
	ball.rings = 5
	var flash := MeshInstance3D.new()
	flash.mesh = ball
	flash.material_override = _glow(Color(0.5, 0.9, 1.0), 3.0, 0.8)
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flash)
	_parts.append([flash, Vector3.ZERO])


func _process(delta: float) -> void:
	_age += delta
	if _age >= _life:
		queue_free()
		return
	var fade := 1.0 - _age / _life
	if _what == "thrust":
		for part: Array in _parts:
			var puff: MeshInstance3D = part[0]
			puff.position = (part[1] as Vector3) * sqrt(_age / _life)
			puff.scale = Vector3.ONE * (0.6 + 2.2 * (_age / _life))
			(puff.material_override as StandardMaterial3D).albedo_color.a = 0.9 * fade
		_light.light_energy = 8.0 * fade
		return
	if _what == "slash":
		var fan: MeshInstance3D = _parts[0][0]
		(fan.material_override as StandardMaterial3D).albedo_color.a = 0.55 * fade
		return
	if _what == "shield_hit":
		var flash: MeshInstance3D = _parts[0][0]
		flash.scale = Vector3.ONE * (0.6 + 1.6 * (1.0 - fade))
		(flash.material_override as StandardMaterial3D).albedo_color.a = 0.8 * fade
		return
	if _what == "flares":
		var middle := Vector3.ZERO
		for part: Array in _parts:
			var flare: MeshInstance3D = part[0]
			flare.position = Countermeasures.flare_position(Vector3.ZERO, part[1], _age)
			flare.scale = Vector3.ONE * (0.4 + 0.6 * fade)
			middle += flare.position
		_light.position = middle / maxf(1.0, _parts.size())
		_light.light_energy = 6.0 * fade
	else:
		# Billows out, hangs, then thins away over the last few seconds.
		var grow := clampf(_age / Countermeasures.SMOKE_GROW, 0.0, 1.0)
		var thin := clampf((_life - _age) / 3.0, 0.0, 1.0)
		for part: Array in _parts:
			var puff: MeshInstance3D = part[0]
			puff.position = (part[1] as Vector3) * (0.3 + 0.7 * grow) + Vector3.UP * _age * 0.15
			puff.scale = Vector3.ONE * float(part[2]) * (0.25 + 0.75 * grow)
			var material := puff.material_override as StandardMaterial3D
			material.albedo_color.a = 0.82 * minf(grow * 3.0, 1.0) * thin
