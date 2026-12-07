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
##
## Weight (_update_weight): springs carry the slow body motions, so they overshoot a little and
## settle instead of snapping. The body leans forward to speed up and sits back to brake, banks
## into turns, sinks when crouching, pushes off and tucks its legs in a jump, reaches for the
## ground as it falls, and absorbs the landing. Parts with a "follow" block (tails, necks) swing
## out in turns and flick on jumps and landings, then settle. A melee strike puts the body
## behind it. The numbers are in the mech's "animation" block; WEIGHT_DEFAULTS has the rest.

## Tuning for the weight motions, used where a mech's "animation" block doesn't set its own.
const WEIGHT_DEFAULTS := {
	# Lean: degrees of nose-down per m/s² of forward acceleration (nose up when braking), at most.
	"lean_accel_deg": 0.22, "lean_max_deg": 6.0,
	# Bank into turns: a share of the angle a bike would lean at, at most.
	"bank_share": 0.55, "bank_max_deg": 8.0,
	# Braking sits the body back down this far at the hardest stop.
	"brake_sit_m": 0.2,
	# Crouching: how far the body sinks, how it pitches (degrees, nose up positive), and how high
	# the feet lift when crouch-walking (a share of normal).
	"crouch_drop_m": 0.8, "crouch_pitch_deg": -3.0, "crouch_lift": 0.55,
	# Jumping: how high the feet tuck up, how far the nose lifts as it pushes off.
	"jump_tuck_m": 0.9, "jump_pitch_deg": 6.0,
	# Landing: metres of dip per m/s of fall speed (land_dip_m is the most), and nose-down kick.
	"land_dip_per_ms": 0.05, "land_pitch_deg": 4.0,
	# Melee: the body lunges this far forward (metres) and pitches this much (degrees) as it hits.
	"strike_lunge_m": 0.45, "strike_pitch_deg": -4.0,
	# A driven melee lunge, on top of that kick: the body sinks (gather, metres) as the limb winds
	# up, then carries forward (reach, metres) through the hit and back. It twists (yaw, degrees,
	# left positive) to cock the blow and then into it, and rolls (degrees) into the hit.
	"strike_gather_m": 0.0, "strike_reach_m": 0.0, "strike_twist_windup_deg": 0.0,
	"strike_twist_hit_deg": 0.0, "strike_roll_deg": 0.0,
	# The springs: how quickly (Hz) and how bouncily (damping, 1 = no overshoot) the body settles.
	"lean_hz": 2.0, "lean_damping": 0.55, "posture_hz": 2.6, "posture_damping": 0.42,
}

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
## How far the body has sunk (negative) or risen from its posture: crouching, landing, braking.
## The cockpit camera and the aim follow all of it.
var posture_y: float = 0.0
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

## A spring that follows a target: it lags, overshoots a little and settles, giving motion weight.
class Spring:
	var x: float = 0.0
	var v: float = 0.0
	var hz: float
	var damping: float

	func _init(frequency: float, damping_ratio: float) -> void:
		hz = frequency
		damping = damping_ratio

	func step(target: float, delta: float) -> float:
		var w := TAU * hz
		# Small steps, so a long frame can't make it blow up.
		var steps := maxi(1, ceili(delta / 0.01))
		var dt := delta / float(steps)
		for i in steps:
			v += (w * w * (target - x) - 2.0 * damping * w * v) * dt
			x += v * dt
		return x

## The weight springs and what drives them.
var _lean_pitch: Spring
var _lean_roll: Spring
var _posture: Spring
var _posture_pitch: Spring
var _lunge: Spring
var _twist: Spring
var _speed_prev: float = 0.0
var _yaw_prev: float = INF
var _accel: float = 0.0
var _turn_rate: float = 0.0
var _vy_prev: float = 0.0
## 0 standing up, 1 fully crouched.
var _crouch_amount: float = 0.0
## Jumping: how far into the airborne pose (0 to 1), how long since leaving the ground, and the
## height the ground was at.
var _air: float = 0.0
var _air_time: float = 0.0
var _ground_y: float = 0.0
var _was_grounded: bool = true
## Each part with a "follow" block: its yaw and pitch springs, by part id.
var _follow_yaw: Dictionary = {}
var _follow_pitch: Dictionary = {}
var _strike_kicked: Dictionary = {}
var _strike_roll: float = 0.0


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
		if ik_parts.has(id) or anim.has("walk") or anim.has("gait") or anim.has("ik") or anim.has("flap") or anim.has("aim") or anim.has("stabilize") or anim.has("look") or anim.has("strike") or anim.has("follow"):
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
				"follow": anim.get("follow", {}),
				"base_pos": mech.pivots[id].position,
				"last_pos": mech.pivots[id].position,
				"last": Vector3(INF, INF, INF),
			})
			_look_yaw[id] = 0.0
			_look_pitch[id] = 0.0
			_factor[id] = 1.0
			_droop[id] = 0.0
		var follow: Dictionary = anim.get("follow", {})
		if not follow.is_empty():
			var hz := float(follow.get("hz", 1.6))
			var damping := float(follow.get("damping", 0.35))
			_follow_yaw[id] = Spring.new(hz, damping)
			_follow_pitch[id] = Spring.new(hz, damping)
		if (anim.has("walk") or anim.has("gait") or anim.has("ik")) and part.get("kind", "") == "leg":
			_leg_ids.append(id)
	_setup_ik()
	_lean_pitch = Spring.new(weight("lean_hz"), weight("lean_damping"))
	_lean_roll = Spring.new(weight("lean_hz"), weight("lean_damping"))
	_posture = Spring.new(weight("posture_hz"), weight("posture_damping"))
	_posture_pitch = Spring.new(weight("posture_hz"), weight("posture_damping"))
	_lunge = Spring.new(3.0, 0.5)
	_twist = Spring.new(weight("posture_hz"), 0.5)


## A weight tuning number: the mech's own, or the default.
func weight(key: String) -> float:
	return float(_cfg.get(key, WEIGHT_DEFAULTS[key]))


## Starts the strike animation of a melee mount (a claw swipe, a bite, a talon strike).
func start_strike(mount_id: String) -> void:
	_strikes[mount_id] = 0.0
	_strike_kicked.erase(mount_id)


## The pose of a strike `t` (0 to 1) of the way through: [rotation in degrees, how far forward it lunges 0..1].
## The limb draws back, snaps forward and eases home.
## It gathers slowly (easing in and out), snaps through fast and a little past the hit, holds a
## beat, then recovers with a small settle past rest.
static func strike_pose(strike: Dictionary, t: float) -> Vector2:
	var w := strike_weights(t)
	return Vector2(float(strike.get("windup_deg", 0.0)) * w.x + float(strike.get("deg", 0.0)) * w.y, w.z)


## How much of the wind-up pose and of the hit pose a strike `t` (0 to 1) of the way through
## shows, and how far it lunges (0 to 1): [wind-up share, hit share, lunge]. A pose is
## wind-up * x + hit * y, whether the poses are one angle or a rotation on every axis.
static func strike_weights(t: float) -> Vector3:
	if t < 0.32:
		return Vector3(_ease(t / 0.32), 0.0, 0.0)
	if t < 0.44:
		# The snap: fast out of the wind-up, overshooting the hit by a tenth.
		var out := 1.0 - pow(1.0 - (t - 0.32) / 0.12, 3.0)
		return Vector3(1.0 - 1.1 * out, 1.1 * out, out)
	if t < 0.52:
		var e := _ease((t - 0.44) / 0.08)
		return Vector3(-0.1 * (1.0 - e), 1.1 * (1.0 - e) + e, 1.0)
	var back := (t - 0.52) / 0.48
	# Recovery: home, a touch past it, and settle.
	var settle := sin(back * PI) * 0.06 * (1.0 - back)
	return Vector3(0.0, 1.0 - _ease(back) - settle, 1.0 - _ease(back))


## A strike pose as a rotation in degrees: "windup_deg" and "deg" are one angle (about "axis")
## or [x, y, z].
static func strike_rotation(strike: Dictionary, t: float) -> Vector3:
	if strike.has("keys"):
		return key_vector(strike["keys"], t, "deg")
	var w := strike_weights(t)
	return _strike_vector(strike, "windup_deg") * w.x + _strike_vector(strike, "deg") * w.y


static func _strike_vector(strike: Dictionary, key: String) -> Vector3:
	var value: Variant = strike.get(key, 0.0)
	if value is Array:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	var v := Vector3.ZERO
	v[["x", "y", "z"].find(str(strike.get("axis", "x")))] = float(value)
	return v


## A keyed strike's value `field` at `t` (0 to 1). Keys are poses at set moments,
## [{"t": 0.3, "deg": [x, y, z], ...}, ...] in order; the strike starts and ends at rest (every
## value 0). Moving into a key eases in and out, or snaps (fast, then slowing) with "ease": "snap".
static func key_vector(keys: Array, t: float, field: String) -> Vector3:
	var span := _key_span(keys, t)
	return _key_vec(span[0], field).lerp(_key_vec(span[1], field), span[2])


static func key_number(keys: Array, t: float, field: String) -> float:
	var span := _key_span(keys, t)
	return lerpf(float(span[0].get(field, 0.0)), float(span[1].get(field, 0.0)), span[2])


## [key before, key after, eased share between them] for `t`.
static func _key_span(keys: Array, t: float) -> Array:
	var before: Dictionary = {"t": 0.0}
	for key: Dictionary in keys:
		if t < float(key["t"]):
			var u := (t - float(before["t"])) / maxf(float(key["t"]) - float(before["t"]), 0.001)
			return [before, key, _key_ease(key, u)]
		before = key
	var rest := {"t": 1.0}
	var u := (t - float(before["t"])) / maxf(1.0 - float(before["t"]), 0.001)
	return [before, rest, _ease(clampf(u, 0.0, 1.0))]


static func _key_ease(key: Dictionary, u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	if key.get("ease", "") == "snap":
		return 1.0 - pow(1.0 - u, 3.0)
	return _ease(u)


static func _key_vec(key: Dictionary, field: String) -> Vector3:
	var v: Variant = key.get(field, null)
	if v is Array:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


## When a strike lands (0 to 1): the first key marked "hit", or the snap of a plain strike.
static func strike_hit_time(strike: Dictionary) -> float:
	for key: Dictionary in strike.get("keys", []):
		if bool(key.get("hit", false)):
			return float(key["t"])
	return 0.32


## How far a strike's pivot is lunged (0 to 1) at `t`: a key's "lunge" share, or the snap.
static func strike_reach(strike: Dictionary, t: float) -> float:
	if strike.has("keys"):
		return key_number(strike["keys"], t, "lunge")
	return strike_weights(t).z


## How far a leg's foot planting is let go (0 to 1) while that leg strikes: the leg lifts off
## the ground for the blow and settles back as it recovers. Only for strikes with "lift_leg".
func _strike_lift(upper_id: String) -> float:
	for entry in _entries:
		if entry["id"] != upper_id:
			continue
		var strike: Dictionary = entry["strike"]
		if strike.is_empty() or not bool(strike.get("lift_leg", false)) or not _strikes.has(strike["mount"]):
			return 0.0
		var t := float(_strikes[strike["mount"]])
		var up := 0.2
		var down := 0.52
		if strike.has("keys") and not strike["keys"].is_empty():
			up = float(strike["keys"][0]["t"])
			down = float(strike["keys"][-1]["t"])
		if t < down:
			return _ease(t / up)
		return 1.0 - _ease((t - down) / (1.0 - down))
	return 0.0


static func _ease(x: float) -> float:
	var c := clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func update(delta: float) -> void:
	for mount_id in _strikes.keys():
		var length := _strike_time(mount_id)
		_strikes[mount_id] = float(_strikes[mount_id]) + delta / length
		if float(_strikes[mount_id]) >= 1.0:
			_strikes.erase(mount_id)
			_strike_kicked.erase(mount_id)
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
	_update_weight(delta)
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


## The weight motions (see the class notes), each through its spring.
func _update_weight(delta: float) -> void:
	var on_ground := not _mech.is_flying() or _mech.landed
	var alive := not _mech.is_dead()
	var grounded := _mech.grounded()
	# Forward speed and how fast it is changing, and how fast the mech is turning, smoothed.
	var forward := -_mech.global_transform.basis.z
	var speed := Vector3(_mech.velocity.x, 0.0, _mech.velocity.z).dot(Vector3(forward.x, 0.0, forward.z).normalized())
	var yaw := _mech.global_rotation.y
	if delta > 0.0:
		var accel := (speed - _speed_prev) / delta if grounded else 0.0
		_accel = lerpf(_accel, clampf(accel, -60.0, 60.0), clampf(delta * 8.0, 0.0, 1.0))
		var turn := wrapf(yaw - _yaw_prev, -PI, PI) / delta if _yaw_prev != INF else 0.0
		_turn_rate = lerpf(_turn_rate, clampf(turn, -6.0, 6.0), clampf(delta * 8.0, 0.0, 1.0))
	_speed_prev = speed
	_yaw_prev = yaw
	# Leaning: nose down to speed up, up to brake; banked into turns like a runner.
	var lean_max := deg_to_rad(weight("lean_max_deg"))
	var pitch_target := clampf(-deg_to_rad(weight("lean_accel_deg")) * _accel, -lean_max, lean_max)
	var bank_max := deg_to_rad(weight("bank_max_deg"))
	var bank_target := clampf(atan(_turn_rate * speed / 9.8) * weight("bank_share"), -bank_max, bank_max)
	# Scoped, the pilot holds still (the scope may ride on the tail), so the body and tail settle.
	var calm := _mech.sniping
	if not (on_ground and alive and grounded) or calm:
		pitch_target = 0.0
		bank_target = 0.0
	_lean_pitch.step(pitch_target, delta)
	_lean_roll.step(bank_target, delta)
	# Crouching, braking and landing set how low the body carries itself.
	var crouched := _mech.crouching and on_ground and alive
	_crouch_amount = move_toward(_crouch_amount, 1.0 if crouched else 0.0, 4.0 * delta)
	var crouch_ease := _ease(_crouch_amount)
	var braking := clampf(-_accel / 25.0, 0.0, 1.0) if grounded else 0.0
	var posture_target := -weight("crouch_drop_m") * crouch_ease - weight("brake_sit_m") * braking
	var posture_pitch_target := deg_to_rad(weight("crouch_pitch_deg")) * crouch_ease
	# Jumping and landing: a push off the ground, and a dip that absorbs the landing.
	if grounded:
		if not _was_grounded:
			var fall := maxf(0.0, -_vy_prev)
			var dip := minf(fall * weight("land_dip_per_ms"), float(_cfg.get("land_dip_m", 0.6)))
			_posture.v -= dip * TAU * weight("posture_hz") * 1.2
			_posture_pitch.v -= deg_to_rad(weight("land_pitch_deg")) * clampf(fall / 12.0, 0.0, 1.0) * TAU * 1.5
			for id in _follow_pitch:
				(_follow_pitch[id] as Spring).v += fall * 0.06
		_ground_y = _mech.global_position.y
		_air_time = 0.0
	else:
		if _was_grounded and _mech.velocity.y > 1.0:
			_posture_pitch.v += deg_to_rad(weight("jump_pitch_deg")) * TAU * 1.2
			for id in _follow_pitch:
				(_follow_pitch[id] as Spring).v -= _mech.velocity.y * 0.05
		_air_time += delta
	_was_grounded = grounded
	_vy_prev = _mech.velocity.y
	var airborne := on_ground and not grounded and not _mech.landed and alive and _air_time > 0.06
	_air = move_toward(_air, 1.0 if airborne else 0.0, (7.0 if airborne else 12.0) * delta)
	# A driven melee lunge: gather, carry forward through the hit, twist and roll into it.
	var reach := 0.0
	var twist := 0.0
	var strike_roll := 0.0
	if alive and on_ground and not _strikes.is_empty():
		var st := float(_strikes.values()[0])
		var body: Array = _cfg.get("strike_body", [])
		if not body.is_empty():
			# Keyed: the body's own poses through the strike.
			posture_target -= key_number(body, st, "drop_m")
			posture_pitch_target += deg_to_rad(key_number(body, st, "pitch_deg"))
			reach = -key_number(body, st, "reach_m")
			twist = deg_to_rad(key_number(body, st, "twist_deg"))
			strike_roll = deg_to_rad(key_number(body, st, "roll_deg"))
		else:
			var w := strike_weights(st)
			posture_target -= weight("strike_gather_m") * maxf(w.x, 0.0)
			reach = -weight("strike_reach_m") * w.z
			twist = deg_to_rad(weight("strike_twist_windup_deg") * w.x + weight("strike_twist_hit_deg") * w.y)
			strike_roll = deg_to_rad(weight("strike_roll_deg")) * w.y
	_posture.step(posture_target if on_ground else 0.0, delta)
	_posture_pitch.step(posture_pitch_target if on_ground else 0.0, delta)
	_lunge.step(reach, delta)
	_twist.step(twist, delta)
	_strike_roll = strike_roll
	posture_y = _posture.x
	# Followers (tails, necks): swing out of turns, flick with jumps and landings.
	for entry in _entries:
		var follow: Dictionary = entry["follow"]
		if follow.is_empty():
			continue
		var id: String = entry["id"]
		var yaw_target := 0.0 if calm else deg_to_rad(float(follow.get("turn", 0.0))) * _turn_rate * clampf(absf(speed) / 6.0 + 0.4, 0.0, 1.5)
		var pitch_target_part := deg_to_rad(float(follow.get("rise", 0.0))) * clampf(_mech.velocity.y, -20.0, 20.0) if not grounded else 0.0
		pitch_target_part += deg_to_rad(float(follow.get("crouch", 0.0))) * crouch_ease
		(_follow_yaw[id] as Spring).step(yaw_target, delta)
		(_follow_pitch[id] as Spring).step(pitch_target_part, delta)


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
			# How high the wrist sits above the ground when the paw is flat on it (or as the leg says).
			"height": float(ik["height"]) if ik.has("height") else end_pos.y - (float(end["pos"][1]) - float(size[1]) * 0.5),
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
		lift *= lerpf(1.0, weight("crouch_lift"), _ease(_crouch_amount))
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
	var target := Vector3(rest.x, ground_y + offset.y, rest.z + offset.z)
	if _air > 0.0:
		# In the air: feet tucked up under the body, reaching down for the ground as it comes back.
		var height := maxf(0.0, _mech.global_position.y - _ground_y)
		var reach := clampf(1.0 - height / 3.0, 0.0, 1.0) if _mech.velocity.y < 0.0 else 0.0
		var tucked := Vector3(rest.x, ground_y + weight("jump_tuck_m"), rest.z + (0.35 if front else -0.25))
		var reaching := Vector3(rest.x, ground_y - height, rest.z + (-0.4 if front else 0.2))
		var air_target := tucked.lerp(reaching, _ease(reach))
		var a := _ease(_air)
		target = target.lerp(air_target, a)
		curl = lerpf(curl, -25.0 * (1.0 - reach), a)
	return [target, curl]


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
	# A leg that strikes lets go of the ground and swings from its built pose.
	var held := 1.0 - _strike_lift(leg["upper"])
	_ik_angle[leg["lower"]] = t2 * factor * held
	_ik_angle[leg["end"]] = wrapf(t3, -PI, PI) * factor * held
	return t1 * factor * held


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
		elif walk.has("plant_length"):
			rotation[_axis_index(walk)] += _planted_angle(walk) * _walk_amp * factor * alive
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
			var strike_t := float(_strikes[strike["mount"]])
			var reach := strike_reach(strike, strike_t)
			# The body goes in behind the blow, once per strike, as it snaps through.
			if strike_t >= strike_hit_time(strike) and not _strike_kicked.has(strike["mount"]):
				_strike_kicked[strike["mount"]] = true
				_lunge.v -= weight("strike_lunge_m") * TAU * 3.0
				_posture_pitch.v += deg_to_rad(weight("strike_pitch_deg")) * TAU * 2.0
			var turn := strike_rotation(strike, strike_t)
			rotation += Vector3(deg_to_rad(turn.x), deg_to_rad(turn.y), deg_to_rad(turn.z)) * alive * factor
			if strike.has("lunge"):
				var v: Array = strike["lunge"]
				lunge = Vector3(float(v[0]), float(v[1]), float(v[2])) * reach * alive * factor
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

		# Followers lag behind turns and jumps (see _update_weight).
		if _follow_yaw.has(id):
			rotation.y += (_follow_yaw[id] as Spring).x * alive * factor
			rotation.x += (_follow_pitch[id] as Spring).x * alive * factor

		# A stabilised part (a bird's neck) turns against the body's pitch, so the head stays level.
		# The neck keeps the head level against the body pitching, whether that is the rig or a plane's whole body.
		var body_pitch := _mech.flight_pitch if _mech.is_flying() else 0.0
		rotation.x -= (_pitch + body_pitch + stand_pitch() + _lean_pitch.x + _posture_pitch.x) * float(entry["stabilize"]) * alive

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
		and Vector2(_mech.velocity.x, _mech.velocity.z).length() < 0.5 and not _mech.crouching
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
	var living := 1.0 - collapse
	posture_y = _posture.x * living
	var rig_y := bob_y - _crouch * living + posture_y - float(_cfg.get("collapse_m", 0.0)) * collapse + float(_cfg.get("perch_lift_m", 0.0)) * _perch
	var rig_rotation := Vector3(
		_pitch + (_lean_pitch.x + _posture_pitch.x) * living + deg_to_rad(float(_cfg.get("death_pitch_deg", 0.0))) * collapse,
		_yaw * living + _twist.x * living,
		_roll + (_lean_roll.x + _strike_roll) * living + deg_to_rad(float(_cfg.get("death_roll_deg", 0.0))) * collapse
	)
	if rig_y != _mech.rig.position.y:
		_mech.rig.position.y = rig_y
	var rig_z := _lunge.x * living
	if rig_z != _mech.rig.position.z:
		_mech.rig.position.z = rig_z
	if rig_rotation != _mech.rig.rotation:
		_mech.rig.rotation = rig_rotation


## A one-piece leg that keeps its foot put (a "walk" with "plant_length", the leg's length): on
## the ground the foot slides back exactly as fast as the body moves, so the leg's angle follows
## from where the foot is; in the air it swings forward to the next footfall.
func _planted_angle(walk: Dictionary) -> float:
	var length := maxf(0.1, float(walk["plant_length"]))
	var duty := clampf(float(walk.get("duty", 0.6)), 0.1, 0.9)
	var reach := duty * float(_cfg.get("stride_length", 1.0))
	var t := fposmod(stride_phase + float(walk.get("phase", 0.0)), 1.0)
	var ahead := 0.0
	if t < duty:
		ahead = reach * (0.5 - t / duty)
	else:
		ahead = reach * (_ease((t - duty) / (1.0 - duty)) - 0.5)
	# Forward of the hip is a positive angle about x for a leg hanging down.
	return asin(clampf(ahead / length, -0.95, 0.95))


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
