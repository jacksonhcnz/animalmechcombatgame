class_name MechAnimator
extends RefCounted
## Procedural animation for one mech: walking, flapping, banking, limping and collapsing.
##
## It needs no animation files. Each limb has a pivot and a motion described in the mech's
## data file ("anim"), and the mech has an "animation" block with the tuning numbers.
## The result is applied by rotating the pivot nodes, so hitboxes move with the visible parts.
##
## Walking is driven by distance travelled, so the legs match the speed. A mech can instead have
## "gaits" (the lion: walk, trot and gallop), each a set of keyframed curves per limb, blended by
## speed; see _update_gaits. Damage changes the
## motion: a crippled limb moves weakly (a limp), a destroyed leg hangs, a destroyed wing droops,
## and a destroyed mech collapses.

const DEATH_TIME := 0.9
const STAND_TIME := 1.2
const CRIPPLED_FACTOR := 0.35
const FACTOR_RATE := 4.0
const DROOP_RATE := 2.5
const LOOK_RATE := 7.0
## How far a head tips up or down to follow the aim, unless its look block says otherwise.
const LOOK_PITCH_DEG := 40.0

## Vertical body bob in metres this frame. The cockpit camera follows a share of it.
var bob_y: float = 0.0
var stride_phase: float = 0.0
var flap_phase: float = 0.0

var _step_index: int = -1
var _last_stride: float = -1.0
var _flap_index: int = -1

var _mech: Mech
var _cfg: Dictionary
var _entries: Array[Dictionary] = []
var _parent_of: Dictionary = {}
var _leg_ids: Array[String] = []
var _factor: Dictionary = {}
var _droop: Dictionary = {}
var _walk_amp: float = 0.0
var _flap_amp: float = 0.45
var _perch: float = 0.0
## Melee strikes under way: mount id -> how far through the strike it is (0 to 1).
var _strikes: Dictionary = {}
var _flap_hz: float = 0.0
var _bank: float = 0.0
var _pitch: float = 0.0
## How far the body has risen into its standing posture, 0 (walking) to 1 (standing still).
var _stand: float = 0.0
var _roll: float = 0.0
var _yaw: float = 0.0
var _crouch: float = 0.0
var _idle_time: float = 0.0
## 1 while breathing normally, easing to 0 while scoped so the sniper view holds still.
var _breath: float = 1.0
var _death: float = 0.0
var _limp: float = 0.0
var _look_yaw: Dictionary = {}
var _look_pitch: Dictionary = {}
var _fall_peak: float = 0.0
var _land: float = 0.0
## Gaits: [{name, speed, stride_length, body}] from slowest to fastest, how much of each is in use
## now (they add up to 1), and how strongly the gait plays (0 standing still, 1 once moving).
var _gaits: Array = []
var _gait_w: Array[float] = []
var _gait_amp: float = 0.0
## This frame's gait rotation about x of each limb, so a paw can stay flat on the ground.
var _gait_x: Dictionary = {}
## Legs placed by inverse kinematics (an "ik" block on the upper leg): each foot is put where it
## should be on the ground and the leg's joints are worked out to reach it, so planted feet stay
## put. [{upper, lower, end, leg, knee, wrist, sole, front}] in the mech's rest coordinates.
var _ik: Array = []
## This frame's worked-out angles for the lower leg and paw of each IK leg, by part id.
var _ik_angle: Dictionary = {}


func _init(mech: Mech) -> void:
	_mech = mech
	_cfg = mech.def.get("animation", {})
	_flap_hz = float(_cfg.get("flap_hz", 0.0))
	# The lower legs and paws of legs placed by IK are animated too, though they have no motion of their own.
	var ik_parts := {}
	for part in mech.def["parts"]:
		var ik: Dictionary = part.get("anim", {}).get("ik", {})
		if not ik.is_empty():
			ik_parts[str(ik.get("lower", ""))] = true
			ik_parts[str(ik.get("end", ""))] = true
	for gait in _cfg.get("gaits", []):
		_gaits.append(gait)
		_gait_w.append(0.0)
	if not _gait_w.is_empty():
		_gait_w[0] = 1.0
	for part in mech.def["parts"]:
		var id: String = part["id"]
		if part.has("parent"):
			_parent_of[id] = part["parent"]
		var anim: Dictionary = part.get("anim", {})
		if ik_parts.has(id) or anim.has("walk") or anim.has("gait") or anim.has("ik") or anim.has("flap") or anim.has("aim") or anim.has("stabilize") or anim.has("look") or anim.has("strike"):
			_entries.append({
				"id": id,
				"pivot": mech.pivots[id],
				"walk": anim.get("walk", {}),
				"gait": anim.get("gait", {}),
				"ik": anim.get("ik", {}),
				"flap": anim.get("flap", {}),
				"aim": anim.get("aim", ""),
				"stabilize": float(anim.get("stabilize", 0.0)),
				"look": anim.get("look", {}),
				"strike": anim.get("strike", {}),
				"base_pos": mech.pivots[id].position,
				"last_pos": mech.pivots[id].position,
				"last": Vector3(INF, INF, INF),
			})
			_look_yaw[id] = 0.0
			_look_pitch[id] = 0.0
			_factor[id] = 1.0
			_droop[id] = 0.0
		if (anim.has("walk") or anim.has("gait") or anim.has("ik")) and part.get("kind", "") == "leg":
			_leg_ids.append(id)
	_setup_ik()


## Starts the strike animation of a melee mount (a claw swipe, a bite, a talon strike).
func start_strike(mount_id: String) -> void:
	_strikes[mount_id] = 0.0


## The pose of a strike `t` (0 to 1) of the way through: [rotation in degrees, how far forward it lunges 0..1].
## The limb draws back, snaps forward and eases home.
static func strike_pose(strike: Dictionary, t: float) -> Vector2:
	var windup := float(strike.get("windup_deg", 0.0))
	var hit := float(strike.get("deg", 0.0))
	if t < 0.3:
		return Vector2(lerpf(0.0, windup, _ease(t / 0.3)), 0.0)
	if t < 0.5:
		var u := _ease((t - 0.3) / 0.2)
		return Vector2(lerpf(windup, hit, u), u)
	var back := _ease((t - 0.5) / 0.5)
	return Vector2(lerpf(hit, 0.0, back), 1.0 - back)


static func _ease(x: float) -> float:
	var c := clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func update(delta: float) -> void:
	for mount_id in _strikes.keys():
		var length := _strike_time(mount_id)
		_strikes[mount_id] = float(_strikes[mount_id]) + delta / length
		if float(_strikes[mount_id]) >= 1.0:
			_strikes.erase(mount_id)
	_idle_time += delta
	if _mech.is_dead():
		_death = minf(1.0, _death + delta / DEATH_TIME)
	_update_factors(delta)
	if _mech.is_flying() and not _mech.landed:
		_update_flight(delta)
	else:
		_update_walk(delta)
	# A landed flyer stands up on its feet, a little higher than it flew.
	_perch = move_toward(_perch, 1.0 if _mech.landed else 0.0, 2.5 * delta)
	_update_stand(delta)
	# The body first: the legs reach for the ground from wherever it has put their hips.
	_apply_rig()
	_apply_parts(delta)


## One footfall clip each time the gait passes a step point (`steps_per_stride` of them a stride).
func _footstep_sound() -> void:
	var sounds: Dictionary = _mech.def.get("sounds", {})
	if not sounds.has("step") or _mech.get_parent() == null:
		return
	var count := maxi(1, int(sounds.get("steps_per_stride", 1)))
	var index := int(stride_phase * float(count))
	# The phase wraps from 1 back to 0 (or the other way when walking backwards), which counts as a
	# step point too: with one step a stride the index never changes by itself.
	var wrapped := absf(stride_phase - _last_stride) > 0.5
	var first := _last_stride < 0.0
	var stepped := index != _step_index or wrapped
	_step_index = index
	_last_stride = stride_phase
	if first or not stepped or _walk_amp < 0.2 or _mech.is_dead():
		return
	var pitch := 0.96 + 0.08 * float((index + 1) % 2)
	# A quiet perk (noise_mult below 1) lowers the footfall and the distance it carries.
	var quiet := float(_mech.def.get("noise_mult", 1.0))
	var loudness := lerpf(0.5, 1.0, _walk_amp) * quiet
	Sfx.play_at(_mech.get_parent(), str(sounds["step"]), _mech.global_position,
			float(sounds.get("step_db", 0.0)) - 6.0 + 6.0 * _walk_amp + linear_to_db(quiet), pitch, _mech.team, loudness)


## How strongly each limb moves, from 0 (disabled) to 1 (healthy), eased over time.
func _update_factors(delta: float) -> void:
	var limp_total := 0.0
	for entry in _entries:
		var id: String = entry["id"]
		var target := _limb_factor(id)
		_factor[id] = move_toward(_factor[id], target, FACTOR_RATE * delta)
		if _leg_ids.has(id):
			limp_total += 1.0 - target
	_limp = limp_total / float(_leg_ids.size()) if not _leg_ids.is_empty() else 0.0


## A limb is as weak as the weakest of itself and the limbs it hangs from.
func _limb_factor(part_id: String) -> float:
	var factor := 1.0
	var id := part_id
	while id != "":
		if _mech.damage.is_part_disabled(id):
			return 0.0
		if _mech.damage.is_crippled(id):
			factor = minf(factor, CRIPPLED_FACTOR)
		id = _parent_of.get(id, "")
	return factor


func _update_walk(delta: float) -> void:
	var velocity := _mech.velocity
	var flat := Vector2(velocity.x, velocity.z).length()
	var base_speed := float(_mech.def["base"]["speed"])
	if _mech.landed:
		base_speed = float(_mech.def.get("landing", {}).get("walk_speed", base_speed))
		_flap_amp = move_toward(_flap_amp, 0.0, 3.0 * delta)
	var moving := _mech.grounded() and not _mech.is_dead()
	var target := clampf(flat / base_speed, 0.0, 1.0) if moving else 0.0
	_walk_amp = move_toward(_walk_amp, target, 5.0 * delta)

	# Walking backwards runs the gait in reverse.
	var forward := -_mech.global_transform.basis.z
	var direction := -1.0 if velocity.dot(forward) < -0.25 * flat else 1.0
	var stride := float(_cfg.get("stride_length", 1.0))
	if not _gaits.is_empty():
		stride = _update_gaits(flat / base_speed if moving else 0.0, moving, delta)
	stride_phase = fposmod(stride_phase + direction * flat / stride * delta, 1.0)
	_footstep_sound()
	if not _gaits.is_empty():
		_gait_body(delta)
		return

	# The body rises and falls with each footfall (twice per full stride).
	bob_y = float(_cfg.get("bob_m", 0.0)) * _walk_amp * sin(stride_phase * TAU * 2.0)
	# Breathing. Scoped, the pilot holds still (the scope rides on the body), so it fades out.
	_breath = move_toward(_breath, 0.0 if _mech.sniping else 1.0, 2.0 * delta)
	bob_y += float(_cfg.get("idle_bob_m", 0.0)) * _breath * sin(_idle_time * 1.5)
	# A crippled leg makes the whole body rock from side to side.
	_roll = deg_to_rad(float(_cfg.get("limp_roll_deg", 0.0))) * _limp * _walk_amp * sin(stride_phase * TAU)
	# Prowling body motion (optional, used by the lion): the spine sways side to side, the
	# weight shifts over the planted feet, the shoulders rise and fall, and the body sinks low.
	_yaw = deg_to_rad(float(_cfg.get("sway_yaw_deg", 0.0))) * _walk_amp * sin(stride_phase * TAU + 0.6)
	_roll += deg_to_rad(float(_cfg.get("sway_roll_deg", 0.0))) * _walk_amp * sin(stride_phase * TAU + 1.6)
	_pitch = deg_to_rad(float(_cfg.get("sway_pitch_deg", 0.0))) * _walk_amp * sin(stride_phase * TAU * 2.0 + 0.8)
	_crouch = float(_cfg.get("stalk_drop_m", 0.0)) * _walk_amp
	# Landing from a jump or fall: the body dips, more the harder the landing, then recovers.
	if not _mech.grounded():
		_fall_peak = maxf(_fall_peak, -_mech.velocity.y)
	elif _fall_peak > 0.0:
		_land = clampf(_fall_peak / 15.0, 0.0, 1.0)
		_fall_peak = 0.0
	_land = move_toward(_land, 0.0, 3.0 * delta)
	_crouch += float(_cfg.get("land_dip_m", 0.0)) * _land


## Picks the gaits for this speed (a share of the mech's top speed: 1.5 when sprinting) and
## returns the stride length to use. Each gait has a "speed" it is fully used at; between two,
## the change happens over "blend" either side of halfway, so a lion walks, then trots, then gallops.
func _update_gaits(ratio: float, moving: bool, delta: float) -> float:
	var target: Array[float] = []
	target.resize(_gaits.size())
	target.fill(0.0)
	var index := 0
	var mix := 0.0
	for i in range(_gaits.size() - 1):
		var low := float(_gaits[i]["speed"])
		var high := float(_gaits[i + 1]["speed"])
		if ratio <= low:
			break
		index = i
		var mid := (low + high) * 0.5
		var width := maxf(0.01, float(_gaits[i + 1].get("blend", 0.1)))
		mix = _ease((ratio - mid) / width + 0.5)
		if ratio < high:
			break
		index = i + 1
		mix = 0.0
	target[index] = 1.0 - mix
	if index + 1 < target.size():
		target[index + 1] += mix
	var stride := 0.0
	for i in _gaits.size():
		_gait_w[i] = move_toward(_gait_w[i], target[i], 3.0 * delta)
	var total := 0.0
	for w in _gait_w:
		total += w
	for i in _gaits.size():
		_gait_w[i] /= maxf(total, 0.0001)
		stride += _gait_w[i] * float(_gaits[i]["stride_length"])
	# Standing still the gait fades out to the rest pose; it is fully in by a fifth of top speed.
	var amp_target := clampf(ratio / 0.2, 0.0, 1.0) if moving else 0.0
	_gait_amp = move_toward(_gait_amp, amp_target, 4.0 * delta)
	return maxf(stride, 0.1)


## The body's own motion from the gaits: rise and fall, pitch, roll, sway and how low it carries itself.
func _gait_body(delta: float) -> void:
	var body := {"bob": 0.0, "pitch": 0.0, "roll": 0.0, "yaw": 0.0, "drop": 0.0}
	for i in _gaits.size():
		if _gait_w[i] <= 0.0:
			continue
		var curves: Dictionary = _gaits[i].get("body", {})
		for key in body:
			var curve: Variant = curves.get(key)
			if curve is Array:
				body[key] += _gait_w[i] * sample_keys(curve, stride_phase)
			elif curve is float or curve is int:
				body[key] += _gait_w[i] * float(curve)
	bob_y = body["bob"] * _gait_amp
	_breath = move_toward(_breath, 0.0 if _mech.sniping else 1.0, 2.0 * delta)
	bob_y += float(_cfg.get("idle_bob_m", 0.0)) * _breath * sin(_idle_time * 1.5)
	_pitch = deg_to_rad(body["pitch"]) * _gait_amp
	_yaw = deg_to_rad(body["yaw"]) * _gait_amp
	_roll = deg_to_rad(body["roll"]) * _gait_amp + deg_to_rad(float(_cfg.get("limp_roll_deg", 0.0))) * _limp * _gait_amp * sin(stride_phase * TAU)
	_crouch = body["drop"] * _gait_amp
	if not _mech.grounded():
		_fall_peak = maxf(_fall_peak, -_mech.velocity.y)
	elif _fall_peak > 0.0:
		_land = clampf(_fall_peak / 15.0, 0.0, 1.0)
		_fall_peak = 0.0
	_land = move_toward(_land, 0.0, 3.0 * delta)
	_crouch += float(_cfg.get("land_dip_m", 0.0)) * _land


## The value of a looping keyframed curve at `t` (0 to 1): [[time, value], ...] in time order,
## joined by smooth (Catmull-Rom) curves that wrap round from the last key to the first.
static func sample_keys(keys: Array, t: float, smooth: bool = true) -> float:
	var n := keys.size()
	if n == 0:
		return 0.0
	if n == 1:
		return float(keys[0][1])
	t = fposmod(t, 1.0)
	var next := 0
	while next < n and float(keys[next][0]) <= t:
		next += 1
	var i1 := (next - 1 + n) % n
	var i2 := next % n
	var t1 := float(keys[i1][0])
	var t2 := float(keys[i2][0])
	var span := fposmod(t2 - t1, 1.0)
	if span <= 0.0:
		span = 1.0
	var u := fposmod(t - t1, 1.0) / span
	var p1 := float(keys[i1][1])
	var p2 := float(keys[i2][1])
	if not smooth:
		return lerpf(p1, p2, u)
	var p0 := float(keys[(i1 - 1 + n) % n][1])
	var p3 := float(keys[(i2 + 1) % n][1])
	# Tangents scaled to the neighbouring spans, so uneven key spacing does not overshoot much.
	var t0 := float(keys[(i1 - 1 + n) % n][0])
	var t3 := float(keys[(i2 + 1) % n][0])
	var before := maxf(fposmod(t1 - t0, 1.0), 0.0001)
	var after := maxf(fposmod(t3 - t2, 1.0), 0.0001)
	var m1 := (p2 - p0) / (before + span) * span
	var m2 := (p3 - p1) / (span + after) * span
	var u2 := u * u
	var u3 := u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p1 + (u3 - 2.0 * u2 + u) * m1 + (-2.0 * u3 + 3.0 * u2) * p2 + (u3 - u2) * m2


## A limb's motion from the gaits: rotation (radians) and position offset (metres). A channel is
## {"axis": "x"|"y"|"z"|"py"|"pz", "phase": when in the stride this limb's cycle starts (its
## foot touches down), "keys": [[time, value], ...]} (degrees, or metres for py and pz).
## "plant": [[time, weight], ...] turns a paw against the limb above it so it stays flat on the
## ground while it carries weight.
func _gait_motion(entry: Dictionary, factor: float) -> Array:
	var rotation := Vector3.ZERO
	var offset := Vector3.ZERO
	var gait: Dictionary = entry["gait"]
	var plant := 0.0
	for i in _gaits.size():
		var w := _gait_w[i]
		if w <= 0.0:
			continue
		var channels: Variant = gait.get(str(_gaits[i]["name"]), [])
		if not channels is Array:
			continue
		for channel: Dictionary in channels:
			var t := fposmod(stride_phase - float(channel.get("phase", 0.0)), 1.0)
			var value := sample_keys(channel.get("keys", []), t) * w
			match str(channel.get("axis", "x")):
				"x":
					rotation.x += deg_to_rad(value)
				"y":
					rotation.y += deg_to_rad(value)
				"z":
					rotation.z += deg_to_rad(value)
				"py":
					offset.y += value
				"pz":
					offset.z += value
			if channel.has("plant"):
				plant += sample_keys(channel["plant"], t, false) * w
	var scale := _gait_amp * factor
	rotation *= scale
	offset *= scale
	if plant > 0.0:
		var above := 0.0
		var id: String = _parent_of.get(entry["id"], "")
		while id != "":
			above += float(_gait_x.get(id, 0.0))
			id = _parent_of.get(id, "")
		rotation.x -= above * plant
	_gait_x[entry["id"]] = rotation.x
	return [rotation, offset]


## Reads the legs that place their feet by inverse kinematics.
func _setup_ik() -> void:
	var by_id := {}
	for part in _mech.def["parts"]:
		by_id[part["id"]] = part
	for part in _mech.def["parts"]:
		var ik: Dictionary = part.get("anim", {}).get("ik", {})
		if ik.is_empty() or not by_id.has(ik.get("lower", "")) or not by_id.has(ik.get("end", "")):
			continue
		var end: Dictionary = by_id[ik["end"]]
		var end_pos := _pivot_of(end)
		var size: Array = end.get("size", [0, 0, 0])
		_ik.append({
			"upper": part["id"], "lower": ik["lower"], "end": ik["end"], "leg": str(ik.get("leg", "")),
			"hip": _pivot_of(part), "knee": _pivot_of(by_id[ik["lower"]]), "wrist": end_pos,
			# How high the wrist sits above the ground when the paw is flat on it.
			"height": end_pos.y - (float(end["pos"][1]) - float(size[1]) * 0.5),
		})


static func _pivot_of(part: Dictionary) -> Vector3:
	var p: Array = part.get("anim", {}).get("pivot", part["pos"])
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


## Where a foot's wrist should be this frame, in the mech's own coordinates (ground at y 0), and
## how far its paw curls (degrees): each gait gives the foot a cycle of stance (on the ground,
## sliding back under the body exactly as fast as the mech moves, so it stays put) and swing (lifted
## and carried forward to the next footfall).
func _foot_target(leg: Dictionary) -> Array:
	var rest: Vector3 = leg["wrist"]
	var ground_y: float = leg["height"]
	var offset := Vector3.ZERO
	var curl := 0.0
	var front: bool = str(leg["leg"]).begins_with("f")
	for i in _gaits.size():
		var w := _gait_w[i]
		if w <= 0.0:
			continue
		var cfg: Dictionary = _gaits[i].get("legs", {})
		if cfg.is_empty():
			continue
		var duty := clampf(float(cfg.get("duty_front" if front else "duty_hind", cfg.get("duty", 0.6))), 0.05, 0.95)
		var reach := duty * float(_gaits[i]["stride_length"])
		var t := fposmod(stride_phase - float(cfg.get("touchdown", {}).get(leg["leg"], 0.0)), 1.0)
		var shift := float(cfg.get("reach_front" if front else "reach_hind", 0.0))
		var lift := float(cfg.get("lift_front" if front else "lift_hind", cfg.get("lift", 0.4)))
		var z := 0.0
		var y := 0.0
		var c := 0.0
		if t < duty:
			# On the ground: from in front of the hip to behind it, at the body's speed.
			z = -reach * 0.5 + reach * (t / duty)
		else:
			var u := (t - duty) / (1.0 - duty)
			# Lifted quickly, carried forward, and set down gently in front.
			z = reach * 0.5 - reach * _ease(u)
			y = lift * pow(sin(PI * pow(u, 0.8)), 1.2)
			c = sample_keys(cfg.get("curl_front" if front else "curl_hind", [[0.0, 0.0]]), u)
		offset += Vector3(0.0, y, z + shift) * w
		curl += c * w
	offset *= _gait_amp
	curl *= _gait_amp
	return [Vector3(rest.x, ground_y + offset.y, rest.z + offset.z), curl]


## Works out a leg's joint angles (about x) so its wrist reaches the foot target: a two-bone
## solution in the leg's side plane, bending the same way the leg is built to bend. The paw is
## kept flat on the ground, or curled while the foot swings. Returns the upper leg's angle.
func _solve_leg(leg: Dictionary, upper: Node3D, factor: float) -> float:
	var parent := upper.get_parent() as Node3D
	if parent == null or not parent.is_inside_tree() or not _mech.is_inside_tree():
		return 0.0
	var target_info := _foot_target(leg)
	var target_mech: Vector3 = target_info[0]
	var to_parent := parent.global_transform.affine_inverse() * _mech.global_transform
	var target: Vector3 = to_parent * target_mech
	var hip: Vector3 = upper.position
	var knee0: Vector3 = hip + (leg["knee"] - leg["hip"])
	var wrist0: Vector3 = hip + (leg["wrist"] - leg["hip"])
	var a := Vector2(knee0.z - hip.z, knee0.y - hip.y)
	var b := Vector2(wrist0.z - knee0.z, wrist0.y - knee0.y)
	var l1 := a.length()
	var l2 := b.length()
	var to_target := Vector2(target.z - hip.z, target.y - hip.y)
	var d := clampf(to_target.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.01)
	# Angles measured as rotations about x: a vector (y, z) turned by t has angle atan2(z, y) + t.
	var rest_wrist := Vector2(wrist0.z - hip.z, wrist0.y - hip.y)
	var bend := signf(wrapf(_angle_of(a) - _angle_of(rest_wrist), -PI, PI))
	if bend == 0.0:
		bend = 1.0
	var inner := acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
	var knee_angle := _angle_of(to_target) + bend * inner
	var t1 := wrapf(knee_angle - _angle_of(a), -PI, PI)
	var knee := Vector2(hip.z, hip.y) + _turn(a, t1)
	var lower_dir := Vector2(target.z, target.y) - knee
	var t2 := wrapf(_angle_of(lower_dir) - _angle_of(b) - t1, -PI, PI)
	# The paw: flat on the ground (against the tilt of everything above it) or curled in the swing.
	var tilt := (_mech.global_transform.basis.inverse() * parent.global_transform.basis).get_euler().x
	var t3 := deg_to_rad(float(target_info[1])) - tilt - t1 - t2
	_ik_angle[leg["lower"]] = t2 * factor
	_ik_angle[leg["end"]] = wrapf(t3, -PI, PI) * factor
	return t1 * factor


## The angle of a side-plane vector (z, y) as a rotation about x.
static func _angle_of(v: Vector2) -> float:
	return atan2(v.x, v.y)


## A side-plane vector (z, y) turned by `t` about x.
static func _turn(v: Vector2, t: float) -> Vector2:
	var y := v.y * cos(t) - v.x * sin(t)
	var z := v.y * sin(t) + v.x * cos(t)
	return Vector2(z, y)


func _update_flight(delta: float) -> void:
	# The whole body pitches and banks as a plane now, so the wings only flap: hard in a climb, easy in a dive.
	var climb := clampf(sin(_mech.flight_pitch) / sin(deg_to_rad(Points.flight("max_pitch_deg"))), -1.0, 1.0)
	var climbing := maxf(climb, 0.0)
	var descending := maxf(-climb, 0.0)

	var hz_target := lerpf(float(_cfg["flap_hz"]), float(_cfg["flap_hz_climb"]), climbing)
	_flap_hz = move_toward(_flap_hz, hz_target, 3.0 * delta)
	flap_phase = fposmod(flap_phase + _flap_hz * delta, 1.0)
	var wrapped := _flap_hz > 0.0 and flap_phase < _flap_hz * delta
	if wrapped and _mech.get_parent() != null:
		Sfx.play_at(_mech.get_parent(), str(_mech.def.get("sounds", {}).get("flap", "")), _mech.global_position, -4.0 + 4.0 * _flap_amp, 1.0, _mech.team)
	# Flap hard to climb, ease off to glide down.
	var amp_target := lerpf(0.45, 1.0, climbing) - 0.25 * descending
	_flap_amp = move_toward(_flap_amp, amp_target, 3.0 * delta)

	_walk_amp = move_toward(_walk_amp, 0.0, 5.0 * delta)
	bob_y = float(_cfg["hover_bob_m"]) * _flap_amp * sin(flap_phase * TAU)
	# Turning right banks right (right side down, a negative roll).
	_bank = 0.0
	_pitch = 0.0
	_roll = 0.0
	_yaw = 0.0
	_crouch = 0.0


## How long a strike on this mount lasts, from the first part that animates it.
func _strike_time(mount_id: String) -> float:
	for entry in _entries:
		var strike: Dictionary = entry["strike"]
		if not strike.is_empty() and strike["mount"] == mount_id:
			return maxf(0.1, float(strike.get("time", 0.45)))
	return 0.45


func _apply_parts(delta: float) -> void:
	var alive := 1.0 - _death
	for entry in _entries:
		var id: String = entry["id"]
		var factor: float = _factor[id]
		var rotation := Vector3.ZERO

		var walk: Dictionary = entry["walk"]
		var gait_offset := Vector3.ZERO
		if not (entry["ik"] as Dictionary).is_empty() and not _gaits.is_empty():
			for leg: Dictionary in _ik:
				if leg["upper"] == id:
					rotation.x += _solve_leg(leg, entry["pivot"], factor) * alive
		elif _ik_angle.has(id):
			rotation.x += float(_ik_angle[id]) * alive
		if not (entry["gait"] as Dictionary).is_empty():
			var motion := _gait_motion(entry, factor)
			rotation += motion[0] * alive
			gait_offset = motion[1] * alive
		elif not walk.is_empty():
			rotation[_axis_index(walk)] += _motion_angle(walk, stride_phase, _walk_amp, factor) * alive

		var flap: Dictionary = entry["flap"]
		if not flap.is_empty():
			# A destroyed (or dead) wing droops instead of flapping.
			var droop_target := 1.0 if (_death > 0.0 or _limb_factor(id) <= 0.0 or _mech.landed) else 0.0
			_droop[id] = move_toward(_droop[id], droop_target, DROOP_RATE * delta)
			var live := _motion_angle(flap, flap_phase, _flap_amp, factor)
			var drooped := deg_to_rad(float(flap.get("droop_deg", 0.0)))
			rotation[_axis_index(flap)] += lerpf(live, drooped, _droop[id])

		# A melee strike: the limb draws back, snaps forward and settles, lunging a little as it hits.
		var strike: Dictionary = entry["strike"]
		var lunge := Vector3.ZERO
		if not strike.is_empty() and _strikes.has(strike["mount"]):
			var pose := strike_pose(strike, float(_strikes[strike["mount"]]))
			rotation[_axis_index(strike)] += deg_to_rad(pose.x) * alive * factor
			if strike.has("lunge"):
				var v: Array = strike["lunge"]
				lunge = Vector3(float(v[0]), float(v[1]), float(v[2])) * pose.y * alive * factor
		lunge += gait_offset
		if entry["base_pos"] + lunge != entry["last_pos"]:
			entry["last_pos"] = entry["base_pos"] + lunge
			entry["pivot"].position = entry["last_pos"]

		# Looking: the head (and neck) turn towards where the pilot is aiming, but only as far
		# as the anatomy allows. Past that limit the aim carries on and the head stays put.
		var look: Dictionary = entry["look"]
		if not look.is_empty():
			var limit := deg_to_rad(float(look["turn_deg"]))
			var share := float(look.get("share", 1.0))
			var rate := float(look.get("speed", LOOK_RATE)) * delta
			_look_yaw[id] = move_toward(_look_yaw[id], clampf(_mech.aim_yaw, -limit, limit) * share, rate)
			# The head tips up and down only so far (pitch_deg); the guns and the view go further.
			var tilt := deg_to_rad(float(look.get("pitch_deg", LOOK_PITCH_DEG)))
			_look_pitch[id] = move_toward(_look_pitch[id], clampf(_mech.aim_pitch, -tilt, tilt) * share, rate)
			rotation.y += _look_yaw[id] * alive
			rotation.x += _look_pitch[id] * alive

		# A stabilised part (a bird's neck) turns against the body's pitch, so the head stays level.
		# The neck keeps the head level against the body pitching, whether that is the rig or a plane's whole body.
		var body_pitch := _mech.flight_pitch if _mech.is_flying() else 0.0
		rotation.x -= (_pitch + body_pitch + stand_pitch()) * float(entry["stabilize"]) * alive

		# Gimbal parts follow where the pilot is aiming, and freeze when destroyed.
		match entry["aim"]:
			"yaw":
				rotation.y += _mech.aim_yaw * factor
			"pitch":
				rotation.x += _mech.aim_pitch * factor

		# Setting a transform wakes up the hitboxes riding on it, so only touch parts that moved.
		if rotation != entry["last"]:
			entry["last"] = rotation
			entry["pivot"].rotation = rotation


## Upright mechs straighten up when they stop and lean forward again to move.
func _update_stand(delta: float) -> void:
	var standing := not _mech.is_dead() and not _mech.is_flying() and _mech.grounded() \
		and Vector2(_mech.velocity.x, _mech.velocity.z).length() < 0.5
	_stand = move_toward(_stand, 1.0 if standing else 0.0, delta / STAND_TIME)
	if _mech.body_rig != null:
		_mech.body_rig.rotation.x = stand_pitch()


## The body's nose-up tilt, in radians, from the standing posture.
func stand_pitch() -> float:
	var eased := _stand * _stand * (3.0 - 2.0 * _stand)
	return deg_to_rad(float(_cfg.get("stand_pitch_deg", 0.0))) * eased


func _apply_rig() -> void:
	var collapse := _death * _death * (3.0 - 2.0 * _death)
	bob_y *= 1.0 - collapse
	var rig_y := bob_y - _crouch * (1.0 - collapse) - float(_cfg.get("collapse_m", 0.0)) * collapse + float(_cfg.get("perch_lift_m", 0.0)) * _perch
	var rig_rotation := Vector3(
		_pitch + deg_to_rad(float(_cfg.get("death_pitch_deg", 0.0))) * collapse,
		_yaw * (1.0 - collapse),
		_roll + deg_to_rad(float(_cfg.get("death_roll_deg", 0.0))) * collapse
	)
	if rig_y != _mech.rig.position.y:
		_mech.rig.position.y = rig_y
	if rig_rotation != _mech.rig.rotation:
		_mech.rig.rotation = rig_rotation


## Angle in radians of one motion at a point in the cycle.
static func _motion_angle(motion: Dictionary, cycle: float, amplitude: float, factor: float) -> float:
	var wave := sin(TAU * (cycle + float(motion.get("phase", 0.0))))
	# "rectify" keeps only the positive half of the wave: a limb that folds and then straightens,
	# like a knee bending to lift the foot during the swing, and never bends the other way.
	if motion.get("rectify", false):
		wave = maxf(wave, 0.0)
	var swing := float(motion["deg"]) * amplitude * wave
	return deg_to_rad((float(motion.get("offset_deg", 0.0)) + swing) * factor)


static func _axis_index(motion: Dictionary) -> int:
	return ["x", "y", "z"].find(motion["axis"])
