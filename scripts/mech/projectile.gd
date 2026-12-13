class_name Projectile
extends Node3D
## A shot in flight. The server (or the offline test range) runs the real one: it flies,
## falls under gravity if the weapon has any (grenades arc), hits the first thing in its path
## and deals damage. Network clients run a visual copy that does no damage and is ended by
## a message from the server.

signal finished(id: int, pos: Vector3, exploded: bool)

const LIFT := Vector3.UP

static var _next_id: int = 1

var id: int = 0
var model: String = "bullet"
var velocity: Vector3 = Vector3.ZERO
var gravity: float = 0.0
var life: float = 2.0
var color: Color = Color.WHITE
var damage_amount: float = 0.0
var splash_radius: float = 0.0
var splash_damage: float = 0.0
var shooter: Mech

## The shooter's shot this belongs to (Mech.begin_shot), so a hit counts for accuracy.
var shot_serial: int = 0
## The weapon that fired it, so a kill earns that weapon its XP.
var weapon_id: String = ""
var authoritative: bool = false
## Set for an airburst: the shell bursts when it reaches this point.
var burst_point: Vector3 = Vector3.ZERO
var has_burst_point: bool = false
var knockout: bool = false
var kill: bool = false
## Armour piercing: against a mech whose armour is higher, hits do only `glance` of their damage
## (0 pierces everything). See Projectile.through_armor.
var penetration: float = 0.0
var glance: float = 1.0
## A proximity fuse: bursts when it passes this close to an enemy mech (0: no fuse).
var proximity: float = 0.0
## Special ammo (story mode): the fuse only for flyers (flak), armour piercing, burning, EMP.
var proximity_air: bool = false
var armor_pierce: bool = false
var burn_time: float = 0.0
var emp_time: float = 0.0
## Generated guns' elements (Guns): fire at a set rate, acid, and cold.
var burn_dps: float = 0.0
var acid_time: float = 0.0
var acid_dps: float = 0.0
var chill_time: float = 0.0
var _flown: float = 0.0
## Guided rockets (see Guidance): the enemy a lock-on rocket chases, or a laser-guided rocket
## following its shooter's laser, and how fast either may turn (radians a second).
var guide_target: Mech = null
var guide_laser: bool = false
var laser_mount: String = ""
var turn_rate: float = 0.0
## The laser a laser-guided rocket follows: from the launcher to the spot (drawn while it flies).
var laser_from: Vector3 = Vector3.ZERO
var laser_to: Vector3 = Vector3.ZERO
var laser_on: bool = false
var _age: float = 0.0
var _beam: MeshInstance3D
## Flares: a lock-on rocket fooled by them chases the flares (where they were thrown from, how).
var _decoyed := false
var _decoy_origin := Vector3.ZERO
var _decoy_velocity := Vector3.ZERO
var _decoy_age := 0.0

var _done: bool = false


## A real projectile for a weapon, fired from `muzzle` towards `aim_point`.
static func fire(weapon_def: Dictionary, muzzle: Vector3, aim_point: Vector3, shooter_mech: Mech, damage_mult: float, burst_height: float = 0.0) -> Projectile:
	var cfg: Dictionary = weapon_def["projectile"]
	var p := Projectile.new()
	if shooter_mech != null:
		p.shot_serial = shooter_mech.current_shot
	p.id = _next_id
	_next_id += 1
	p.knockout = bool(weapon_def.get("knockout", false))
	p.kill = bool(weapon_def.get("kill", false))
	if burst_height > 0.5:
		aim_point += Vector3.UP * burst_height
		p.burst_point = aim_point
		p.has_burst_point = true
	p.model = str(cfg.get("model", "bullet"))
	p.gravity = float(cfg.get("gravity", 0.0))
	var speed := float(cfg["speed"])
	if bool(cfg.get("drop", false)):
		# A bomb is dropped, not aimed: it leaves with the mech's own velocity and then falls on an arc.
		p.velocity = shooter_mech.velocity + Vector3.DOWN * speed
	else:
		p.velocity = launch_velocity(muzzle, aim_point, speed, p.gravity, float(cfg.get("min_arc_deg", 0.0)))
	var reach := float(weapon_def["range"])
	p.life = reach / speed + 0.3 if p.gravity <= 0.0 else 9.0
	p.color = Color.html(str(weapon_def.get("tracer_color", "#ffffff")))
	p.damage_amount = float(weapon_def["damage"]) * damage_mult
	p.splash_radius = float(cfg.get("splash_radius", 0.0))
	p.splash_damage = float(cfg.get("splash_damage", 0.0)) * damage_mult
	p.penetration = float(weapon_def.get("penetration", 0.0))
	p.glance = float(weapon_def.get("glance_mult", 0.15))
	p.proximity = float(cfg.get("proximity", 0.0))
	p.proximity_air = bool(cfg.get("proximity_air", false))
	p.armor_pierce = float(weapon_def.get("armor_pierce", 0.0)) > 0.0
	p.burn_time = float(weapon_def.get("burn_time", 0.0))
	p.emp_time = float(weapon_def.get("emp_time", 0.0))
	p.burn_dps = float(weapon_def.get("burn_dps", 0.0)) * damage_mult
	p.acid_time = float(weapon_def.get("acid_time", 0.0))
	p.acid_dps = float(weapon_def.get("acid_dps", 0.0)) * damage_mult
	p.chill_time = float(weapon_def.get("chill_time", 0.0))
	p.shooter = shooter_mech
	p.weapon_id = str(weapon_def.get("id", ""))
	p.authoritative = true
	return p


## Damage after armour piercing: a hit on a mech armoured more heavily than `penetration` does
## only `glance` of it. With no penetration rating everything gets through.
static func through_armor(target: Mech, amount: float, pierce: float, glance_mult: float) -> float:
	if pierce <= 0.0 or target == null or target.damage.armor() <= pierce:
		return amount
	return amount * glance_mult


## The velocity to launch with so a shot reaches `to`. With no gravity it is straight at the
## target. With gravity it is a lob: the low arc at full speed, or, when that would be flatter
## than `min_arc_deg`, a slower throw at that steeper angle so the arc stays clearly visible.
## Out of reach it is the 45 degree angle at full speed, which goes furthest.
static func launch_velocity(from: Vector3, to: Vector3, speed: float, g: float, min_arc_deg: float = 0.0) -> Vector3:
	var delta := to - from
	if g <= 0.0:
		return (delta.normalized() if delta.length() > 0.01 else Vector3.FORWARD) * speed
	var flat := Vector3(delta.x, 0.0, delta.z)
	var x := flat.length()
	if x < 0.01:
		return (Vector3.UP if delta.y > 0.0 else Vector3.DOWN) * speed
	var v2 := speed * speed
	var disc := v2 * v2 - g * (g * x * x + 2.0 * delta.y * v2)
	if disc < 0.0:
		return (flat.normalized() * cos(PI / 4.0) + Vector3.UP * sin(PI / 4.0)) * speed
	var angle := atan((v2 - sqrt(disc)) / (g * x))
	var chosen_speed := speed
	var floor_angle := deg_to_rad(min_arc_deg)
	if angle < floor_angle:
		var denominator := 2.0 * cos(floor_angle) * cos(floor_angle) * (x * tan(floor_angle) - delta.y)
		if denominator > 0.0:
			var needed := sqrt(g * x * x / denominator)
			if needed <= speed:
				angle = floor_angle
				chosen_speed = needed
	return (flat.normalized() * cos(angle) + Vector3.UP * sin(angle)) * chosen_speed



## Who fired this shot, or null if their mech is gone by the time it lands (they left, or the
## round ended): a freed mech can't be passed on as the attacker.
func _shooter() -> Mech:
	return shooter if is_instance_valid(shooter) else null


func to_info() -> Dictionary:
	return {"id": id, "model": model, "pos": global_position if is_inside_tree() else position, "vel": velocity, "g": gravity, "life": life, "color": color.to_html(false), "r": splash_radius, "guided": is_guided()}


## Whether the shot steers in flight (its course then comes from the server, see `guided_state`).
func is_guided() -> bool:
	return guide_target != null or guide_laser or _decoyed


## Flares were fired: chase them (thrown from `origin` at `velocity`) instead of the mech.
func decoy(origin: Vector3, velocity_now: Vector3) -> void:
	_decoyed = true
	_decoy_origin = origin
	_decoy_velocity = velocity_now
	_decoy_age = 0.0


## What a client needs to follow a guided shot: [id, position, velocity, laser on, from, to].
func guided_state() -> Array:
	return [id, global_position, velocity, laser_on, laser_from, laser_to]


## A client puts its copy of a guided shot where the server says it is.
func apply_guided_state(state: Array) -> void:
	if state.size() < 6:
		return
	global_position = state[1]
	velocity = state[2]
	laser_on = bool(state[3])
	laser_from = state[4]
	laser_to = state[5]
	_face_velocity()
	_update_beam()


## A display-only copy built from `to_info` (what a network client does).
static func from_info(info: Dictionary) -> Projectile:
	var p := Projectile.new()
	p.id = int(info["id"])
	p.model = str(info["model"])
	p.velocity = info["vel"]
	p.gravity = float(info["g"])
	p.life = float(info["life"])
	p.color = Color.html(str(info["color"]))
	p.splash_radius = float(info.get("r", 0.0))
	if bool(info.get("guided", false)):
		p.add_to_group("guided_copies")
		p.life += 20.0  # the server ends it; its course comes from the server too
	return p


func _ready() -> void:
	_build_model()
	_face_velocity()


func _physics_process(delta: float) -> void:
	if _done:
		return
	_age += delta
	if authoritative and is_guided():
		_guide(delta)
	var from := global_position
	velocity.y -= gravity * delta
	var to := from + velocity * delta
	life -= delta
	if authoritative:
		var query := PhysicsRayQueryParameters3D.create(from, to, Mech.LAYER_WORLD | Mech.LAYER_HITBOX)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		if shooter != null and is_instance_valid(shooter):
			query.exclude = shooter.own_rids()
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		# An energy shield in the way: the shot bursts on it, harmlessly for the mech behind it.
		var shield: Array = Mech.shield_along(get_tree(), from, hit["position"] if not hit.is_empty() else to, shooter if is_instance_valid(shooter) else null)
		if not shield.is_empty():
			global_position = shield[1]
			Countermeasures.show_effect(get_parent(), "shield_hit", global_position, Vector3.ZERO)
			if is_instance_valid(shooter):
				shooter.countermeasure_used.emit("shield_hit", global_position, Vector3.ZERO)
			_blast(null)
			return
		if not hit.is_empty():
			global_position = hit["position"]
			_impact(hit["collider"])
			return
		_flown += from.distance_to(to)
		if proximity > 0.0 and _flown > 10.0 and _enemy_near(to):
			# Passed close by an enemy: the proximity fuse sets it off.
			global_position = to
			_blast(null)
			return
		if has_burst_point and (burst_point - to).dot(velocity) <= 0.0:
			# Reached the point it was cocked to burst at: set off in the air.
			global_position = burst_point
			_blast(null)
			return
		if life <= 0.0:
			# A lob that never reached anything still bursts where it stopped.
			if gravity > 0.0 and splash_radius > 0.0:
				_blast(null)
			else:
				_end(false)
			return
	elif life <= 0.0:
		_end(false)
		return
	global_position = to
	_face_velocity()


func _face_velocity() -> void:
	if velocity.length() > 0.1:
		var dir := velocity.normalized()
		var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
		global_basis = Basis.looking_at(dir, up)


## Steers a guided rocket: toward where its locked enemy will be, or the shooter's laser spot.
func _guide(delta: float) -> void:
	laser_on = false
	if guide_laser:
		if shooter != null and is_instance_valid(shooter) and not shooter.is_dead():
			laser_on = true
			laser_from = shooter.mount_position(laser_mount)
			laser_to = shooter.aim_point()
			if _age > Guidance.ARM_TIME:
				velocity = Guidance.steer(velocity, laser_to - global_position, turn_rate * delta)
		_update_beam()
	elif _decoyed:
		_decoy_age += delta
		var flare := Countermeasures.flare_position(_decoy_origin, _decoy_velocity, _decoy_age)
		velocity = Guidance.steer(velocity, flare - global_position, turn_rate * delta)
	elif guide_target != null:
		if not is_instance_valid(guide_target) or guide_target.is_dead():
			guide_target = null
			return
		# Lost in smoke: the rocket flies straight on.
		if Countermeasures.smoke_blocks(global_position, Targeting.target_point(guide_target)):
			guide_target = null
			return
		if _age > Guidance.ARM_TIME:
			var point := Targeting.target_point(guide_target)
			var ahead := point.distance_to(global_position) / maxf(1.0, velocity.length())
			velocity = Guidance.steer(velocity, point + guide_target.velocity * ahead - global_position, turn_rate * delta)


## The laser beam, drawn from the launcher to the spot while a laser-guided rocket flies.
func _update_beam() -> void:
	if not laser_on or laser_from.distance_to(laser_to) < 0.5:
		if _beam != null:
			_beam.visible = false
		return
	if _beam == null:
		_beam = MeshInstance3D.new()
		_beam.top_level = true
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.035
		cylinder.bottom_radius = 0.035
		cylinder.height = 1.0
		cylinder.radial_segments = 6
		cylinder.rings = 1
		_beam.mesh = cylinder
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(1.0, 0.15, 0.1, 0.75)
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_beam.material_override = material
		_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_beam)
		var spot := MeshInstance3D.new()
		var dot := SphereMesh.new()
		dot.radius = 0.35
		dot.height = 0.7
		dot.radial_segments = 8
		dot.rings = 4
		spot.mesh = dot
		spot.material_override = material
		spot.name = "Spot"
		_beam.add_child(spot)
	# Starting a little ahead of the launcher keeps it out of the third-person camera's face.
	var start := laser_from + (laser_to - laser_from).normalized() * minf(6.0, laser_from.distance_to(laser_to) * 0.5)
	var span := laser_to - start
	var length := span.length()
	var up := span / length
	var side := up.cross(Vector3.RIGHT) if absf(up.x) < 0.9 else up.cross(Vector3.FORWARD)
	side = side.normalized()
	_beam.visible = true
	_beam.global_transform = Transform3D(Basis(side, up * length, side.cross(up)), start + span * 0.5)
	var spot_node := _beam.get_node("Spot") as Node3D
	spot_node.global_transform = Transform3D(Basis(), laser_to)


## True if any part of a living enemy mech is within the proximity fuse's reach of `point`.
func _enemy_near(point: Vector3) -> bool:
	for node in get_tree().get_nodes_in_group("mechs"):
		var other := node as Mech
		if other == null or other == shooter or other.is_dead() or other.remote_mode:
			continue
		if shooter != null and is_instance_valid(shooter) and other.team == shooter.team:
			continue
		if proximity_air and not (other.is_flying() and not other.landed):
			continue
		if other.global_position.distance_to(point) > proximity + 12.0:
			continue
		if float(other.nearest_part(point)[1]) < proximity:
			return true
	return false


func _impact(collider: Object) -> void:
	var direct: Mech = null
	if collider is Node and collider.has_meta("part_id"):
		direct = collider.get_meta("mech")
		var from_side := global_position - velocity.normalized() * 4.0
		if is_instance_valid(direct) and direct.shield_covers(from_side):
			pass  # came in from in front of its shield: stopped (the blast below spares it too)
		elif is_instance_valid(direct) and shooter != null:
			if kill:
				direct.take_kill(shooter, weapon_id)
			elif knockout:
				direct.take_knockout(collider.get_meta("part_id"), through_armor(direct, damage_amount, penetration, glance), shooter, weapon_id)
			else:
				var amount := through_armor(direct, damage_amount, penetration, glance)
				if armor_pierce:
					amount = SpecialAmmo.pierce(direct, amount)
				direct.take_hit(collider.get_meta("part_id"), amount, _shooter(), weapon_id)
				_special(direct, str(collider.get_meta("part_id")))
			shooter.note_hit(shot_serial, direct)
		else:
			direct = null
	_blast(direct)


## Blast damage to every other mech near the burst, then the shot ends.
func _blast(direct: Mech) -> void:
	if splash_radius > 0.0 and splash_damage > 0.0:
		for node in get_tree().get_nodes_in_group("mechs"):
			var other := node as Mech
			if other == null or other == direct or other == shooter or other.is_dead() or other.remote_mode:
				continue
			if other.shield_covers(global_position):
				continue  # the blast is on the far side of its shield
			var near := other.nearest_part(global_position)
			var distance := float(near[1])
			if distance < splash_radius:
				other.take_hit(str(near[0]), through_armor(other, splash_damage * (1.0 - distance / splash_radius), penetration, glance), _shooter(), weapon_id)
				_special(other, str(near[0]))
				if is_instance_valid(shooter):
					shooter.note_hit(shot_serial, other)
	_end(splash_radius > 0.0)


## Special ammo's after-effects on a mech it hit: fire, an EMP.
func _special(target: Mech, part_id: String) -> void:
	if target == null or not is_instance_valid(target) or target.is_dead():
		return
	if burn_time > 0.0:
		target.ignite(part_id, burn_dps if burn_dps > 0.0 else damage_amount * 0.5, burn_time, _shooter(), weapon_id)
	if emp_time > 0.0:
		target.emp(emp_time, _shooter())
	if acid_time > 0.0:
		target.ignite(part_id, acid_dps, acid_time, _shooter(), weapon_id, true)
	if chill_time > 0.0:
		target.chill(chill_time, _shooter())


func _end(exploded: bool) -> void:
	if _done:
		return
	_done = true
	finished.emit(id, global_position, exploded)
	if exploded:
		spawn_explosion(get_parent(), global_position, splash_radius, color)
	queue_free()


static var _blast_mesh: SphereMesh


## A quick expanding burst, used where a rocket or grenade lands.
static func spawn_explosion(parent: Node, pos: Vector3, radius: float, tint: Color) -> void:
	if parent == null or not parent.is_inside_tree() or radius <= 0.0:
		return
	var ball := MeshInstance3D.new()
	if _blast_mesh == null:
		_blast_mesh = SphereMesh.new()
		_blast_mesh.radius = 1.0
		_blast_mesh.height = 2.0
		_blast_mesh.radial_segments = 12
		_blast_mesh.rings = 6
	ball.mesh = _blast_mesh
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.6, 0.2, 0.85).lerp(tint, 0.25)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ball.material_override = material
	ball.scale = Vector3.ONE * radius * 0.2
	parent.add_child(ball)
	ball.global_position = pos
	var tween := ball.create_tween()
	tween.set_parallel(true)
	tween.tween_property(ball, "scale", Vector3.ONE * radius * 0.6, 0.35)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.35)
	tween.chain().tween_callback(ball.queue_free)


# ---- models

## Each kind of shot (and colour of tracer) is drawn as one mesh, built once and shared: its
## shaded and glowing pieces are two surfaces, coloured per vertex. A burst of machine-gun fire
## or a salvo of rockets is then a handful of draw calls, not several per shot, and shots cast no
## shadows.
static var _models: Dictionary = {}
static var _shaded: StandardMaterial3D
static var _glowing: StandardMaterial3D
var _recording: Array = []


func _build_model() -> void:
	var key := "%s:%s" % [model, color.to_html(false) if model == "bullet" or model == "pellet" else ""]
	if not _models.has(key):
		_recording = []
		match model:
			"rocket":
				_build_rocket()
			"grenade":
				_build_grenade()
			"bomb":
				_build_bomb()
			"pellet":
				_add_mesh(_sphere(0.34), Vector3.ZERO, Vector3.ZERO, color, true)
			_:
				var length := 1.4
				_add_mesh(_box(Vector3(0.16, 0.16, length)), Vector3.ZERO, Vector3.ZERO, color, true)
				_add_mesh(_box(Vector3(0.07, 0.07, length * 1.5)), Vector3.ZERO, Vector3.ZERO, Color.WHITE, true)
		_models[key] = _merge(_recording)
		_recording = []
	elif model == "rocket":
		_add_trail()
	var node := MeshInstance3D.new()
	node.name = "Model"
	node.mesh = _models[key]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## Joins recorded pieces into one mesh: a surface for the shaded ones, one for the glowing ones.
static func _merge(pieces: Array) -> ArrayMesh:
	var joined := ArrayMesh.new()
	for glow in [false, true]:
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		for piece: Array in pieces:
			if bool(piece[3]) != glow:
				continue
			var mesh: Mesh = piece[0]
			var place: Transform3D = piece[1]
			var arrays := mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var order: PackedInt32Array = index
			if order.is_empty():
				order.resize(verts.size())
				for i in verts.size():
					order[i] = i
			for i in order:
				vertices.append(place * verts[i])
				normals.append((place.basis * norms[i]).normalized())
				colors.append(piece[2])
		if vertices.is_empty():
			continue
		var surface := []
		surface.resize(Mesh.ARRAY_MAX)
		surface[Mesh.ARRAY_VERTEX] = vertices
		surface[Mesh.ARRAY_NORMAL] = normals
		surface[Mesh.ARRAY_COLOR] = colors
		joined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
		joined.surface_set_material(joined.get_surface_count() - 1, _material(glow))
	return joined


static func _material(glow: bool) -> StandardMaterial3D:
	if (_glowing if glow else _shaded) == null:
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.roughness = 1.0
		if glow:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_glowing = material
		else:
			_shaded = material
	return _glowing if glow else _shaded


func _build_rocket() -> void:
	var metal := Color("#d3d6da")
	var red := Color("#c0392b")
	_add_mesh(_cylinder(0.36, 0.36, 1.7), Vector3.ZERO, Vector3(90, 0, 0), metal, false)
	_add_mesh(_cylinder(0.0, 0.36, 0.7), Vector3(0, 0, -1.2), Vector3(-90, 0, 0), red, false)
	_add_mesh(_cylinder(0.38, 0.38, 0.12), Vector3(0, 0, -0.5), Vector3(90, 0, 0), red, false)
	_add_mesh(_box(Vector3(0.9, 0.05, 0.45)), Vector3(0, 0, 0.7), Vector3.ZERO, red, false)
	_add_mesh(_box(Vector3(0.05, 0.9, 0.45)), Vector3(0, 0, 0.7), Vector3.ZERO, red, false)
	_add_mesh(_cylinder(0.3, 0.3, 0.2), Vector3(0, 0, 0.9), Vector3(90, 0, 0), Color("#555a60"), false)
	_add_mesh(_cylinder(0.0, 0.26, 1.1), Vector3(0, 0, 1.5), Vector3(90, 0, 0), Color(1.0, 0.7, 0.2), true)
	_add_trail()


static var _puff: SphereMesh


## A rocket's smoke trail (its puff mesh and material shared by every rocket).
func _add_trail() -> void:
	var trail := CPUParticles3D.new()
	trail.amount = 18
	trail.lifetime = 0.7
	trail.local_coords = false
	trail.position = Vector3(0, 0, 1.2)
	trail.direction = Vector3.ZERO
	trail.spread = 180.0
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.6
	trail.gravity = Vector3.ZERO
	if _puff == null:
		_puff = SphereMesh.new()
		_puff.radius = 0.22
		_puff.height = 0.44
		_puff.radial_segments = 6
		_puff.rings = 3
		var puff_material := StandardMaterial3D.new()
		puff_material.vertex_color_use_as_albedo = true
		puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_puff.material = puff_material
	trail.mesh = _puff
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.75, 0.3, 0.9))
	ramp.set_color(1, Color(0.6, 0.6, 0.62, 0.0))
	trail.color_ramp = ramp
	trail.scale_amount_min = 0.6
	trail.scale_amount_max = 1.4
	add_child(trail)


func _build_grenade() -> void:
	_add_mesh(_sphere(0.8), Vector3.ZERO, Vector3.ZERO, Color("#556b2f"), false)
	_add_mesh(_cylinder(0.86, 0.86, 0.14), Vector3.ZERO, Vector3(90, 0, 0), Color("#d3d6da"), false)
	_add_mesh(_cylinder(0.3, 0.3, 0.22), Vector3(0, 0, -0.42), Vector3(90, 0, 0), Color("#d3d6da"), false)
	_add_mesh(_box(Vector3(0.1, 0.1, 0.34)), Vector3(0, 0.42, 0.1), Vector3.ZERO, Color("#c0392b"), false)


func _build_bomb() -> void:
	# A fat dark teardrop with a ring of fins on its tail, nose pointing along the flight.
	_add_mesh(_sphere(1.3), Vector3(0, 0, -0.2), Vector3.ZERO, Color("#3f4a3c"), false)
	_add_mesh(_cylinder(1.3, 0.9, 1.6), Vector3(0, 0, 0.9), Vector3(90, 0, 0), Color("#3f4a3c"), false)
	_add_mesh(_cylinder(1.34, 1.34, 0.16), Vector3(0, 0, -0.55), Vector3(90, 0, 0), Color("#d3d6da"), false)
	_add_mesh(_box(Vector3(1.5, 0.06, 0.7)), Vector3(0, 0, 1.6), Vector3.ZERO, Color("#f2a33a"), false)
	_add_mesh(_box(Vector3(0.06, 1.5, 0.7)), Vector3(0, 0, 1.6), Vector3.ZERO, Color("#f2a33a"), false)
	_add_mesh(_cylinder(0.0, 0.5, 0.5), Vector3(0, 0, -1.05), Vector3(-90, 0, 0), Color("#c0392b"), false)


## Records a piece of the shot's model (merged by _build_model).
func _add_mesh(mesh: Mesh, pos: Vector3, rot_deg: Vector3, tint: Color, unshaded: bool) -> void:
	var place := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), pos)
	_recording.append([mesh, place, tint, unshaded])


static func _box(size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	return box


static func _sphere(diameter: float) -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = diameter * 0.5
	sphere.height = diameter
	sphere.radial_segments = 12
	sphere.rings = 6
	return sphere


## Cylinder along the up axis, with separate top and bottom diameters (a top of 0 makes a cone).
static func _cylinder(top: float, bottom: float, length: float) -> CylinderMesh:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = top * 0.5
	cylinder.bottom_radius = bottom * 0.5
	cylinder.height = length
	cylinder.radial_segments = 12
	cylinder.rings = 1
	return cylinder
