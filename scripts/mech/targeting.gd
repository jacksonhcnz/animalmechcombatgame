class_name Targeting
extends RefCounted
## The Targeting Computer (equipment with a "targeting" block). For each enemy mech it can see,
## it works out where a shot must be aimed to hit, if the enemy keeps going at the same speed and in
## the same direction: the lead point. The HUD draws a marker there for each of the pilot's guns,
## and a shot fired with the aim on (or close to) a marker goes to it, so a hit follows.

## The spot on a mech that is aimed at: the middle of its body (the computer pilots aim there too).
const TARGET_HEIGHT := 3.0
## Leads further out than this many seconds of flight are not shown.
const MAX_TIME := 8.0


## The equipment's settings for `mech` ({} without a targeting computer).
static func settings(mech: Mech) -> Dictionary:
	return mech.def.get("targeting", {})


static func has_computer(mech: Mech) -> bool:
	return not settings(mech).is_empty()


## Whether the computer works for `weapon`: guns that fire shots which take time to arrive. Beams
## and other instant weapons hit where they are aimed already, and bombs drop rather than aim.
static func leads_for(weapon: WeaponState) -> bool:
	if weapon.is_melee() or not weapon.def.has("projectile"):
		return false
	var projectile: Dictionary = weapon.def["projectile"]
	return not bool(projectile.get("drop", false)) and float(projectile.get("speed", 0.0)) > 0.0


static func target_point(target: Mech) -> Vector3:
	return target.global_position + (Vector3.ZERO if target.is_flying() else Vector3.UP * TARGET_HEIGHT)


## The enemy mechs `shooter` can see within the computer's range.
static func targets(shooter: Mech) -> Array[Mech]:
	var found: Array[Mech] = []
	var reach := float(settings(shooter).get("range", 450.0))
	var origin := shooter.aim_origin()
	var space := shooter.get_world_3d().direct_space_state
	for node in shooter.get_tree().get_nodes_in_group("mechs"):
		var other := node as Mech
		if other == null or other == shooter or not is_instance_valid(other) or other.is_dead():
			continue
		if other.team == shooter.team:
			continue
		var point := target_point(other)
		if origin.distance_to(point) > reach:
			continue
		# Only what is in sight: walls and hills hide a mech from the computer too.
		var query := PhysicsRayQueryParameters3D.create(origin, point, Mech.LAYER_WORLD)
		if not space.intersect_ray(query).is_empty() or Countermeasures.smoke_blocks(origin, point):
			continue
		found.append(other)
	return found


## Where `shooter` must aim `weapon` to hit `target` if it keeps its speed and direction, or null
## when the shot cannot get there (out of range).
static func lead(shooter: Mech, weapon: WeaponState, target: Mech) -> Variant:
	var projectile: Dictionary = weapon.def["projectile"]
	var speed := float(projectile["speed"])
	var gravity := float(projectile.get("gravity", 0.0))
	var muzzle := shooter.mount_position(weapon.mount_id)
	var start := target_point(target)
	var moving := target.velocity
	var time := 0.0
	if gravity <= 0.0:
		# A straight shot at a steady speed meets the target when |start + moving·t - muzzle| = speed·t.
		var gap := start - muzzle
		var a := moving.dot(moving) - speed * speed
		var b := 2.0 * gap.dot(moving)
		var c := gap.dot(gap)
		if absf(a) < 0.0001:
			if absf(b) < 0.0001:
				return null
			time = -c / b
		else:
			var disc := b * b - 4.0 * a * c
			if disc < 0.0:
				return null
			var root := sqrt(disc)
			var t1 := (-b - root) / (2.0 * a)
			var t2 := (-b + root) / (2.0 * a)
			time = minf(t1, t2) if minf(t1, t2) > 0.0 else maxf(t1, t2)
		if time <= 0.0 or time * speed > float(weapon.def.get("range", 300.0)) * 1.05:
			return null
	else:
		# A lobbed shot: its flight time depends on the arc it takes to the point, so close in on it.
		time = muzzle.distance_to(start) / speed
		for i in 8:
			var spot := start + moving * time
			var launch := Projectile.launch_velocity(muzzle, spot, speed, gravity, float(projectile.get("min_arc_deg", 0.0)))
			var across := Vector2(launch.x, launch.z).length()
			var distance := Vector2(spot.x - muzzle.x, spot.z - muzzle.z).length()
			if across < 0.01:
				break
			time = distance / across
	if time > MAX_TIME:
		return null
	return start + moving * time


## The lead point the aim is on: the one for `weapon` closest to the line from `origin` along
## `direction`, if it is within the computer's lock distance of it. Null when the aim is on none.
static func locked_lead(shooter: Mech, weapon: WeaponState, origin: Vector3, direction: Vector3) -> Variant:
	if not has_computer(shooter) or not leads_for(weapon):
		return null
	var lock := float(settings(shooter).get("lock_m", 3.0))
	var best: Variant = null
	var best_miss := INF
	for target in targets(shooter):
		var point: Variant = lead(shooter, weapon, target)
		if point == null:
			continue
		var offset: Vector3 = point - origin
		var along := offset.dot(direction)
		if along <= 0.0:
			continue
		var miss := (offset - direction * along).length()
		if miss <= lock and miss < best_miss:
			best = point
			best_miss = miss
	return best
