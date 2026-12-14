class_name AiPilot
extends RefCounted
## A computer pilot. Each physics frame it picks an enemy to go for and fills in the same
## MechControls a player's keyboard would: where to steer, where to aim and which triggers to hold.
## It runs only on the machine that owns the mech (the server), so it is as fair as a player sending
## input. How sharp it is comes from data/ai.json.
##
## In a match it has a `mind` (PilotMind), which knows only what this pilot has seen, heard or been
## told, and decides how it fights. With nobody to fight it goes looking. Without a mind (the map
## checks) it is told where everyone is and goes for the nearest.

const TARGET_HEIGHT := 3.0
const FACING_DEADZONE := deg_to_rad(8.0)
const HEAD_TOLERANCE := deg_to_rad(5.0)
const MELEE_REACH := 11.0
## A flying pilot stays above this height (metres) so a turn or a stall does not put it in the ground.
const FLY_FLOOR := 32.0
## A take-off needs this much clear air ahead (metres), rising about this steeply (radians).
const TAKEOFF_RUN := 30.0
const TAKEOFF_CLIMB := 0.35
## With something in the way on every side, a flyer waits this long (seconds) before taking off anyway.
const TAKEOFF_WAIT := 5.0
## Path finding on a canyon map works on blocks this many ground cells wide.
## Routes are planned over blocks of about this many metres (a whole number of map cells).
const NAV_BLOCK_METRES := 16.0
## How often a walking pilot works its route out again (seconds), and how far ahead it looks along it.
const REPLAN_TIME := 1.0
const LOOKAHEAD_NODES := 5
## The eight steps to a neighbouring block, straight ones first.
const NEIGHBOURS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

## The map's ground, when the match is on a canyon: walkers route round the raised rock and flyers
## stay above it. Null on the open field.
var grid: Canyon.Grid
var _path: Array[Vector3] = []
var _replan_left: float = 0.0
var _coarse: PackedByteArray
var _cnx: int = 0
var _nav := 4
var _cnz: int = 0
## Which connected patch of open ground each block belongs to (-1 for rock), so a pilot can tell at
## once whether its target can be walked to at all.
var _region := PackedInt32Array()
## Set when the last route could not be found, so it is not searched for again every frame.
var _route_failed := false

var level: Dictionary
var mind: PilotMind
var _level_left: float = 0.0
## Looks after its mech (story mode, where repairs cost money): the more worn it is, the further
## back it fights; it won't charge in to melee hurt, and badly damaged it backs off.
var careful: bool = false
## Story mode's team orders (Career.ORDERS): "" (none), "attack", "defend", "support" or "follow".
var order: String = ""
## The player this pilot takes orders from, and the enemy they were told to focus.
var leader: Mech
var focus: Mech
## An order given during the match (COMMANDS), which outranks the pre-match `order` until the
## pilot is destroyed or told otherwise: "follow" (stay with the leader), "flank" (swing wide round
## `focus`, then attack it), "attack" (go for `focus`) or "hold" (stay at `command_spot`).
const COMMANDS: Array[String] = ["follow", "flank", "attack", "hold"]
var command: String = ""
var command_spot := Vector3.INF
## Which side a flank goes round (1 or -1), so two teammates take different sides.
var flank_side: float = 1.0
## How far out to the side a flank swings (metres), how close counts as there, and how long it
## tries before attacking anyway (seconds).
const FLANK_WIDTH := 45.0
const FLANK_REACHED := 15.0
const FLANK_TIME := 25.0
## How much further off a flyer may circle and still count as at the spot (metres).
const FLYER_SLACK := 35.0
var _flank_left: float = 0.0
## Story mode: the pilot's personality (crew.personalities) and chemistry with you (0..100), which
## decide how they answer orders.
var personality: String = ""
var chemistry: int = 0
var _home := Vector3.INF
var _rng := RandomNumberGenerator.new()
var _target: Mech
var _retarget_left: float = 0.0
var _strafe: float = 1.0
var _strafe_left: float = 0.0
var _seen_for: float = 0.0
var _stuck_for: float = 0.0
var _unstick_left: float = 0.0
var _unstick_turn: float = 1.0
var _noise := Vector2.ZERO
var _noise_left: float = 0.0
## How long a landed flyer has been looking for a clear way to take off (seconds).
var _grounded_for: float = 0.0
var _glance_at: float = 0.0


## Switched weapons (blades, shield) whose button was pressed last frame, by mount.
var _switch_held: Dictionary = {}


func _init(level_id: String = "") -> void:
	_rng.randomize()
	var table: Dictionary = GameData.ai_table()
	var wanted := level_id if table["levels"].has(level_id) else str(table["default_level"])
	level = table["levels"][wanted]
	_strafe = 1.0 if _rng.randf() < 0.5 else -1.0


## Decides what `mech` does this frame. `enemies` are the mechs it may fight.
func think(mech: Mech, enemies: Array[Mech], delta: float) -> void:
	var c := mech.controls
	c.clear()
	c.aim_yaw_target = mech.aim_yaw
	c.aim_pitch_target = mech.aim_pitch
	if mech.is_dead():
		return
	_retarget_left -= delta
	if _home == Vector3.INF:
		_home = mech.global_position
	if focus != null and (not is_instance_valid(focus) or focus.is_dead()):
		focus = null
	if (command == "attack" or command == "flank") and focus == null:
		command = ""  # the target is down: back to the pre-match order
	if command == "flank":
		_flank_left -= delta
		if _flank_left <= 0.0:
			command = "attack"
	if mind != null:
		mind.sense(mech, enemies, delta)
		_level_left -= delta
		if _level_left <= 0.0:
			level = mind.level()
			_level_left = 1.0
	var before := _target if is_instance_valid(_target) else null
	if focus != null and (mind == null or mind.where(focus) != Vector3.INF):
		_target = focus
	elif _target == null or not is_instance_valid(_target) or _target.is_dead() or _retarget_left <= 0.0 or (mind != null and mind.where(_target) == Vector3.INF):
		# A supporting pilot takes on what's nearest you; the rest what's nearest them.
		var by: Mech = leader if order == "support" and _leader_ok() else mech
		_target = _nearest(by, enemies) if mind == null else mind.pick_target(by.global_position)
		_retarget_left = 0.7
	if _target != null and not _in_sight() and _across(mech.global_position, _spot_of(_target)) < 18.0 + (FLYER_SLACK if mech.is_flying() else 0.0):
		_target = null  # nobody there after all: `search_point` crosses it off
	if _target != before:
		_seen_for = 0.0
	if mind != null:
		mind.decide(mech, _target, delta, self)
	if Countermeasures.kind(mech) == "flares" and _rocket_coming(mech):
		c.use_equipment = not _flare_held  # a fresh press each time
		_flare_held = c.use_equipment
	if _target == null and mind == null:
		return
	_noise_left -= delta
	if _noise_left <= 0.0:
		var wobble := deg_to_rad(float(level["aim_error_deg"]))
		_noise = Vector2(_rng.randfn(0.0, wobble), _rng.randfn(0.0, wobble))
		_noise_left = 0.4
	if mech.is_flying() and mech.landed:
		if _roof_over(mech) or not _wings_lift(mech):
			# Landed under a deck: taking off would only hit it. Walk out into the open first.
			# (And with its wings too far gone to fly, it fights on foot.)
			_on_foot(mech, c, delta)
			c.jump = false
			_grounded_for = 0.0
		else:
			_take_off(mech, c, delta)
	elif mech.is_flying():
		_grounded_for = 0.0
		if _target == null:
			_fly_about(mech, c, delta)
		else:
			_fly(mech, c, delta)
	else:
		_on_foot(mech, c, delta)


func _on_foot(mech: Mech, c: MechControls, delta: float) -> void:
	if _target == null:
		_look_for_them(mech, c, delta)
	else:
		_walk(mech, c, delta)


## Whether it can see its target (a pilot without a mind always can).
func _in_sight() -> bool:
	return mind == null or mind.in_sight(_target)


## Where an enemy is, as far as this pilot knows.
func _spot_of(enemy: Mech) -> Vector3:
	return enemy.global_position if mind == null else mind.where(enemy)


## Half the size of the map it is on (x, z).
func _half() -> Vector2:
	return Vector2(170.0, 170.0) if grid == null else Vector2(grid.half_x(), grid.half_z())


## Where to go with nobody to fight: where it was ordered to, or somewhere to look for them. INF to
## stay put (holding a spot, or with its leader).
func _search_spot(mech: Mech, delta: float) -> Vector3:
	var ordered: Variant = _goal(mech)
	if ordered != null:
		return ordered
	if command == "hold" or command == "follow" or (command == "" and (order == "defend" or order == "follow")):
		return Vector3.INF
	var spot := mind.search_point(mech, _half(), delta)
	if grid != null and grid.levels != null:
		var nav := grid.levels.for_height(float(mech.def.get("collider", {}).get("size", [0, 4.8, 0])[1]))
		var at := nav.locate(spot)
		if at >= 0:
			spot = nav.spot_position(at)
	elif grid != null:
		spot.y = grid.height_at(spot.x, spot.z)
	return spot


## Walks toward wherever the enemy might be, looking left and right on the way.
func _look_for_them(mech: Mech, c: MechControls, delta: float) -> void:
	var origin := mech.global_position
	var spot := _search_spot(mech, delta)
	if spot != Vector3.INF:
		var steer := _steer_point(mech, spot, delta)
		var body_yaw := wrapf(atan2(-(steer.x - origin.x), -(steer.z - origin.z)) - mech.rotation.y, -PI, PI)
		if absf(body_yaw) > FACING_DEADZONE:
			c.turn = -clampf(body_yaw * 2.5, -1.0, 1.0)
		if absf(body_yaw) < deg_to_rad(70.0):
			c.throttle = 1.0
			c.sprint = _across(origin, spot) > 90.0
		_unstick(mech, c, delta)
	_glance(mech, c, 0.0, delta)


## Swings the guns from side to side to see more.
func _glance(mech: Mech, c: MechControls, pitch: float, delta: float) -> void:
	_glance_at += delta * 0.8
	var twist := minf(deg_to_rad(float(mech.def["base"]["twist_limit_deg"])), deg_to_rad(75.0))
	_swing_aim(mech, c, sin(_glance_at) * twist, pitch, delta * 0.6)


## A flyer with nobody to fight: flies toward where they might be, looking down.
func _fly_about(mech: Mech, c: MechControls, delta: float) -> void:
	var origin := mech.global_position
	var spot := _search_spot(mech, delta)
	if spot == Vector3.INF:
		spot = leader.global_position if _leader_ok() else Vector3.ZERO
	var yaw := wrapf(atan2(-(spot.x - origin.x), -(spot.z - origin.z)) - mech.rotation.y, -PI, PI)
	_fly_body(mech, c, yaw, clampf((_fly_floor() + 22.0 - origin.y) / 90.0, -0.25, 0.3))
	_glance(mech, c, deg_to_rad(-18.0), delta)


## Whether a homing rocket is close behind it, for firing flares. Slower pilots notice it later.
func _rocket_coming(mech: Mech) -> bool:
	for shot in mech.get_tree().get_nodes_in_group("guided_shots"):
		var rocket := shot as Projectile
		if rocket != null and rocket.guide_target == mech and rocket.global_position.distance_to(mech.global_position) < 90.0 - 40.0 * float(level["reaction"]):
			return true
	return false


var _flare_held: bool = false


## Whether its main gun is reloading.
func is_reloading(mech: Mech) -> bool:
	var weapon := _main_weapon(mech)
	return weapon != null and weapon.reloading()


## The nearest spot out of sight of `threat` that can be walked to, or INF if there is none near.
func cover_from(mech: Mech, threat: Vector3) -> Vector3:
	var origin := mech.global_position
	var space := mech.get_world_3d().direct_space_state
	var eye := threat + Vector3.UP * 4.0
	var nav: LevelNav = null
	if grid != null and grid.levels != null:
		nav = grid.levels.for_height(float(mech.def.get("collider", {}).get("size", [0, 4.8, 0])[1]))
	var best := Vector3.INF
	var best_cost := INF
	for radius: float in [0.0, 10.0, 20.0, 34.0]:
		for k in (1 if radius == 0.0 else 12):
			var angle := TAU * k / 12.0 + radius
			var spot := origin + Vector3(cos(angle), 0.0, sin(angle)) * radius
			if nav != null:
				var at := nav.locate(spot)
				if at < 0:
					continue
				spot = nav.spot_position(at)
			elif grid != null:
				if grid.blocked_at(spot.x, spot.z) or not walkable_line(origin, spot):
					continue
				spot.y = grid.height_at(spot.x, spot.z)
			# Going toward the enemy to hide from them costs more.
			var cost := _across(origin, spot) + maxf(0.0, _across(origin, threat) - _across(spot, threat)) * 0.8
			if cost >= best_cost:
				continue
			var query := PhysicsRayQueryParameters3D.create(eye, spot + Vector3.UP * 3.5, Mech.LAYER_WORLD)
			if not space.intersect_ray(query).is_empty():
				best = spot
				best_cost = cost
		if best != Vector3.INF:
			return best
	return best


## Whether something solid hangs over a mech (a deck or a gate's beam), low enough to stop a take-off.
func _roof_over(mech: Mech) -> bool:
	var from := mech.global_position + Vector3.UP * 1.0
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 14.0)
	query.exclude = [mech.get_rid()]
	return not mech.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Whether the wings can still carry the mech, flat out (one wing can, just).
func _wings_lift(mech: Mech) -> bool:
	return mech.stall_air_speed() < mech.top_air_speed()


## Down on its feet: takes off again at once, unless it would fly straight into something (at a
## spawn, often a teammate standing in front). Then it turns to the nearest clear way first.
func _take_off(mech: Mech, c: MechControls, delta: float) -> void:
	_grounded_for += delta
	if _grounded_for > TAKEOFF_WAIT or _runway_clear(mech, 0.0):
		c.jump = true
		return
	for step in range(1, 7):
		for side: float in [1.0, -1.0]:
			var turn := side * step * PI / 6.0
			if _runway_clear(mech, turn):
				c.turn = -side
				return
	# Hemmed in: walk on toward the fight and look again.
	_on_foot(mech, c, delta)
	c.jump = false


## Whether nothing stands in the way of a take-off `turn` radians to the left of where it faces.
func _runway_clear(mech: Mech, turn: float) -> bool:
	var size: Vector3 = mech._collider_size()
	var box := BoxShape3D.new()
	box.size = size + Vector3(1.0, 0.0, 0.0)
	var heading := Basis(Vector3.UP, mech.rotation.y + turn)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = Mech.LAYER_WORLD | Mech.LAYER_MECH
	query.exclude = [mech.get_rid()]
	var way := heading * Vector3(0.0, sin(TAKEOFF_CLIMB), -cos(TAKEOFF_CLIMB))
	var start := mech.global_position + Vector3.UP * 0.6
	var space := mech.get_world_3d().direct_space_state
	# The sweep below doesn't see what the box touches to begin with, so look just ahead first.
	query.transform = Transform3D(heading, start + way * 1.5)
	if not space.intersect_shape(query, 1).is_empty():
		return false
	query.transform = Transform3D(heading, start)
	query.motion = way * TAKEOFF_RUN
	return space.cast_motion(query)[0] >= 1.0


func _leader_ok() -> bool:
	return leader != null and is_instance_valid(leader) and not leader.is_dead()


## Gives an order during the match (see `command`). `target` is the enemy to flank or attack and
## `spot` the place to hold. An empty command (or "attack" with no target) means fight freely
## under the pre-match order again.
func give_command(new_command: String, target: Mech = null, spot: Vector3 = Vector3.INF) -> void:
	if not COMMANDS.has(new_command) or ((new_command == "attack" or new_command == "flank") and target == null):
		command = ""
		focus = null
		return
	command = new_command
	focus = target if new_command == "attack" or new_command == "flank" else null
	command_spot = spot
	_flank_left = FLANK_TIME


## Forgets in-match orders, for a fresh mech (a destroyed pilot comes back under the pre-match order)
## and starts from where it now stands.
func on_spawn() -> void:
	command = ""
	focus = null
	_home = Vector3.INF
	_grounded_for = 0.0
	_target = null
	_path.clear()
	if mind != null:
		mind.on_spawn()


## Whether the pilot is fighting aggressively: an "attack" order before or during the match.
func _pressing() -> bool:
	return command == "attack" or command == "flank" or (command == "" and order == "attack")


## Where orders send a ground pilot this frame (null to fight freely). In-match orders come first:
## with the leader when following, back to the held spot, or out to the side of the target when
## flanking. Then the pre-match order: with the leader when following or too far off in support, or
## back to the start when defending.
func _goal(mech: Mech) -> Variant:
	var at := mech.global_position
	# A flyer can't stop on a spot, so it counts as there when it's circling close by (measured
	# across the ground, since it stays up high).
	var slack := FLYER_SLACK if mech.is_flying() else 0.0
	match command:
		"follow":
			if _leader_ok() and _across(at, leader.global_position) > 18.0 + slack:
				return leader.global_position
			return null
		"hold":
			if command_spot != Vector3.INF and _across(at, command_spot) > 10.0 + slack:
				return command_spot
			return null
		"flank":
			var point := flank_point(mech)
			if point == Vector3.INF or _across(at, point) < FLANK_REACHED + slack:
				command = "attack"  # round the side (or nowhere to go): now go for it
				return null
			return point
		"attack":
			return null
	if _leader_ok():
		var gap := at.distance_to(leader.global_position)
		if (order == "follow" and gap > 22.0) or (order == "support" and gap > 40.0):
			return leader.global_position
	if order == "defend" and _home != Vector3.INF and at.distance_to(_home) > 28.0:
		return _home
	if mind != null:
		var planned := mind.goal(mech)
		if planned != Vector3.INF:
			return planned
	return null


## The distance between two points across the ground, ignoring height.
static func _across(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Where a flank aims for: out to one side of the target, square to the line from the leader (or
## this pilot) to it, so the target is caught from two directions. INF without a target.
func flank_point(mech: Mech) -> Vector3:
	if focus == null or not is_instance_valid(focus):
		return Vector3.INF
	var there := _spot_of(focus)
	if there == Vector3.INF:
		return Vector3.INF
	var from := leader.global_position if _leader_ok() else mech.global_position
	var line := there - from
	line.y = 0.0
	if line.length() < 1.0:
		line = Vector3.FORWARD
	line = line.normalized()
	var side := Vector3(-line.z, 0.0, line.x) * flank_side
	var point := there + side * FLANK_WIDTH
	point.y = there.y
	return point


## The height a flyer keeps above: the open-field floor, or clear of the canyon rim.
func _fly_floor() -> float:
	return FLY_FLOOR if grid == null else maxf(FLY_FLOOR, grid.depth + 24.0)


# ---------------------------------------------------------------- finding a way round the rock

## Links out of each block: block index -> [[other block, link id, cost], ...].
var _links_at: Dictionary = {}


## The map `_coarse` and `_links_at` were made for: a new map in the rotation needs them made again.
var _coarse_grid: Canyon.Grid


func _build_coarse() -> void:
	_coarse_grid = grid
	_nav = maxi(1, int(round(grid.nav_block / grid.cell)))
	_cnx = int(ceil(float(grid.nx) / _nav))
	_cnz = int(ceil(float(grid.nz) / _nav))
	_coarse = PackedByteArray()
	_coarse.resize(_cnx * _cnz)
	for j in _cnz:
		for i in _cnx:
			var open := 0
			for dj in _nav:
				for di in _nav:
					if grid.at(i * _nav + di, j * _nav + dj) == 0:
						open += 1
			_coarse[j * _cnx + i] = 0 if float(open) >= grid.nav_open_share * float(_nav * _nav) - 0.001 else 1
	# Each link joins the open blocks at its two ends, both ways: [other block, link * 2 + 1 when
	# taken forward (from its first point), cost in blocks].
	_links_at = {}
	for k in grid.links.size():
		var points: Array = grid.links[k]["points"]
		var a_block := _nearest_open(_coarse_of(points[0]))
		var b_block := _nearest_open(_coarse_of(points[-1]))
		if not _open(a_block) or not _open(b_block):
			continue
		var length := 0.0
		for n in range(1, points.size()):
			length += (points[n] as Vector3).distance_to(points[n - 1])
		var steps := length / (float(_nav) * grid.cell)
		var a_index := a_block.y * _cnx + a_block.x
		var b_index := b_block.y * _cnx + b_block.x
		_links_at[a_index] = _links_at.get(a_index, []) + [[b_index, k * 2 + 1, steps]]
		_links_at[b_index] = _links_at.get(b_index, []) + [[a_index, k * 2, steps]]
	_build_regions()


## Floods each patch of open blocks with its own number, stepping the same way routes do.
func _build_regions() -> void:
	_region = PackedInt32Array()
	_region.resize(_cnx * _cnz)
	_region.fill(-1)
	var next := 0
	for index in _cnx * _cnz:
		if _coarse[index] != 0 or _region[index] != -1:
			continue
		_region[index] = next
		var stack := PackedInt32Array([index])
		while not stack.is_empty():
			var block := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			var here := Vector2i(block % _cnx, block / _cnx)
			for d in NEIGHBOURS:
				var n: Vector2i = here + d
				if not _open(n) or (d.x != 0 and d.y != 0 and (not _open(here + Vector2i(d.x, 0)) or not _open(here + Vector2i(0, d.y)))):
					continue
				var n_index := n.y * _cnx + n.x
				if _region[n_index] == -1:
					_region[n_index] = next
					stack.push_back(n_index)
		next += 1
	# Patches joined by a link are one patch.
	for from_index: int in _links_at:
		for link_step: Array in _links_at[from_index]:
			var keep := _region[from_index]
			var gone := _region[int(link_step[0])]
			if keep != gone and keep >= 0 and gone >= 0:
				for k in _region.size():
					if _region[k] == gone:
						_region[k] = keep


## The block nearest to `c` that can be walked to from the patch `region` (itself if it can).
func _nearest_in_region(c: Vector2i, region: int) -> Vector2i:
	for radius in range(0, maxi(_cnx, _cnz)):
		var best := Vector2i(-1, -1)
		var best_distance := INF
		for dj in range(-radius, radius + 1):
			for di in range(-radius, radius + 1):
				if maxi(absi(di), absi(dj)) != radius:
					continue
				var n := c + Vector2i(di, dj)
				if _open(n) and _region[n.y * _cnx + n.x] == region:
					var distance := Vector2(di, dj).length()
					if distance < best_distance:
						best_distance = distance
						best = n
		if best.x >= 0:
			return best
	return c


func _coarse_of(p: Vector3) -> Vector2i:
	var size := grid.cell * _nav
	return Vector2i(clampi(int(floor((p.x - grid.x0) / size)), 0, _cnx - 1), clampi(int(floor((p.z - grid.z0) / size)), 0, _cnz - 1))


func _coarse_centre(c: Vector2i) -> Vector3:
	var size := grid.cell * _nav
	return Vector3(grid.x0 + (c.x + 0.5) * size, 0.0, grid.z0 + (c.y + 0.5) * size)


func _open(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < _cnx and c.y < _cnz and _coarse[c.y * _cnx + c.x] == 0


## The nearest open block to `c` (itself if it is open), for a start or goal that stands on rock.
func _nearest_open(c: Vector2i) -> Vector2i:
	if _open(c):
		return c
	for radius in range(1, 40):
		for dj in range(-radius, radius + 1):
			for di in range(-radius, radius + 1):
				if maxi(absi(di), absi(dj)) != radius:
					continue
				var n := c + Vector2i(di, dj)
				if _open(n):
					return n
	return c


## True when walking straight from a to b stays on open floor (no rock, cliff or boulder).
func walkable_line(a: Vector3, b: Vector3) -> bool:
	if grid == null:
		return true
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	var steps := maxi(1, int(length / 6.0))
	for i in range(steps + 1):
		var p := a.lerp(b, float(i) / steps)
		if grid.blocked_at(p.x, p.z):
			return false
		# Keep a body's width clear of the rock on either side.
		var side := Vector3(b.z - a.z, 0.0, a.x - b.x).normalized() * 7.0 if length > 0.1 else Vector3.ZERO
		if grid.blocked_at(p.x + side.x, p.z + side.z) or grid.blocked_at(p.x - side.x, p.z - side.z):
			return false
	return true


## A route over the canyon floor from `from` to `to` as a list of points, found with A* over the
## blocks. Empty when there is none.
func plan(from: Vector3, to: Vector3, mid_link_ok: bool = true) -> Array[Vector3]:
	var route: Array[Vector3] = []
	if grid == null:
		return route
	if _coarse.is_empty() or _coarse_grid != grid:
		_build_coarse()
	# Part way along a link (on a switchback): finish it toward whichever end the goal is on, then
	# plan on from there.
	if mid_link_ok:
		var on := _on_link(from)
		if not on.is_empty():
			return _finish_link(on, from, to)
	var start := _nearest_open(_coarse_of(from))
	var goal := _nearest_open(_coarse_of(to))
	if not _open(start):
		return route
	# A target that cannot be walked to (on top of a cliff, say): head for the nearest spot that can.
	# Without this the search would comb the whole map, every time, and still find nothing.
	var region := _region[start.y * _cnx + start.x]
	if not _open(goal) or _region[goal.y * _cnx + goal.x] != region:
		goal = _nearest_in_region(goal, region)
	# A* over the blocks. Kept in flat arrays indexed by block (y * width + x), with the open list a
	# binary heap of (priority, block) pairs: a pilot replans every second, so this has to be quick.
	var count := _cnx * _cnz
	var cost := PackedFloat64Array()
	cost.resize(count)
	cost.fill(INF)
	var came := PackedInt32Array()
	came.resize(count)
	came.fill(-1)
	var start_index := start.y * _cnx + start.x
	var goal_index := goal.y * _cnx + goal.x
	cost[start_index] = 0.0
	var heap_priority := PackedFloat64Array([0.0])
	var heap_block := PackedInt32Array([start_index])
	var found := false
	var came_link := PackedInt32Array()
	came_link.resize(count)
	came_link.fill(-1)
	while not heap_priority.is_empty():
		var top_priority := heap_priority[0]
		var top_block := heap_block[0]
		var last := heap_priority.size() - 1
		if last > 0:
			heap_priority[0] = heap_priority[last]
			heap_block[0] = heap_block[last]
		heap_priority.resize(last)
		heap_block.resize(last)
		var at := 0
		while true:
			var l := at * 2 + 1
			var r := l + 1
			var m := at
			if l < last and heap_priority[l] < heap_priority[m]:
				m = l
			if r < last and heap_priority[r] < heap_priority[m]:
				m = r
			if m == at:
				break
			var swap_priority := heap_priority[at]
			var swap_block := heap_block[at]
			heap_priority[at] = heap_priority[m]
			heap_block[at] = heap_block[m]
			heap_priority[m] = swap_priority
			heap_block[m] = swap_block
			at = m
		var here := Vector2i(top_block % _cnx, top_block / _cnx)
		if top_block == goal_index:
			found = true
			break
		# An older, dearer entry for a block already reached more cheaply: nothing new to learn.
		if top_priority > cost[top_block] + Vector2(here - goal).length() + 0.0001:
			continue
		for d in NEIGHBOURS:
			var n: Vector2i = here + d
			if not _open(n):
				continue
			# A diagonal step must not squeeze between two blocks of rock.
			if d.x != 0 and d.y != 0 and (not _open(here + Vector2i(d.x, 0)) or not _open(here + Vector2i(0, d.y))):
				continue
			var step := 1.414 if d.x != 0 and d.y != 0 else 1.0
			var n_index := n.y * _cnx + n.x
			var new_cost := cost[top_block] + step
			if new_cost < cost[n_index]:
				cost[n_index] = new_cost
				came[n_index] = top_block
				var priority := new_cost + Vector2(n - goal).length()
				heap_priority.push_back(priority)
				heap_block.push_back(n_index)
				var up := heap_priority.size() - 1
				while up > 0:
					var parent := (up - 1) / 2
					if heap_priority[parent] <= heap_priority[up]:
						break
					var p_priority := heap_priority[parent]
					var p_block := heap_block[parent]
					heap_priority[parent] = heap_priority[up]
					heap_block[parent] = heap_block[up]
					heap_priority[up] = p_priority
					heap_block[up] = p_block
					up = parent
		# Links (switchbacks up a cliff): a way between two blocks the grid cannot show.
		for link_step: Array in _links_at.get(top_block, []):
			var l_index: int = link_step[0]
			var l_cost := cost[top_block] + float(link_step[2])
			if l_cost < cost[l_index]:
				cost[l_index] = l_cost
				came[l_index] = top_block
				came_link[l_index] = int(link_step[1])
				var l_here := Vector2i(l_index % _cnx, l_index / _cnx)
				heap_priority.push_back(l_cost + Vector2(l_here - goal).length())
				heap_block.push_back(l_index)
				var l_up := heap_priority.size() - 1
				while l_up > 0:
					var l_parent := (l_up - 1) / 2
					if heap_priority[l_parent] <= heap_priority[l_up]:
						break
					var lp_priority := heap_priority[l_parent]
					var lp_block := heap_block[l_parent]
					heap_priority[l_parent] = heap_priority[l_up]
					heap_block[l_parent] = heap_block[l_up]
					heap_priority[l_up] = lp_priority
					heap_block[l_up] = lp_block
					l_up = l_parent
	if not found:
		return route
	var block := goal_index
	while block != start_index:
		route.push_front(_coarse_centre(Vector2i(block % _cnx, block / _cnx)))
		if came_link[block] >= 0:
			# Arrived by a link (a switchback): walk its whole way, in the direction it was taken.
			var link: Dictionary = grid.links[came_link[block] / 2]
			var points: Array = link["points"]
			var forward := came_link[block] % 2 == 1
			for k in points.size():
				route.push_front(points[points.size() - 1 - k] if forward else points[k])
		block = came[block]
	route.push_front(_coarse_centre(start))
	return route


## Which link `p` is part way along, as [link id, segment index], or [] when it is on none. Only
## counts away from its two ends, where the grid can take over.
func _on_link(p: Vector3) -> Array:
	for k in grid.links.size():
		var points: Array = grid.links[k]["points"]
		for n in range(1, points.size()):
			var a: Vector3 = points[n - 1]
			var b: Vector3 = points[n]
			var near := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z))
			var t := Vector2(a.x, a.z).distance_to(near) / maxf(0.01, Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)))
			var height := lerpf(a.y, b.y, t)
			if Vector2(p.x, p.z).distance_to(near) < 12.0 and absf(p.y - height) < 10.0:
				var start: Vector3 = points[0]
				var end: Vector3 = points[-1]
				if Vector2(p.x, p.z).distance_to(Vector2(start.x, start.z)) < 10.0 or Vector2(p.x, p.z).distance_to(Vector2(end.x, end.z)) < 10.0:
					return []
				return [k, n]
	return []


## A route from part way along a link: the rest of the link toward the end the goal can be reached
## from (or the nearer end to it), then on from that end as usual.
func _finish_link(on: Array, from: Vector3, to: Vector3) -> Array[Vector3]:
	var points: Array = grid.links[int(on[0])]["points"]
	var segment := int(on[1])
	var to_end: Array[Vector3] = []
	for n in range(segment, points.size()):
		to_end.append(points[n])
	var to_start: Array[Vector3] = []
	for n in range(segment - 1, -1, -1):
		to_start.append(points[n])
	var end_block := _nearest_open(_coarse_of(points[-1]))
	var start_block := _nearest_open(_coarse_of(points[0]))
	var goal_block := _nearest_open(_coarse_of(to))
	var goal_region := _region[goal_block.y * _cnx + goal_block.x] if _open(goal_block) else -1
	# Both ends are in one region (the link joins them), so go by which end is nearer the goal on
	# its own side: the side the goal stands on (high or low) is the one at its height.
	var end_point: Vector3 = points[-1]
	var start_point: Vector3 = points[0]
	var toward_end := absf(to.y - end_point.y) < absf(to.y - start_point.y)
	if absf(end_point.y - start_point.y) < 5.0:
		toward_end = Vector2(to.x - end_point.x, to.z - end_point.z).length() < Vector2(to.x - start_point.x, to.z - start_point.z).length()
	var route: Array[Vector3] = to_end if toward_end else to_start
	var rest := plan(route[-1], to, false)
	if not rest.is_empty():
		rest.pop_front()
	route.append_array(rest)
	return route


## Where a walking pilot should steer: straight at `point` when the way is clear, otherwise along a
## route round the rock.
func _steer_point(mech: Mech, point: Vector3, delta: float) -> Vector3:
	if grid == null:
		return point
	if grid.levels != null:
		return _steer_levels(mech, point, delta)
	var origin := mech.global_position
	if walkable_line(origin, point):
		_path.clear()
		_route_failed = false
		return point
	_replan_left -= delta
	# Plan again every REPLAN_TIME, or at once when there is no route yet. A route that could not be
	# found is not searched for again until the next REPLAN_TIME.
	if _replan_left <= 0.0 or (_path.is_empty() and not _route_failed):
		# Pilots start their clocks at different points so they do not all plan in the same frame.
		_replan_left = REPLAN_TIME * _rng.randf_range(0.8, 1.2)
		_path = plan(origin, point)
		_route_failed = _path.is_empty()
	if _path.is_empty():
		return point
	# Drop the points already passed, then head for the furthest of the next few that is in a straight line.
	while _path.size() > 1 and Vector2(_path[0].x - origin.x, _path[0].z - origin.z).length() < grid.cell * _nav * 1.2:
		_path.pop_front()
	var best := _path[0]
	for i in mini(LOOKAHEAD_NODES, _path.size()):
		if walkable_line(origin, _path[i]):
			best = _path[i]
	return best


## The same on a map built in the map editor, which has levels: routes go up and down ramps and
## across decks, where the flat grid would see only walls.
func _steer_levels(mech: Mech, point: Vector3, delta: float) -> Vector3:
	var nav := grid.levels.for_height(float(mech.def.get("collider", {}).get("size", [0, 4.8, 0])[1]))
	var origin := mech.global_position
	var under := nav.locate(origin)
	if under >= 0 and origin.y - nav.spot_y[under] > 2.5:
		# Up on something no route crosses (the top of a wall, say): step off it, toward the goal.
		var best_off := nav.spot_position(under)
		var best_gap := INF
		for t in nav.links[under]:
			var gap := nav.spot_position(t).distance_to(point)
			if gap < best_gap:
				best_gap = gap
				best_off = nav.spot_position(t)
		return best_off
	if nav.straight(origin, point):
		_route_failed = false
		return point
	_replan_left -= delta
	# Plan on a clock, never every frame: a pilot that keeps losing and finding a straight way
	# would otherwise plan again each time.
	if _replan_left <= 0.0 or (_path.is_empty() and not _route_failed and _replan_left <= REPLAN_TIME * 0.75):
		_replan_left = REPLAN_TIME * _rng.randf_range(0.8, 1.2)
		_path = nav.plan(origin, point)
		_route_failed = _path.is_empty()
	if _path.is_empty():
		return point
	var standing := nav.locate(origin)
	while _path.size() > 1 and (nav.locate(_path[0]) == standing or Vector2(_path[0].x - origin.x, _path[0].z - origin.z).length() < nav.cell * 0.6 and absf(_path[0].y - origin.y) < LevelNav.STEP * 1.5):
		_path.pop_front()
	var best := _path[0]
	for i in mini(LOOKAHEAD_NODES, _path.size()):
		if nav.straight(origin, _path[i]):
			best = _path[i]
	return best


func _nearest(mech: Mech, enemies: Array[Mech]) -> Mech:
	var best: Mech
	var best_distance := INF
	for enemy in enemies:
		if enemy == null or not is_instance_valid(enemy) or enemy.is_dead():
			continue
		var distance := mech.global_position.distance_to(enemy.global_position)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best


## The spot to aim at on the target, led a little for how fast it is moving and how long the shot takes.
func _aim_point(mech: Mech, weapon: WeaponState) -> Vector3:
	var point := _spot_of(_target) + (Vector3.ZERO if _target.is_flying() else Vector3.UP * TARGET_HEIGHT)
	if weapon == null or not _in_sight():
		return point
	var projectile: Dictionary = weapon.def.get("projectile", {})
	var speed := float(projectile.get("speed", 0.0))
	if speed > 0.0:
		var time := mech.aim_origin().distance_to(point) / speed
		point += _target.velocity * time * float(level["lead"])
		point.y += 0.5 * float(projectile.get("gravity", 0.0)) * time * time
	return point


## The weapon that decides how it aims: the first ranged one that is not the sniper rifle.
func _main_weapon(mech: Mech) -> WeaponState:
	for weapon in mech.weapons:
		if not weapon.is_melee() and not weapon.is_scoped() and not weapon.is_bomb():
			return weapon
	return null


func _longest_range(mech: Mech) -> float:
	var best := 0.0
	for weapon in mech.weapons:
		if not weapon.is_melee() and not weapon.is_bomb():
			best = maxf(best, float(weapon.def.get("range", 0.0)))
	return best


func _line_clear(mech: Mech, to: Vector3) -> bool:
	if Countermeasures.smoke_blocks(mech.aim_origin(), to):
		return false  # no seeing through a smoke screen
	var space := mech.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(mech.aim_origin(), to)
	query.exclude = [mech.get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty() or hit["collider"] == _target or hit["collider"] is Mech


func _walk(mech: Mech, c: MechControls, delta: float) -> void:
	var weapon := _main_weapon(mech)
	var origin := mech.global_position
	var point := _aim_point(mech, weapon)
	var flat := Vector2(point.x - origin.x, point.z - origin.z)
	var distance := flat.length()
	var yaw_to := wrapf(atan2(-(point.x - origin.x), -(point.z - origin.z)) - mech.rotation.y, -PI, PI)

	# Steer the body round to face the enemy (or the next point on the way round the rock), and keep a
	# sensible distance from it.
	var goal: Variant = _goal(mech)
	var steer := _steer_point(mech, point if goal == null else goal, delta)
	var detour := steer != point
	var body_yaw := yaw_to if not detour else wrapf(atan2(-(steer.x - origin.x), -(steer.z - origin.z)) - mech.rotation.y, -PI, PI)
	if absf(body_yaw) > FACING_DEADZONE:
		c.turn = -clampf(body_yaw * 2.5, -1.0, 1.0)
	var ideal := clampf(_longest_range(mech) * 0.4, 18.0, 80.0)
	if _pressing():
		ideal *= 0.7
	var melee := _has_melee(mech)
	var health := mech.damage.total_ratio()
	var weakest := _weakest_part(mech)
	if careful:
		ideal *= 1.0 + (1.0 - health) * 1.5
	var brawls := mind == null or mind.style == "charger" or _has_blades(mech) or distance < 16.0
	if mind != null:
		ideal = minf(ideal * mind.range_mult(), _longest_range(mech) * 0.8)
	if melee and brawls and distance < 45.0 and not (careful and (health < 0.65 or weakest < 0.35)):
		ideal = 6.0
	if not _in_sight() and not (mind.info().get("search", "") == "hold" and mind.clock - float(mind.known.get(_target, {"at": -99.0})["at"]) < 6.0):
		ideal = 8.0  # out of sight: go and look (or wait for it a moment, behind a good spot)
	if goal != null:
		# Under orders: go to the leader or back to the start, facing the way there.
		var to_goal := Vector2((goal as Vector3).x - origin.x, (goal as Vector3).z - origin.z).length()
		body_yaw = wrapf(atan2(-(steer.x - origin.x), -(steer.z - origin.z)) - mech.rotation.y, -PI, PI)
		c.turn = -clampf(body_yaw * 2.5, -1.0, 1.0) if absf(body_yaw) > FACING_DEADZONE else 0.0
		if absf(body_yaw) < deg_to_rad(70.0):
			c.throttle = 1.0
			c.sprint = to_goal > (40.0 if mind == null or mind.plan.is_empty() else 12.0)
	elif detour:
		# No way through yet: just get round the rock.
		if absf(body_yaw) < deg_to_rad(70.0):
			c.throttle = 1.0
			c.sprint = distance > ideal * 2.5
	elif absf(yaw_to) < deg_to_rad(70.0):
		if distance > ideal * 1.25:
			c.throttle = 1.0
			c.sprint = distance > ideal * 2.5
		elif distance < ideal * 0.55:
			c.throttle = -0.7
		if careful and (health < 0.4 or weakest < 0.2) and distance < ideal * 1.2:
			# Badly hurt: give ground and keep moving.
			c.throttle = -0.8
			c.sprint = false
	_strafe_left -= delta
	if _strafe_left <= 0.0:
		_strafe = -_strafe if _rng.randf() < float(level["dodge"]) else _strafe
		_strafe_left = _rng.randf_range(1.2, 3.2)
	if not detour and distance < ideal * 2.0 and distance > MELEE_REACH:
		c.strafe = _strafe * (1.0 if careful and health < 0.6 else 0.8)
	if mind != null and goal == null and mind.sheltering(mech):
		c.throttle = 0.0
		c.strafe = 0.0
		c.sprint = false
	_unstick(mech, c, delta)

	# Aim the head.
	var twist := deg_to_rad(float(mech.def["base"]["twist_limit_deg"]))
	var wanted_yaw := clampf(yaw_to, -twist, twist) if twist < PI else yaw_to
	var wanted_pitch := _pitch_to(mech, point) + _noise.y
	wanted_yaw += _noise.x
	_swing_aim(mech, c, wanted_yaw, wanted_pitch, delta)

	# Pull the triggers.
	var aimed := absf(wrapf(mech.aim_yaw - wanted_yaw, -PI, PI)) < HEAD_TOLERANCE and absf(mech.aim_pitch - wanted_pitch) < HEAD_TOLERANCE
	var clear := _in_sight() and _line_clear(mech, point)
	_seen_for = _seen_for + delta if clear else 0.0
	var ready := _seen_for >= float(level["reaction"])
	for weapon_state: WeaponState in mech.weapons:
		if weapon_state.is_scoped() or weapon_state.is_bomb():
			continue
		var reach := float(weapon_state.def.get("range", 0.0)) * float(level["fire_range"])
		if weapon_state.is_melee():
			if weapon_state.def.has("blades") or weapon_state.def.has("shield"):
				_switch(mech, c, weapon_state, distance)
			elif distance < MELEE_REACH:
				c.fire_melee = true
			continue
		if _charging(weapon_state, aimed) and ready and distance < reach:
			_press(c, weapon_state)  # part-cocked: keep holding through a wobble in the aim
		elif ready and aimed and distance < reach and not Guidance.wants_lock(mech, weapon_state.def, _target):
			_pull(c, weapon_state, delta)


## The side blades are held out while an enemy is near. The shield goes up when an enemy in
## sight is in range and it has recharged: that is a press, so the button is pressed one frame and
## let go the next.
func _switch(mech: Mech, c: MechControls, weapon_state: WeaponState, distance: float) -> void:
	if weapon_state.def.has("blades"):
		if distance < 70.0:
			if weapon_state.slot() == "secondary":
				c.fire_secondary = true
			else:
				c.fire_primary = true
		return
	var press := false
	if weapon_state.def.has("shield"):
		press = not mech.shield_up() and mech.shield_recharge <= 0.0 and distance < 160.0 and _seen_for > float(level["reaction"])
	var held := bool(_switch_held.get(weapon_state.mount_id, false))
	if press and not held:
		if weapon_state.slot() == "secondary":
			c.fire_secondary = true
		else:
			c.fire_primary = true
	_switch_held[weapon_state.mount_id] = press and not held


## The lowest health share of any of the mech's vital (fatal) parts.
func _weakest_part(mech: Mech) -> float:
	var weakest := 1.0
	for part: Dictionary in mech.def.get("parts", []):
		if bool(part.get("fatal", false)) and mech.damage.health.has(part["id"]):
			weakest = minf(weakest, mech.damage.part_ratio(part["id"]))
	return weakest


func _has_blades(mech: Mech) -> bool:
	for weapon in mech.weapons:
		if weapon.def.has("blades"):
			return true
	return false


func _has_melee(mech: Mech) -> bool:
	for weapon in mech.weapons:
		if weapon.is_melee():
			return true
	return false


func _pitch_to(mech: Mech, point: Vector3) -> float:
	var from := mech.aim_origin()
	var rise := point.y - from.y
	var run := Vector2(point.x - from.x, point.z - from.z).length()
	return atan2(rise, maxf(run, 0.1))


## Turns the head toward where it wants to aim, no faster than the pilot's level allows.
func _swing_aim(mech: Mech, c: MechControls, wanted_yaw: float, wanted_pitch: float, delta: float) -> void:
	var step := deg_to_rad(float(level["aim_rate_deg"])) * float(mech.def.get("aim_mult", 1.0)) * delta
	c.aim_yaw_target = mech.aim_yaw + clampf(wrapf(wanted_yaw - mech.aim_yaw, -PI, PI), -step, step)
	c.aim_pitch_target = mech.aim_pitch + clampf(wanted_pitch - mech.aim_pitch, -step, step)


## True while a charged weapon is part-cocked, or fully cocked but not yet on target: letting go
## now would waste the charge (the ion cannon only fires after a full one).
func _charging(weapon: WeaponState, aimed: bool) -> bool:
	if not weapon.is_charged() or weapon.charge_time <= 0.0:
		return false
	return weapon.charge_time < weapon.charge_max() - 0.001 or not aimed


func _press(c: MechControls, weapon: WeaponState) -> void:
	if weapon.is_two_slot() or weapon.slot() == "primary":
		c.fire_primary = true
	else:
		c.fire_secondary = true


## Holds a weapon's trigger. A charged weapon is held until it is fully cocked, then let go.
func _pull(c: MechControls, weapon: WeaponState, _delta: float) -> void:
	var key := "primary" if weapon.is_two_slot() or weapon.slot() == "primary" else "secondary"
	# A charged weapon fires when let go: hold it until it is fully cocked, then let go.
	var down := not weapon.is_charged() or weapon.charge_time < weapon.charge_max() - 0.001
	if down:
		if key == "primary":
			c.fire_primary = true
		else:
			c.fire_secondary = true


## Gets a mech out of a corner: if it wants to move but is not getting anywhere, it jumps and turns away.
func _unstick(mech: Mech, c: MechControls, delta: float) -> void:
	if _unstick_left > 0.0:
		_unstick_left -= delta
		c.throttle = 1.0
		c.turn = _unstick_turn
		c.jump = true
		return
	var moving := Vector2(mech.velocity.x, mech.velocity.z).length()
	var top := float(mech.def["base"]["speed"])
	if c.throttle > 0.0 and moving < top * 0.25:
		_stuck_for += delta
	else:
		_stuck_for = 0.0
	if _stuck_for > 1.0:
		_stuck_for = 0.0
		_unstick_left = 1.3
		_unstick_turn = 1.0 if _rng.randf() < 0.5 else -1.0


## Flies toward `steer_yaw` (radians off the nose) at a pitch, minding the ground, the ceiling, the
## edge of the map and its own speed. Returns the pitch it settled on.
func _fly_body(mech: Mech, c: MechControls, steer_yaw: float, pitch_goal: float) -> float:
	var origin := mech.global_position
	# Keep the speed up (a flyer that slows down stalls and falls), bank toward the enemy, point the
	# nose at it without climbing or diving too steeply, and stay well clear of the ground and the ceiling.
	c.throttle = 0.85
	# A flyer that strays far from the middle of the map turns back toward it.
	var leash := (minf(grid.half_x(), grid.half_z()) * 0.8) if grid != null else 600.0
	if Vector2(origin.x, origin.z).length() > leash:
		steer_yaw = wrapf(atan2(origin.x, origin.z) - mech.rotation.y, -PI, PI)
	c.turn = -clampf(steer_yaw * 2.0, -1.0, 1.0)
	pitch_goal = clampf(pitch_goal, deg_to_rad(-20.0), deg_to_rad(25.0))
	if origin.y < _fly_floor():
		pitch_goal = maxf(pitch_goal, deg_to_rad(10.0))
	c.vertical = clampf((pitch_goal - mech.flight_pitch) * 3.0, -1.0, 1.0)
	if origin.y < _fly_floor() * 0.6:
		c.vertical = 1.0
	elif origin.y > mech.altitude_limit - 12.0:
		c.vertical = minf(c.vertical, -0.6)
	if mech.stalled and origin.y > _fly_floor() * 0.6:
		c.vertical = minf(c.vertical, -0.3)
		c.throttle = 1.0
	elif mech.stalled and (mech.is_on_floor() or mech._ground_gap() < float(mech.def.get("landing", {}).get("touch_height", 0.0))):
		# Stalled on or just off the ground: it can't climb out of that, and pulling up stops it landing.
		# Let it settle onto its feet, so it can take off again.
		c.vertical = 0.0
	return pitch_goal


func _fly(mech: Mech, c: MechControls, delta: float) -> void:
	var origin := mech.global_position
	var weapon := _main_weapon(mech)
	var point := _aim_point(mech, weapon)
	var to := point - origin
	var flat := Vector2(to.x, to.z)
	var distance := flat.length()
	var yaw_to := wrapf(atan2(-to.x, -to.z) - mech.rotation.y, -PI, PI)
	var pitch_goal := atan2(to.y, maxf(distance, 0.1))

	# Under orders (follow, hold, flank): head there and circle it, fighting what comes in reach.
	var steer_yaw := yaw_to
	var goal: Variant = _goal(mech)
	if goal != null:
		steer_yaw = wrapf(atan2(-((goal as Vector3).x - origin.x), -((goal as Vector3).z - origin.z)) - mech.rotation.y, -PI, PI)
	pitch_goal = _fly_body(mech, c, steer_yaw, pitch_goal)

	# The guns follow the head, which can look away from the nose.
	var twist := deg_to_rad(float(mech.def["base"]["twist_limit_deg"]))
	var wanted_yaw := clampf(yaw_to, -twist, twist) + _noise.x
	var wanted_pitch := pitch_goal - mech.rotation.x + _noise.y
	_swing_aim(mech, c, wanted_yaw, wanted_pitch, delta)
	var aimed := absf(wrapf(mech.aim_yaw - wanted_yaw, -PI, PI)) < HEAD_TOLERANCE and absf(mech.aim_pitch - wanted_pitch) < HEAD_TOLERANCE
	var clear := _in_sight() and _line_clear(mech, point)
	_seen_for = _seen_for + delta if clear else 0.0
	var ready := _seen_for >= float(level["reaction"])
	for weapon_state: WeaponState in mech.weapons:
		if weapon_state.is_scoped():
			continue
		if weapon_state.is_bomb():
			if not _target.is_flying() and distance < 22.0 and origin.y > 12.0:
				c.use_equipment = true
			continue
		if weapon_state.is_melee():
			if weapon_state.def.has("blades") or weapon_state.def.has("shield"):
				_switch(mech, c, weapon_state, distance)
			elif distance < MELEE_REACH:
				c.fire_melee = true
			continue
		if _charging(weapon_state, aimed) and ready and distance < float(weapon_state.def.get("range", 0.0)) * float(level["fire_range"]):
			_press(c, weapon_state)  # part-cocked: keep holding through a wobble in the aim
		elif ready and aimed and distance < float(weapon_state.def.get("range", 0.0)) * float(level["fire_range"]) and not Guidance.wants_lock(mech, weapon_state.def, _target):
			_pull(c, weapon_state, delta)
