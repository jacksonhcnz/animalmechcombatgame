class_name Countermeasures
extends RefCounted
## Defensive equipment, used with the Use equipment button (F / controller X). The equipment's
## "countermeasure" block: "type", "charges" (per life) and "cooldown" (seconds between uses).
##   "flares":  a burst of burning flares. Every lock on the mech breaks, and no new one can be
##              made for `jam_time` seconds; lock-on rockets already chasing it go after the
##              flares instead.
##   "smoke":   a smoke screen round the mech (`radius` metres, for `duration` seconds). Nothing sees
##              through it: no lock-ons, no targeting-computer marks, computer pilots lose sight,
##              and a lock-on rocket whose target vanishes in it flies straight on.
##   "thrust":  the Thruster: a hard charge in the direction the mech is going, `speed` m/s for
##              `time` seconds (easing off at the end).
##   "shield":  the Energy Shield: F raises a curved shield round the front for up to `duration`
##              seconds (see Mech.raise_shield); it has no charges, just the `cooldown` after it
##              comes down.

## Seconds a smoke screen takes to billow out to its full size.
const SMOKE_GROW := 1.5
## Down-pull on falling flares (metres per second per second).
const FLARE_GRAVITY := 9.0

## The smoke screens about: [{"center": Vector3, "radius": float, "born": msec, "until": msec}].
static var _clouds: Array[Dictionary] = []


static func settings(mech: Mech) -> Dictionary:
	return mech.def.get("countermeasure", {})


static func kind(mech: Mech) -> String:
	return str(settings(mech).get("type", ""))


## Adds a smoke screen (for sight checks: it also draws nothing).
static func add_smoke(center: Vector3, radius: float, duration: float) -> void:
	var now := Time.get_ticks_msec()
	_clouds = _clouds.filter(func(cloud: Dictionary) -> bool: return int(cloud["until"]) > now)
	_clouds.append({"center": center, "radius": radius, "born": now, "until": now + int(duration * 1000.0)})


static func clear_smoke() -> void:
	_clouds.clear()


## Whether smoke hides the line from `from` to `to`.
static func smoke_blocks(from: Vector3, to: Vector3) -> bool:
	if _clouds.is_empty():
		return false
	var now := Time.get_ticks_msec()
	for cloud in _clouds:
		if int(cloud["until"]) <= now:
			continue
		var grown := clampf(float(now - int(cloud["born"])) / (SMOKE_GROW * 1000.0), 0.15, 1.0)
		var radius := float(cloud["radius"]) * grown * 0.9
		var center: Vector3 = cloud["center"]
		# The closest point of the line to the middle of the cloud.
		var span := to - from
		var t := clampf((center - from).dot(span) / maxf(span.length_squared(), 0.0001), 0.0, 1.0)
		if (from + span * t).distance_to(center) < radius:
			return true
	return false


## Whether `mech` has just fired flares, so nothing can lock on to it.
static func jammed(mech: Mech) -> bool:
	return Time.get_ticks_msec() < mech.jammed_until


## Where a flare fired at `born` from `origin` with `velocity` is `age` seconds later.
static func flare_position(origin: Vector3, velocity: Vector3, age: float) -> Vector3:
	return origin + velocity * age + Vector3.DOWN * 0.5 * FLARE_GRAVITY * age * age


## Uses the mech's countermeasure (on the server, or offline), and shows it.
static func use(mech: Mech) -> void:
	var settings_now := settings(mech)
	var center := mech.global_position + Vector3.UP * (1.0 if mech.is_flying() else 3.0)
	match kind(mech):
		"flares":
			mech.jammed_until = Time.get_ticks_msec() + int(float(settings_now.get("jam_time", 3.0)) * 1000.0)
			for other in mech.get_tree().get_nodes_in_group("mechs"):
				if other is Mech and (other as Mech).lock_target == mech:
					(other as Mech).lock_target = null
					(other as Mech).lock_ratio = 0.0
			# The flares go up and back from the mech; rockets chasing it chase them instead.
			var back := mech.global_transform.basis.z.normalized()
			var throw := (back * 9.0 + Vector3.UP * 14.0) + mech.velocity * 0.6
			for shot in mech.get_tree().get_nodes_in_group("guided_shots"):
				var rocket := shot as Projectile
				if rocket != null and rocket.guide_target == mech:
					rocket.guide_target = null
					rocket.decoy(center, throw)
			mech.countermeasure_used.emit("flares", center, throw)
			show_effect(mech.get_parent(), "flares", center, throw)
		"thrust":
			var dir := mech.start_dash(float(settings_now.get("speed", 60.0)), float(settings_now.get("time", 0.5)))
			var at := mech.global_position + Vector3.UP * (1.0 if mech.is_flying() else 2.5) - dir * 2.0
			mech.countermeasure_used.emit("thrust", at, dir)
			show_effect(mech.get_parent(), "thrust", at, dir)
		"smoke":
			var radius := float(settings_now.get("radius", 14.0))
			var duration := float(settings_now.get("duration", 15.0))
			add_smoke(center, radius, duration)
			mech.countermeasure_used.emit("smoke", center, Vector3(radius, duration, 0.0))
			show_effect(mech.get_parent(), "smoke", center, Vector3(radius, duration, 0.0))


## Shows a countermeasure going off (on every machine): flares or a smoke screen at `at`, the
## Thruster firing, a side-blade slash or a shot stopped by a shield. `extra` is the flares' launch
## velocity, (radius, duration, 0) for smoke, the charge's direction for the Thruster, and
## (side, body yaw, reach) for a slash.
static func show_effect(parent: Node, what: String, at: Vector3, extra: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var effect := CountermeasureEffect.new()
	effect.setup(what, at, extra)
	parent.add_child(effect)
	effect.global_position = at
	match what:
		"flares":
			Sfx.play_at(parent, "flare_pop", at, 0.0, 1.0)
		"smoke":
			Sfx.play_at(parent, "smoke_puff", at, 0.0, 1.0)
		"thrust":
			Sfx.play_at(parent, "rocket_launch", at, 2.0, 0.7)
		"shield_hit":
			Sfx.play_at(parent, "flak_pop", at, -8.0, 1.6)
