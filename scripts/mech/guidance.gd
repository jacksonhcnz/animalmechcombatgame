class_name Guidance
extends RefCounted
## Guided rockets. A weapon with a "guidance" block steers its rockets in flight:
##   "lock":  lock-on rockets. Keep the aim on an enemy (within `lock_cone_deg`, in sight, closer
##            than `lock_range`) for `lock_time` seconds to lock on; rockets fired while locked
##            chase that enemy. Fired without a lock they fly straight. With a `min_height` the
##            enemy has to be more than that many metres off the ground: lower ones can't be locked,
##            and a rocket chasing one that dives under it flies straight on until it climbs again.
##   "laser": laser-guided rockets. While one is in flight the launcher shines a laser along the
##            aim, and the rocket steers for wherever the laser spot is.
## Both turn at most `turn_deg` degrees a second, so a sharp dodge can still shake them off.

## Seconds after launch before a rocket starts to steer (it clears the launcher first).
const ARM_TIME := 0.15


## Whether an enemy is far enough off the ground for a weapon's guidance to follow it.
static func high_enough(target: Mech, guidance: Dictionary) -> bool:
	var height := float(guidance.get("min_height", 0.0))
	if height <= 0.0:
		return true
	if not target.is_inside_tree():
		return false
	var from := target.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * height, Mech.LAYER_WORLD)
	return target.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Whether a pilot should wait for a lock before firing this weapon at `target`.
static func wants_lock(mech: Mech, weapon_def: Dictionary, target: Mech) -> bool:
	return kind(weapon_def) == "lock" and not Countermeasures.jammed(target) and high_enough(target, weapon_def["guidance"]) and not (locked(mech) and mech.lock_target == target)


static func kind(weapon_def: Dictionary) -> String:
	return str(weapon_def.get("guidance", {}).get("type", ""))


## The mech's lock-on weapon that can lock now (online, with ammo), or null.
static func lock_weapon(mech: Mech) -> WeaponState:
	for weapon in mech.weapons:
		if kind(weapon.def) == "lock" and mech.damage.mount_online(weapon.mount_id) and weapon.has_ammo(mech.rules):
			return weapon
	return null


## Moves the mech's lock on: builds while the aim stays on the same enemy, starts again on a new
## one, and is lost when the aim leaves it. Runs where the mech is simulated (server or offline).
static func update_lock(mech: Mech, delta: float) -> void:
	var weapon := lock_weapon(mech)
	# A shock gun jams lock-ons while it lasts.
	if weapon == null or mech.is_dead() or mech.sniping or mech.emp_left > 0.0:
		mech.lock_target = null
		mech.lock_ratio = 0.0
		return
	var settings: Dictionary = weapon.def["guidance"]
	var cone := deg_to_rad(float(settings.get("lock_cone_deg", 5.0)))
	var reach := float(settings.get("lock_range", 550.0))
	var origin := mech.aim_origin()
	var direction := mech.aim_direction()
	var best: Mech = null
	var best_angle := INF
	var space := mech.get_world_3d().direct_space_state
	for node in mech.get_tree().get_nodes_in_group("mechs"):
		var other := node as Mech
		if other == null or other == mech or other.is_dead() or other.team == mech.team or Countermeasures.jammed(other):
			continue
		var point := Targeting.target_point(other)
		var offset := point - origin
		if offset.length() > reach or offset.length() < 1.0:
			continue
		var angle := direction.angle_to(offset)
		# Once locked, the lock holds a little wider than it takes to get it.
		var allowed := cone * (1.6 if other == mech.lock_target else 1.0)
		if angle > allowed or angle >= best_angle:
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, point, Mech.LAYER_WORLD)
		if not space.intersect_ray(query).is_empty() or Countermeasures.smoke_blocks(origin, point) or not high_enough(other, settings):
			continue
		best = other
		best_angle = angle
	if best == null:
		mech.lock_target = null
		mech.lock_ratio = 0.0
		return
	if best != mech.lock_target:
		mech.lock_target = best
		mech.lock_ratio = 0.0
	mech.lock_ratio = minf(1.0, mech.lock_ratio + delta / maxf(0.05, float(settings.get("lock_time", 1.2)) * float(mech.def.get("lock_mult", 1.0))))


static func locked(mech: Mech) -> bool:
	return mech.lock_target != null and is_instance_valid(mech.lock_target) and not mech.lock_target.is_dead() and mech.lock_ratio >= 1.0


## Turns `velocity` toward `direction` by at most `max_angle` radians, keeping its speed.
static func steer(velocity: Vector3, direction: Vector3, max_angle: float) -> Vector3:
	if velocity.length() < 0.01 or direction.length() < 0.01:
		return velocity
	var angle := velocity.angle_to(direction)
	if angle < 0.0001:
		return velocity
	var axis := velocity.cross(direction)
	if axis.length() < 0.000001:
		axis = velocity.cross(Vector3.UP) if absf(velocity.normalized().y) < 0.99 else velocity.cross(Vector3.RIGHT)
	return velocity.rotated(axis.normalized(), minf(angle, max_angle))
