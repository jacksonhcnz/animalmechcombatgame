class_name Mech
extends CharacterBody3D
## An animal-shaped mech. The body is built from the boxes in its data file, in flat
## colours, and every box is also a hitbox. The pilot sits in the head: the cockpit
## camera is placed there, and the third-person camera orbits behind it.
##
## Forward is -Z. Aim (head and weapons) is separate from the direction the legs face.

signal hit_taken(result: Dictionary)
signal part_disabled(part_id: String)
signal destroyed(mech: Mech)
## A shot was fired. Servers broadcast it so every client can draw the tracer.
signal fired(from: Vector3, to: Vector3, color: Color)
## A beam weapon fired: the beam stays where it is and fades over `fade` seconds.
signal beam_fired(from: Vector3, to: Vector3, color: Color, width: float, fade: float)
## A real projectile left the muzzle: its start data, so a server can tell its clients.
signal projectile_launched(info: Dictionary)
## A projectile ended (hit something or ran out of life) at a position.
signal projectile_ended(id: int, pos: Vector3, exploded: bool)
## A weapon sound was played at `pos`; the server tells network clients so they hear it too.
signal sound_cue(clip: String, pos: Vector3, team: int)
## A melee weapon swung: its mount id (the animation plays; network clients are told too).
signal melee_struck(mount_id: String)
## Flares or a smoke screen went off (see Countermeasures): what, where, and the effect's extra.
signal countermeasure_used(what: String, at: Vector3, extra: Vector3)
## A ranged shot was fired (hit false), or a shot fired earlier hit an enemy (hit true), for
## accuracy in the player stats. One trigger pull is one shot, however many pellets it throws, and
## it counts as a hit once however many enemies it hurts.
signal shot_counted(hit: bool)

## How fast a mech slowed by a cryo gun still moves.
const CHILL_SPEED := 0.65
const LAYER_WORLD := 1
## Mechs start this far above the ground and drop onto it (well within a safe landing), so none
## can start caught in it.
const SPAWN_DROP := 2.0
## How far free look turns the view from the aim, left or right and up or down (radians).
const LOOK_YAW_LIMIT := deg_to_rad(135.0)
const LOOK_PITCH_LIMIT := deg_to_rad(75.0)
## How quickly the view swings back to the aim after free look (per second).
const LOOK_RETURN_RATE := 9.0
## How far above the mech's feet the third-person camera stays when the pilot looks up (metres).
const THIRD_CAMERA_CLEARANCE := 2.5
const LAYER_HITBOX := 2
const LAYER_MECH := 4

const GRAVITY := 22.0
const GROUND_ACCEL := 5.0
const AIR_ACCEL := 3.0
const SINK_SPEED := 14.0
const AIR_CONTROL := 1.5
const DEAD_COLOR := Color("#2b2b2b")
## The colour of the tone "metal" in a part's visual pieces (silver bolts, nuts and joints).
const METAL_COLOR := Color("#d3d6da")
## Fixed colours for visual pieces that are not part of a mech's palette.
const FIXED_TONES := {"metal": Color("#d3d6da"), "black": Color("#25282b"), "eye": Color("#f08a1c")}
## Tones that glow (eyes and running lights), dimming as the part is damaged.
const GLOW_TONES: Array[String] = ["eye"]

var def: Dictionary
var rules: Ruleset
var damage: DamageModel
var controls := MechControls.new()
var weapons: Array[WeaponState] = []
var team: int = 1
## The pilot's name, for the marker over a teammate.
var pilot_name: String = ""
## What gun elements do to this mech: parts burning ({part: {"dps", "left", "by", "weapon"}}) and
## seconds left of an EMP (no boost, no lock-ons).
var burns: Dictionary = {}
var emp_left: float = 0.0
var chill_left: float = 0.0
var _burn_tick: float = 0.0
## Network mode: the mech is a display copy. It does no physics or shooting of its own;
## a client moves it from server snapshots and mirrors damage from server events.
var remote_mode: bool = false
## Flying mechs: seconds of boost left, whether it is locked while refilling, and whether it is on now.
var boost_left: float = 10.0
var boost_locked: bool = false
var boosting: bool = false
## Flying mechs: standing on the ground on their feet (set when they settle onto it, and cleared by a
## take-off). A display copy takes it from whether the server says it is on the ground.
var landed: bool = false
## A VTOL flyer hovering on its jets rather than flying on its wings.
var vtol_hover: bool = false
var _takeoff_grace: float = 0.0
## Flying mechs: speed along the nose (m/s, negative until the first frame sets it), the nose pitch
## and bank in radians, whether the wings have stalled, and how fast it is falling in a stall.
var air_speed: float = -1.0
var flight_pitch: float = 0.0
var flight_roll: float = 0.0
var stalled: bool = false
## Leaving the battle area (a map's round "boundary"): seconds spent outside it so far (0 inside),
## whether the mech is near its edge, and whether it was taken out of the round for staying out.
## The server works these out; a client's own mech gets them from it.
var out_of_bounds: float = 0.0
var near_edge: bool = false
var removed_out_of_bounds: bool = false
var _sink: float = 0.0
## Sniper mode (the raptor's tail sniper): the mech has stopped and turned tail first to the aim,
## and the scope is up. `realigning` is the turn back round afterwards.
var sniping: bool = false
## Crouched: Ctrl held on the ground. The body sinks (its hitboxes with it), it moves slower and
## can't sprint, and shots spread less (see the "crouch" block in data/points.json).
var crouching: bool = false
var _equip_was_down: bool = false
var realigning: bool = false
## How far the scope is zoomed in (1 is the plain view). Only the local pilot's copy uses it.
var scope_zoom: float = 1.0
var remote_grounded: bool = true
## Whoever last damaged this mech, so a server can credit the kill, and with which weapon.
var last_attacker: Mech
var last_weapon: String = ""
## Recent hits from other mechs, for assists: [{attacker, weapon, amount, at (msec)}].
var hit_log: Array = []
## The shot being fired now (see `begin_shot`), and the recent shots that have already hit.
var current_shot: int = 0
var _shots_that_hit: Array[int] = []
const HIT_LOG_KEEP_MS := 30000
var is_player: bool = false
var altitude_limit: float = 150.0
var aim_yaw: float = 0.0
var aim_pitch: float = 0.0
var view_third_person: bool = false
var cockpit_camera: Camera3D
var third_person_camera: Camera3D
## The cockpit frame around the camera. Only the local pilot has one, and only the cockpit view shows it.
var cockpit_interior: CockpitInterior
## Holds every visible part and hitbox, so the animator can bob and tilt the whole body.
var rig: Node3D
## Everything but the legs, when the mech can stand upright: it tips about the hips while the legs stay put.
var body_rig: Node3D
## One pivot node per part. A part hangs from its parent part's pivot, so joints follow limbs.
var pivots: Dictionary = {}
var animator: MechAnimator

var _part_defs: Dictionary = {}
var _part_meshes: Dictionary = {}
var _hitboxes: Dictionary = {}
var _base_colors: Dictionary = {}
## Extra visual pieces of a part: part id -> [[material, base colour], ...]
var _piece_materials: Dictionary = {}
## The visible gun model of each ranged mount, by mount id.
var _guns: Dictionary = {}
var _charge_player: AudioStreamPlayer3D
var _own_rids: Array[RID] = []
var _aim_pivot: Node3D
var _aim_base_y: float = 0.0
var _aim_base: Vector3 = Vector3.ZERO
var _third_pivot: Node3D
## Free look: while the pilot holds the free look button, the mouse turns the view (cockpit or
## third-person camera) without moving the aim, as this offset from it. Let go and the view swings
## back to the aim. It is the local player's view only: nothing about it is sent online.
var free_look: bool = false
var look_yaw: float = 0.0
var look_pitch: float = 0.0
## How far up the third-person camera swings round before it stays put and tilts (radians).
var _third_orbit_max: float = PI * 0.5
var _dead: bool = false
var _jump_cooldown: float = 0.0
## Where the aim pointed in the world last frame, so Halo handling can keep it still while the
## body turns under it (zero until the first frame).
var _held_dir: Vector3 = Vector3.ZERO
var _rng := RandomNumberGenerator.new()
## Lock-on rockets: the enemy the aim is locking on to, and how far the lock has got (1: locked).
var lock_target: Mech = null
var lock_ratio: float = 0.0
## Countermeasure equipment (flares, smoke): uses left this life, and seconds until the next.
var countermeasure_charges: int = 0
var countermeasure_cooldown: float = 0.0
## Until when (msec) flares stop anything locking on to this mech.
var jammed_until: int = 0
## The Thruster: seconds of the charge left, how long a whole one lasts, which way and how fast.
var dash_left: float = 0.0
var dash_time: float = 0.5
var dash_dir: Vector3 = Vector3.ZERO
var dash_speed: float = 0.0
## The Energy Shield (a weapon): seconds it stays up (0: down), seconds until it can go up again,
## and who it has already rammed this time.
var shield_left: float = 0.0
var shield_recharge: float = 0.0
var _shield_rammed: Array = []
var _shield_mesh: MeshInstance3D
## The Side Blades: whether they are out (while their button is held), how far they have swung out (0 folded, 1 out), the two
## katanas (left, right) and when each enemy was last cut (msec), so a blade resting on it does not
## cut it every frame.
var blades_out: bool = false
var blades_unfold: float = 0.0
var _katanas: Array[Node3D] = []
var _blade_cuts: Dictionary = {}


## `upgrades` are story mode's part upgrade levels ({"armour": 2, ...}; PartUpgrades).
static func create(mech_id: String, ruleset: Ruleset, loadout: Dictionary = {}, paint: String = "", upgrades: Dictionary = {}) -> Mech:
	var mech := Mech.new()
	mech.setup(mech_id, ruleset, loadout, paint, upgrades)
	return mech


## A display copy for a network client: it does no physics or shooting of its own.
static func create_remote(mech_id: String, ruleset: Ruleset, paint: String = "", loadout: Variant = {}, guns: Variant = {}) -> Mech:
	var mech := Mech.new()
	mech.remote_mode = true
	mech.setup(mech_id, ruleset, loadout if loadout is Dictionary else {}, paint, {"guns": guns} if guns is Dictionary else {})
	return mech


func setup(mech_id: String, ruleset: Ruleset, loadout: Dictionary = {}, paint: String = "", upgrades: Dictionary = {}) -> void:
	def = PartUpgrades.apply(Loadout.apply(GameData.get_entry("mechs", mech_id), loadout, upgrades["guns"] if upgrades.get("guns") is Dictionary else {}), upgrades)
	# Generated guns (Guns): story mode's, or online loot. (Found equipment and perks went in above.)
	if upgrades.get("guns") is Dictionary:
		Guns.apply(def, upgrades["guns"])
	countermeasure_charges = int(def.get("countermeasure", {}).get("charges", 0))
	# The pilot's paint scheme (PaintScheme): body, trim and detail colours.
	PaintScheme.apply(def, paint)
	rules = ruleset
	add_to_group("mechs")
	name = def.get("name", mech_id)
	damage = DamageModel.new(def, ruleset)
	damage.part_disabled.connect(_on_part_disabled)
	damage.destroyed.connect(_on_destroyed)
	var ammo_load := Points.ammo_for(def)
	for mount in def.get("mounts", []):
		var weapon_def: Dictionary = mount["weapon_def"] if mount.get("weapon_def") is Dictionary else GameData.get_entry("weapons", mount["weapon"])
		var weapon := WeaponState.new(mount["id"], weapon_def, str(mount.get("slot", "")))
		weapon.ammo = int(ammo_load.get(mount["id"], weapon.ammo))
		weapons.append(weapon)
	_build_body()
	animator = MechAnimator.new(self)
	# A flyer that can land starts the round on its feet, standing still, until the pilot takes off.
	landed = is_flying() and not def.get("landing", {}).is_empty()


func is_flying() -> bool:
	return def.get("movement", "ground") == "flying"


func is_dead() -> bool:
	return _dead


## On the ground. A display copy cannot ask the physics engine, so it uses what the server said.
func grounded() -> bool:
	return remote_grounded if remote_mode else is_on_floor()


## True if this mech can jump right now: a ground mech, standing on the floor, with the
## ruleset allowing it and the jump recovered.
func can_jump() -> bool:
	return not is_flying() and not _dead and rules.jumping and is_on_floor() \
		and _jump_cooldown <= 0.0 and float(def["base"].get("jump_speed", 0.0)) > 0.0


## Height above the ground to spawn at, so the body starts just above the floor.
func spawn_height() -> float:
	if is_flying() and not landed:
		return float(def["base"].get("spawn_height", 15.0))
	# Standing: high enough that the whole collision box starts just above the ground. The
	# pterodactyl's box hangs below its middle; started inside the ground on a slope it could be
	# pushed down through it instead of up.
	var collider: Dictionary = def["collider"]
	var bottom := _vec3(collider["center"]).y - _vec3(collider["size"]).y * 0.5
	return 0.3 + SPAWN_DROP + maxf(0.0, -bottom)


## Turns this mech into the local player: creates the cameras and makes one current.
func make_player() -> void:
	is_player = true
	cockpit_camera = Camera3D.new()
	cockpit_camera.name = "CockpitCamera"
	cockpit_camera.fov = 80.0
	cockpit_camera.near = 0.2
	cockpit_camera.far = 3000.0
	_aim_pivot.add_child(cockpit_camera)
	cockpit_interior = CockpitInterior.build(def["cockpit_frame"], def["palette"])
	_aim_pivot.add_child(cockpit_interior)
	_attach_nose()

	third_person_camera = Camera3D.new()
	third_person_camera.name = "ThirdPersonCamera"
	third_person_camera.fov = 70.0
	third_person_camera.near = 0.3
	third_person_camera.far = 3000.0
	var tp: Dictionary = def["third_person"]
	third_person_camera.position = Vector3(0.0, float(tp.get("height", 4.0)), float(tp["distance"]))
	# The swing at which the camera comes down to THIRD_CAMERA_CLEARANCE above the feet:
	# height*cos(p) - distance*sin(p) = clearance - pivot height.
	var arm := Vector2(float(tp["distance"]), float(tp.get("height", 4.0)))
	var drop := (THIRD_CAMERA_CLEARANCE - _third_pivot.position.y) / arm.length()
	_third_orbit_max = maxf(0.0, acos(clampf(drop, -1.0, 1.0)) - atan2(arm.x, arm.y))
	_third_pivot.add_child(third_person_camera)

	apply_view_rules()


## Re-checks the camera against the ruleset, e.g. after a rule change.
func apply_view_rules() -> void:
	if not rules.third_person_allowed():
		view_third_person = false
	_update_cameras()


func toggle_view() -> void:
	if not is_player or not rules.third_person_allowed():
		return
	view_third_person = not view_third_person
	_update_cameras()


## Applies damage to a part. Returns the result of DamageModel.apply_damage. `weapon_id` is the
## weapon that did it.
func take_hit(part_id: String, amount: float, attacker: Mech = null, weapon_id: String = "") -> Dictionary:
	if attacker != null and attacker != self and attacker.team == team and not rules.friendly_fire:
		return {"part": part_id, "applied": 0.0, "disabled": false, "destroyed": false}
	# Noted before the damage goes in: a hit that destroys the mech reports it at once, and the
	# kill belongs to whoever landed this hit.
	var entry := {}
	var before_attacker := last_attacker
	var before_weapon := last_weapon
	if attacker != null and attacker != self and not _dead:
		entry = _note_hit(attacker, weapon_id, amount)
	var result := damage.apply_damage(part_id, amount)
	if not entry.is_empty():
		entry["amount"] = float(result["applied"])
		if float(result["applied"]) <= 0.0:
			hit_log.erase(entry)
			last_attacker = before_attacker
			last_weapon = before_weapon
	if result["applied"] > 0.0:
		_refresh_colors()
		result["raw"] = amount
		hit_taken.emit(result)
	return result


## A fire gun: sets a part burning (a fresh fire replaces a weaker one) for `seconds`. `acid`
## is a corrosive gun's: it burns green and armour doesn't help against it.
func ignite(part_id: String, dps: float, seconds: float, attacker: Mech, weapon_id: String, acid: bool = false) -> void:
	if _dead or (attacker != null and attacker.team == team and not rules.friendly_fire):
		return
	var now: Dictionary = burns.get(part_id, {})
	if not now.is_empty() and float(now["dps"]) > dps:
		now["left"] = maxf(float(now["left"]), seconds)
		return
	burns[part_id] = {"dps": dps, "left": seconds, "by": attacker, "weapon": weapon_id, "acid": acid}
	_show_fire(part_id, true, acid)


## A cryo gun: slows the mech for `seconds`.
func chill(seconds: float, attacker: Mech = null) -> void:
	if _dead or (attacker != null and attacker.team == team and not rules.friendly_fire):
		return
	chill_left = maxf(chill_left, seconds)
	damage.chill_mult = CHILL_SPEED


## A shock gun: drains the boost and jams lock-ons for `seconds`.
func emp(seconds: float, attacker: Mech = null) -> void:
	if _dead or (attacker != null and attacker.team == team and not rules.friendly_fire):
		return
	emp_left = maxf(emp_left, seconds)
	boost_left = 0.0
	lock_target = null
	lock_ratio = 0.0


## Burning parts take their damage twice a second; the EMP wears off.
func _tick_ammo_effects(delta: float) -> void:
	emp_left = maxf(0.0, emp_left - delta)
	if emp_left > 0.0:
		boost_left = 0.0
	if chill_left > 0.0:
		chill_left = maxf(0.0, chill_left - delta)
		if chill_left <= 0.0:
			damage.chill_mult = 1.0
	if burns.is_empty():
		return
	_burn_tick -= delta
	var step := _burn_tick <= 0.0
	if step:
		_burn_tick = 0.5
	for part_id: String in burns.keys():
		var burn: Dictionary = burns[part_id]
		burn["left"] = float(burn["left"]) - delta
		if step and not _dead:
			var by: Mech = burn["by"] if is_instance_valid(burn["by"]) else null
			var armor := damage.armor() if bool(burn.get("acid", false)) else 1.0
			take_hit(part_id, float(burn["dps"]) * 0.5 * armor, by, str(burn["weapon"]))
		if float(burn["left"]) <= 0.0 or _dead:
			burns.erase(part_id)
			_show_fire(part_id, false)


## A small flickering flame on a burning part.
func _show_fire(part_id: String, on: bool, acid: bool = false) -> void:
	var holder: Node3D = _part_meshes.get(part_id)
	if holder == null:
		return
	var fire := holder.get_node_or_null("Fire") as MeshInstance3D
	if not on:
		if fire != null:
			fire.queue_free()
		return
	var colour := Color(0.45, 0.95, 0.2, 0.8) if acid else Color(1.0, 0.45, 0.1, 0.8)
	if fire != null:
		(fire.material_override as StandardMaterial3D).albedo_color = colour
		return
	fire = MeshInstance3D.new()
	fire.name = "Fire"
	var sphere := SphereMesh.new()
	sphere.radius = 0.45
	sphere.height = 0.9
	fire.mesh = sphere
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = colour
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire.material_override = material
	fire.position = Vector3.UP * 0.5
	holder.add_child(fire)


## A knockout shot: puts the part it hit out of action in one hit (a head hit knocks the
## pilot out). Falls back to `fallback` damage where a knockout does not apply.
func take_knockout(part_id: String, fallback: float, attacker: Mech = null, weapon_id: String = "") -> Dictionary:
	var amount := damage.knockout_amount(part_id)
	return take_hit(part_id, amount if amount > 0.0 else fallback, attacker, weapon_id)


## A shot that destroys the whole mech outright (the ion cannon), wherever it lands.
func take_kill(attacker: Mech = null, weapon_id: String = "") -> Dictionary:
	if attacker != null and attacker != self and attacker.team == team and not rules.friendly_fire:
		return {"part": "", "applied": 0.0, "disabled": false, "destroyed": false}
	if attacker != null and attacker != self and not _dead:
		_note_hit(attacker, weapon_id, 1000.0)
	var result := damage.kill()
	_refresh_colors()
	result["raw"] = 0.0
	hit_taken.emit(result)
	return result


func _note_hit(attacker: Mech, weapon_id: String, amount: float) -> Dictionary:
	last_attacker = attacker
	last_weapon = weapon_id
	var now := Time.get_ticks_msec()
	while not hit_log.is_empty() and now - int(hit_log[0]["at"]) > HIT_LOG_KEEP_MS:
		hit_log.pop_front()
	var entry := {"attacker": attacker, "weapon": weapon_id, "amount": amount, "at": now}
	hit_log.append(entry)
	return entry


## World position of the weapon mount, used as the muzzle for tracers.
func mount_position(mount_id: String) -> Vector3:
	for mount in def.get("mounts", []):
		if mount["id"] == mount_id and _part_meshes.has(mount["part"]):
			if _guns.has(mount_id):
				var gun: Node3D = _guns[mount_id]
				var muzzle := float(GameData.get_entry("weapons", str(mount["weapon"])).get("muzzle", 0.0))
				return gun.global_transform * Vector3(0.0, 0.0, -muzzle)
			return _part_meshes[mount["part"]].global_position
	return global_position


## Where the scope's eye sits: just behind the breech of the sniper rifle. Vector3.INF if there is none.
func scope_eye() -> Vector3:
	for weapon in weapons:
		if weapon.is_scoped() and _guns.has(weapon.mount_id):
			var gun: Node3D = _guns[weapon.mount_id]
			return gun.global_transform * Vector3(0.0, 0.4, 0.3)
	return Vector3.INF


func aim_origin() -> Vector3:
	return _aim_pivot.global_position


func aim_direction() -> Vector3:
	return -_aim_pivot.global_transform.basis.z


## Where shots fired now would hit: the first wall, ground or mech along the aim, or a point far
## along it when nothing is in the way. The third-person crosshair is drawn here.
func aim_point(reach: float = 2000.0) -> Vector3:
	var origin := aim_origin()
	var end := origin + aim_direction() * reach
	var query := PhysicsRayQueryParameters3D.create(origin, end, LAYER_WORLD | LAYER_HITBOX)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = _own_rids
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return end if hit.is_empty() else hit["position"]


## Copies a damage state from the server (used when a mech first appears on a client).
func mirror_state(state: Dictionary) -> void:
	damage.import_state(state)
	if damage.is_destroyed():
		_dead = true
		controls.clear()
	_refresh_colors()


func _physics_process(delta: float) -> void:
	if remote_mode:
		# A display copy only animates. The local player's copy still turns its own head at once.
		if is_player and not _dead:
			_update_aim()
			for weapon in weapons:
				if weapon.is_charged():
					weapon.show_charge((controls.fire_primary or controls.fire_secondary) if weapon.is_two_slot() else (controls.fire_primary if weapon.slot() == "primary" else controls.fire_secondary), delta)
		else:
			_apply_aim_pivots()
		_animate(delta)
		_show_shield()
		_update_blades(delta)
		return
	for weapon in weapons:
		weapon.tick(delta)
	_tick_ammo_effects(delta)
	_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	if _dead:
		_fall(delta)
		_animate(delta)
		return
	_update_aim()
	Guidance.update_lock(self, delta)
	if sniping and (not controls.is_idle_movement() or _dead or not _sniper_online()):
		set_sniping(false)
	# A flyer under power is diving, not falling: only a landed one can fall.
	var falling := -velocity.y if not (is_flying() and not landed) else 0.0
	var was_down := is_on_floor()
	_move(delta)
	dash_left = maxf(0.0, dash_left - delta)
	if not was_down and is_on_floor():
		_land_hard(falling)
	_update_shield(delta)
	_update_blades(delta)
	_cut_with_blades()
	_animate(delta)
	_handle_fire(delta)


## Fall damage: hitting the ground faster than the safe speed hurts the legs (or the mech's
## fall_parts), more the faster it came down. Only the mech that is really simulated takes it; the
## damage reaches everyone else like any other hit.
func _land_hard(speed: float) -> void:
	var over := speed - Points.fall("safe_speed")
	if over <= 0.0:
		return
	var amount := over * Points.fall("damage_per_speed")
	for part_id: String in fall_parts():
		if _dead:
			return
		take_hit(part_id, amount)


## The parts a hard landing hurts: the mech's "fall_parts" if it lists them, otherwise its legs.
func fall_parts() -> Array[String]:
	var parts: Array[String] = []
	for part_id: Variant in def.get("fall_parts", []):
		parts.append(str(part_id))
	if parts.is_empty():
		for part: Dictionary in def["parts"]:
			if part.get("kind", "") == "leg":
				parts.append(str(part["id"]))
	if parts.is_empty():
		parts.append("torso")
	return parts


func _animate(delta: float) -> void:
	animator.update(delta)
	_update_charge_glow()
	if is_player and cockpit_camera != null:
		# Looking back through the scope, the mech's own tail would fill the view: hide it.
		var hide_tail := sniping and not view_third_person
		if cockpit_interior.visible != (not view_third_person and not sniping):
			_show_cockpit()
		for part in def["parts"]:
			if part.get("kind", "") == "tail" and _part_meshes.has(part["id"]):
				_part_meshes[part["id"]].visible = not hide_tail
		# The scope narrows the view: a zoom of 4 shows a quarter of the width.
		var narrow := 1.0 / maxf(scope_zoom, 1.0)
		cockpit_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(80.0) * 0.5) * narrow))
		third_person_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(70.0) * 0.5) * narrow))
	# The cockpit camera follows only a share of the body bob, set by the player's head bob setting.
	var eye := scope_eye()
	if sniping and eye != Vector3.INF:
		# Scoped, the pilot looks along the rifle from the tail, so the view and the shot start there.
		_aim_pivot.global_position = eye
	else:
		# The view sinks fully with the body's posture (crouching, landing); only a share of the bob.
		var rest := Vector3(_aim_base.x, _aim_base_y + animator.bob_y * GameSettings.head_bob + animator.posture_y, _aim_base.z)
		if rest != _aim_pivot.position:
			_aim_pivot.position = rest


func _update_aim() -> void:
	_settle_look(get_physics_process_delta_time())
	_hold_aim()
	var base: Dictionary = def["base"]
	var twist := deg_to_rad(float(base["twist_limit_deg"]))
	var pitch_min := deg_to_rad(float(base["pitch_min_deg"]))
	var pitch_max := deg_to_rad(float(base["pitch_max_deg"]))
	if controls.center_aim:
		aim_yaw = 0.0
		aim_pitch = 0.0
		controls.center_aim = false
	var wanted_yaw := aim_yaw + controls.aim_yaw_delta
	var wanted_pitch := aim_pitch + controls.aim_pitch_delta
	if not is_nan(controls.aim_yaw_target):
		# A server is told where the pilot is aiming, not how far they turned.
		wanted_yaw = controls.aim_yaw_target
		wanted_pitch = controls.aim_pitch_target
		if controls.aim_world:
			# A world heading and elevation: turn them into the body's own angles.
			var local := global_transform.basis.orthonormalized().inverse() * _aim_dir(wanted_yaw, wanted_pitch)
			wanted_yaw = atan2(-local.x, -local.z)
			wanted_pitch = asin(clampf(local.y, -1.0, 1.0))
	if sniping or realigning:
		# While turning round the aim may point anywhere; the body swings under it.
		aim_yaw = wrapf(wanted_yaw, -PI, PI)
	elif twist >= PI:
		# A twist limit of 180 degrees or more means the aim can spin freely all the way round.
		aim_yaw = wrapf(wanted_yaw, -PI, PI)
	else:
		aim_yaw = clampf(wanted_yaw, -twist, twist)
	aim_pitch = clampf(wanted_pitch, pitch_min, pitch_max)
	controls.aim_yaw_delta = 0.0
	controls.aim_pitch_delta = 0.0
	_apply_aim_pivots()
	_held_dir = aim_world_dir()


## True while Ghost handling steers this mech: on its feet, not scoped and not swinging back.
func ghost_steering() -> bool:
	return controls.steer_to_aim and not _dead and not sniping and not realigning \
			and not (is_flying() and not landed)


## True while Banshee handling flies this mech: in the air with Halo handling on.
func banshee_steering() -> bool:
	return controls.banshee and not _dead and is_flying() and not landed


## True while the aim is held still in the world and the body follows it (Ghost or Banshee).
func aim_held() -> bool:
	return ghost_steering() or banshee_steering()


## The direction of an aim given as a heading and an elevation (the same maths for the body's own
## angles and for world angles).
static func _aim_dir(yaw: float, pitch: float) -> Vector3:
	return Vector3(-cos(pitch) * sin(yaw), sin(pitch), -cos(pitch) * cos(yaw))


## Where the aim points in the world.
func aim_world_dir() -> Vector3:
	return global_transform.basis.orthonormalized() * _aim_dir(aim_yaw, aim_pitch)


## Halo handling keeps the aim fixed in the world: when the body turns or pitches, the aim (which is
## measured from the body) turns back by the same amount, so the view stays put and the body catches up.
func _hold_aim() -> void:
	if aim_held() and _held_dir != Vector3.ZERO:
		var local := global_transform.basis.orthonormalized().inverse() * _held_dir
		var base: Dictionary = def["base"]
		var twist := deg_to_rad(float(base["twist_limit_deg"]))
		aim_yaw = atan2(-local.x, -local.z)
		if twist < PI:
			aim_yaw = clampf(aim_yaw, -twist, twist)
		aim_pitch = clampf(asin(clampf(local.y, -1.0, 1.0)), deg_to_rad(float(base["pitch_min_deg"])), deg_to_rad(float(base["pitch_max_deg"])))
		_apply_aim_pivots()
	_held_dir = aim_world_dir()


## How fast the legs turn: Ghost handling turns quicker, but less while boosting.
func _turn_scale() -> float:
	if not ghost_steering():
		return 1.0
	var boost := Points.ghost("boost_turn_mult") if sprint_mult() > 1.0 else 1.0
	return Points.ghost("turn_mult") * boost


## Ghost handling drives slower in reverse.
func _reverse_scale() -> float:
	return Points.ghost("reverse_mult") if ghost_steering() and controls.throttle < 0.0 else 1.0


func _apply_aim_pivots() -> void:
	_aim_pivot.rotation = Vector3(aim_pitch, aim_yaw, 0.0)
	# Looking up, the third-person camera swings down behind the mech only until it is near the
	# ground (any further and it would go under it); past that it stays put and tilts up on its own.
	# Free look swings it round the mech too.
	var view_pitch := clampf(aim_pitch + look_pitch, -PI * 0.49, PI * 0.49)
	var orbit := minf(view_pitch, _third_orbit_max)
	_third_pivot.rotation = Vector3(orbit, aim_yaw + look_yaw, 0.0)
	if third_person_camera != null:
		third_person_camera.rotation.x = view_pitch - orbit
	if cockpit_camera != null:
		# In the cockpit the pilot turns their head inside the cockpit, which turns with them.
		var head := Vector3(clampf(look_pitch, -PI * 0.49 - aim_pitch, PI * 0.49 - aim_pitch), look_yaw, 0.0)
		cockpit_camera.rotation = head
		if cockpit_interior != null:
			cockpit_interior.look(head)


## Turns the view by this much while free look is held (radians; the mouse and right stick).
func add_look(yaw: float, pitch: float) -> void:
	if not free_look:
		return
	look_yaw = clampf(look_yaw + yaw, -LOOK_YAW_LIMIT, LOOK_YAW_LIMIT)
	look_pitch = clampf(look_pitch + pitch, -LOOK_PITCH_LIMIT, LOOK_PITCH_LIMIT)


## Whether the view is turned away from the aim (free look held, or still swinging back).
func looking_around() -> bool:
	return free_look or look_yaw != 0.0 or look_pitch != 0.0


## Lets go of free look smoothly: the view swings back to the aim.
func _settle_look(delta: float) -> void:
	if free_look and (sniping or _dead):
		free_look = false
	if free_look or (look_yaw == 0.0 and look_pitch == 0.0):
		return
	var keep := exp(-LOOK_RETURN_RATE * delta)
	look_yaw *= keep
	look_pitch *= keep
	if absf(look_yaw) < 0.002 and absf(look_pitch) < 0.002:
		look_yaw = 0.0
		look_pitch = 0.0


## Seconds of boost in a full tank (flying mechs).
func boost_capacity() -> float:
	return Points.flight("boost_time") * float(def.get("energy_mult", 1.0))


## 0 to 1: how much boost is left.
func boost_ratio() -> float:
	return clampf(boost_left / boost_capacity(), 0.0, 1.0)


## Sets the boost from what the server reports (a display copy does not work it out itself).
func set_boost(ratio: float, locked: bool) -> void:
	boost_left = clampf(ratio, 0.0, 1.0) * boost_capacity()
	boost_locked = locked


## A flying mech holds Space to boost: faster in every direction, for a tank of 10 seconds. When the
## tank runs empty the boost is locked until it has refilled, which takes the cooldown.
func _update_boost(delta: float) -> void:
	var capacity := boost_capacity()
	var moving := true  # a flyer is always moving
	boosting = is_flying() and not landed and rules.sprinting and controls.sprint and moving and not boost_locked and boost_left > 0.0
	if boosting:
		boost_left = maxf(0.0, boost_left - delta)
		if boost_left <= 0.0:
			boost_locked = true
			boosting = false
	else:
		boost_left = minf(capacity, boost_left + capacity / Points.flight("boost_cooldown") * float(def.get("recharge_mult", 1.0)) * delta)
		if boost_locked and boost_left >= capacity:
			boost_locked = false


func _sniper_online() -> bool:
	for weapon in weapons:
		if weapon.is_scoped() and damage.mount_online(weapon.mount_id):
			return true
	return false


## Engages or leaves sniper mode. Leaving it turns the mech back round until the aim is inside its
## normal twist again (see _sniper_turn).
func set_sniping(on: bool) -> void:
	if on == sniping:
		return
	sniping = on
	if on:
		realigning = false
		scope_zoom = float(sniper_scope().get("start_zoom", 4.0))
		for weapon in weapons:
			if weapon.is_scoped():
				Sfx.play_at(get_parent(), str(weapon.def.get("sound_aim", "")), global_position + Vector3.UP * 3.0, 0.0, 1.0, team)
	else:
		scope_zoom = 1.0
		var twist := deg_to_rad(float(def["base"]["twist_limit_deg"]))
		realigning = twist < PI and absf(aim_yaw) > twist


## The scope settings of the first scoped weapon this mech carries, or an empty dictionary.
func sniper_scope() -> Dictionary:
	for weapon in weapons:
		if weapon.is_scoped():
			return weapon.def["scope"]
	return {}


## Zooms the scope in (positive) or out (negative) by notches.
func zoom_scope(notches: float) -> void:
	if not sniping:
		return
	var scope := sniper_scope()
	scope_zoom = clampf(scope_zoom * pow(1.25, notches), float(scope.get("min_zoom", 2.0)), float(scope.get("max_zoom", 16.0)))


## True once the tail points at the aim (the aim is straight behind the body).
func sniper_aligned() -> bool:
	return PI - absf(wrapf(aim_yaw, -PI, PI)) < deg_to_rad(4.0)


## In sniper mode the mech stands still and swings round until its tail points along the aim,
## which stays fixed in the world. Afterwards it swings back until the aim is inside its normal
## twist limit. A server waits for the pilot to confirm the world aim before it turns.
func _sniper_turn(delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	_slide()
	if not is_nan(controls.aim_yaw_target) and not controls.aim_world:
		return
	var a := wrapf(aim_yaw, -PI, PI)
	var needed := 0.0
	if sniping:
		needed = a - (PI if a >= 0.0 else -PI)
	else:
		var limit := deg_to_rad(float(def["base"]["twist_limit_deg"]))
		if absf(a) <= limit:
			realigning = false
			return
		needed = a - signf(a) * limit * 0.9
	# A steady turn that stops exactly when lined up (easing in made it creep on for seconds, so the
	# legs kept shuffling and the scope kept drifting).
	var rate := float(def["base"]["turn_rate"]) * 1.5 * damage.turn_mult() * delta
	var step := clampf(needed, -rate, rate)
	if absf(needed) < 0.0005:
		return
	rotation.y += step
	aim_yaw = wrapf(aim_yaw - step, -PI, PI)
	_apply_aim_pivots()


## Speed multiplier while sprinting on the ground: Shift held, moving forward, ruleset allows it.
## Flying mechs boost instead (see _update_boost).
func sprint_mult() -> float:
	if crouching:
		return float(Points.table().get("crouch", {}).get("speed_mult", 1.0))
	if controls.sprint and rules.sprinting and controls.throttle > 0.0:
		return float(Points.table().get("sprint", {}).get("speed_mult", 1.0))
	return 1.0


func _move(delta: float) -> void:
	if is_flying() or sniping or realigning:
		crouching = false
	if is_flying():
		if landed:
			_walk_landed(delta)
		else:
			_fly(delta)
		return
	if sniping or realigning:
		_sniper_turn(delta)
		return
	var base: Dictionary = def["base"]
	var c := controls
	crouching = is_on_floor() and c.vertical < -0.5 and not c.jump and not _dead
	# Turning right is a clockwise (negative) rotation about Y.
	rotation.y -= c.turn * float(base["turn_rate"]) * damage.turn_mult() * _turn_scale() * delta

	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	var wish := forward * c.throttle + right * c.strafe
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target := wish * float(base["speed"]) * damage.speed_mult() * sprint_mult() * _reverse_scale()

	# In the air a mech can steer only a little, so a jump commits it to a direction. Ghost
	# handling picks up and sheds speed a little more slowly, so the mech slides into turns.
	var ground_accel := Points.ghost("accel") if ghost_steering() else GROUND_ACCEL
	var accel := ground_accel if is_on_floor() else AIR_CONTROL
	var flat := Vector2(velocity.x, velocity.z).lerp(Vector2(target.x, target.z), clampf(accel * delta, 0.0, 1.0))
	velocity.x = flat.x
	velocity.z = flat.y
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	if c.jump and can_jump():
		velocity.y = float(base["jump_speed"]) * damage.speed_mult()
		_jump_cooldown = float(base.get("jump_cooldown", 0.8))
	_slide()
	_hold_aim()


## The most a flying mech can fly, in m/s along its nose: its speed stat times the flight multiplier,
## and faster again while boosting.
func top_air_speed() -> float:
	var top := float(def["base"]["speed"]) * damage.speed_mult() * Points.flight("max_speed_mult")
	return top * (Points.flight("boost_speed_mult") if boosting else 1.0)


## The speed below which a flying mech stalls. Damaged wings give less lift, so it stalls sooner.
func stall_air_speed() -> float:
	var top := float(def["base"]["speed"]) * damage.speed_mult() * Points.flight("max_speed_mult")
	return top * Points.flight("stall_fraction") / maxf(damage.lift_mult(), 0.2)


## Flying like a plane. A flyer is always moving along its nose. Shift and Ctrl set the
## throttle, A and D bank and turn, W and S pitch the nose down and up (Q and E nudge the
## rudder). Climbing and turning cost speed and diving gains it. Below the stall speed the
## wings stop lifting: the controls go soft, the nose drops and the mech falls until it picks
## speed up again.
func _fly(delta: float) -> void:
	if banshee_steering():
		_fly_banshee(delta)
		return
	if controls.vtol and vtol_hover:
		_hover_vtol(delta)
		return
	var c := controls
	_update_boost(delta)
	# Close to the ground and slowed down (and not pulling up): settle onto it and walk. Stalled and
	# resting on something counts too, even with a hole or a drop under its middle (a broken floor, the
	# edge of a roof), or it could never get up again.
	var landing: Dictionary = def.get("landing", {})
	_takeoff_grace = maxf(0.0, _takeoff_grace - delta)
	if not landing.is_empty() and _takeoff_grace <= 0.0 and c.vertical < 0.3 and not c.vtol:
		var cruise_speed := float(def["base"]["speed"]) * damage.speed_mult() * Points.flight("max_speed_mult") * Points.flight("cruise_fraction")
		if air_speed < cruise_speed * 0.8 and ((stalled and is_on_floor()) or _ground_gap() < float(landing.get("touch_height", 3.0))):
			_land()
			_walk_landed(delta)
			return
	var top := top_air_speed()
	var cruise := float(def["base"]["speed"]) * damage.speed_mult() * Points.flight("max_speed_mult") * Points.flight("cruise_fraction")
	var idle := top / maxf(1.0, Points.flight("boost_speed_mult") if boosting else 1.0) * Points.flight("idle_fraction")
	var stall := stall_air_speed()
	if air_speed < 0.0:
		air_speed = cruise
	# The throttle sets the speed it settles at: idle when pulled right back, the top when pushed.
	var target := cruise
	if c.throttle < 0.0:
		target = lerpf(cruise, idle, -c.throttle)
	elif c.throttle > 0.0:
		target = lerpf(cruise, top, c.throttle)
	if boosting:
		target = top
	air_speed += (target - air_speed) * clampf(Points.flight("throttle_response") * delta, 0.0, 1.0)
	# Gravity: climbing bleeds speed, diving builds it.
	air_speed -= sin(flight_pitch) * Points.flight("gravity_coupling") * delta
	air_speed = clampf(air_speed, 0.0, top * 1.4)

	if c.vtol and air_speed < stall:
		# Too slow for the wings: a VTOL swings its jets down and hovers instead of stalling.
		vtol_hover = true
		stalled = false
		_sink = 0.0
		return
	var lift_factor := clampf(air_speed / stall, 0.0, 1.0)
	stalled = lift_factor < 1.0
	var max_pitch := deg_to_rad(Points.flight("max_pitch_deg"))
	flight_pitch += c.vertical * Points.flight("pitch_rate") * lift_factor * delta
	if stalled:
		flight_pitch = move_toward(flight_pitch, -1.0, (1.0 - lift_factor) * Points.flight("stall_nose_drop") * delta)
	flight_pitch = clampf(flight_pitch, -max_pitch, max_pitch)
	# Turning right banks right: a negative roll. The bank is what turns the nose.
	var roll_target := -c.turn * deg_to_rad(Points.flight("max_roll_deg")) * lift_factor
	flight_roll = move_toward(flight_roll, roll_target, Points.flight("roll_rate") * delta)
	var turn_scale := clampf(air_speed / maxf(cruise, 1.0), 0.6, 1.2)
	rotation.y += sin(flight_roll) * Points.flight("turn_rate") * damage.turn_mult() * turn_scale * delta
	rotation.y -= c.strafe * Points.flight("rudder_rate") * lift_factor * delta
	rotation.x = flight_pitch
	rotation.z = flight_roll

	if stalled:
		_sink = minf(_sink + GRAVITY * (1.0 - lift_factor) * delta, 55.0)
	else:
		_sink = maxf(0.0, _sink - 60.0 * delta)
	var forward := -global_transform.basis.z
	velocity = forward * air_speed + Vector3.DOWN * _sink
	_slide()

	for index in get_slide_collision_count():
		var hit := get_slide_collision(index)
		if hit.get_normal().y > 0.7:
			# Belly on the ground: the nose cannot point into it, and it skids to a stop.
			flight_pitch = maxf(flight_pitch, 0.0)
			air_speed = maxf(0.0, air_speed - 25.0 * delta)
			_sink = 0.0
		else:
			# Struck a wall or a cliff.
			air_speed *= 0.6

	if global_position.y > altitude_limit:
		global_position.y = altitude_limit
		velocity.y = minf(velocity.y, 0.0)
		flight_pitch = minf(flight_pitch, 0.0)


## Flying like the Banshee in Halo: the nose turns and pitches toward where the pilot looks, so the
## mouse steers. W and S fly forward and back along the nose, A and D strafe, Space and Ctrl rise and
## sink, and Shift boosts along the nose (turning less sharply). With no keys held it slows to a
## hover; it never stalls. Sinking onto the ground slowly lands it.
func _fly_banshee(delta: float) -> void:
	var c := controls
	_update_boost(delta)
	_takeoff_grace = maxf(0.0, _takeoff_grace - delta)
	stalled = false
	_sink = 0.0
	var gain := Points.banshee("steer_gain")
	var steer := damage.turn_mult() * (Points.banshee("boost_turn_mult") if boosting else 1.0)
	# A positive aim yaw is to the left, and a left turn is a positive rotation about Y.
	var turn := clampf(aim_yaw * gain, -1.0, 1.0)
	rotation.y += turn * Points.banshee("turn_rate") * steer * delta
	var max_pitch := deg_to_rad(Points.flight("max_pitch_deg"))
	flight_pitch = clampf(flight_pitch + clampf(aim_pitch * gain, -1.0, 1.0) * Points.banshee("pitch_rate") * steer * delta, -max_pitch, max_pitch)
	# Lean into turns and strafes (a left turn banks left: a positive roll).
	var bank := deg_to_rad(Points.banshee("max_bank_deg"))
	flight_roll = move_toward(flight_roll, clampf(turn - c.strafe * 0.6, -1.0, 1.0) * bank, Points.flight("roll_rate") * delta)
	rotation.x = flight_pitch
	rotation.z = flight_roll

	var top := float(def["base"]["speed"]) * damage.speed_mult() * Points.flight("max_speed_mult")
	var nose := -Basis.from_euler(Vector3(flight_pitch, rotation.y, 0.0)).z
	var side := Basis(Vector3.UP, rotation.y).x
	var ahead := c.throttle * (Points.banshee("reverse_mult") if c.throttle < 0.0 else 1.0)
	if boosting:
		ahead = Points.flight("boost_speed_mult")
	var target := nose * ahead * top * Points.banshee("speed_mult") \
			+ side * c.strafe * top * Points.banshee("strafe_mult") \
			+ Vector3.UP * c.vertical * top * Points.banshee("climb_mult")
	velocity = velocity.lerp(target, clampf(Points.banshee("accel") * delta, 0.0, 1.0))
	_slide()
	air_speed = velocity.length()

	if global_position.y > altitude_limit:
		global_position.y = altitude_limit
		velocity.y = minf(velocity.y, 0.0)
	# Settled onto the ground, slowly and not climbing: stand up and walk.
	if not def.get("landing", {}).is_empty() and _takeoff_grace <= 0.0 and is_on_floor() \
			and c.vertical <= 0.0 and Vector2(velocity.x, velocity.z).length() < top * 0.25:
		_land()
		velocity = Vector3.ZERO
	_hold_aim()


## Puts a flyer straight into the air at its old spawn height, flying (it normally starts landed).
## Used by tests and anywhere a flyer must start airborne.
func start_airborne() -> void:
	landed = false
	vtol_hover = false
	air_speed = -1.0
	velocity = Vector3.ZERO
	global_position.y = spawn_height()


## The forward speed at which a hovering VTOL becomes a jet.
func vtol_transition_speed() -> float:
	return stall_air_speed() * Points.vtol("transition_mult")


## A VTOL hovering on its jets, like the jets in Battlefield: W and S rise and sink, A and D yaw, Q
## and E strafe, Shift pushes it forward with the nose dipped and Ctrl brakes. Pushed past the
## transition speed it becomes a jet and flies on its wings. Sinking onto the ground slowly lands it.
func _hover_vtol(delta: float) -> void:
	var c := controls
	boosting = false
	stalled = false
	_sink = 0.0
	_takeoff_grace = maxf(0.0, _takeoff_grace - delta)
	rotation.y -= c.turn * Points.vtol("yaw_rate") * damage.turn_mult() * delta
	var ahead := -Basis(Vector3.UP, rotation.y).z
	var side := Basis(Vector3.UP, rotation.y).x
	var transition := vtol_transition_speed()
	var forward_target := c.throttle * transition * Points.vtol("hover_speed_mult") if c.throttle > 0.0 else 0.0
	var target := ahead * forward_target * damage.speed_mult() \
			+ side * c.strafe * Points.vtol("strafe_speed") * damage.speed_mult() \
			+ Vector3.UP * c.vertical * Points.vtol("climb_speed") * damage.lift_mult()
	# Ctrl brakes harder than letting go.
	var accel := Points.vtol("accel") * (2.0 if c.throttle < 0.0 else 1.0)
	velocity = velocity.lerp(target, clampf(accel * delta, 0.0, 1.0))
	# The nose dips as it pushes forward and it leans into strafes.
	var tilt := deg_to_rad(Points.vtol("tilt_deg"))
	flight_pitch = move_toward(flight_pitch, -maxf(c.throttle, 0.0) * tilt, 1.0 * delta)
	flight_roll = move_toward(flight_roll, -c.strafe * tilt, 1.5 * delta)
	rotation.x = flight_pitch
	rotation.z = flight_roll
	_slide()
	var forward_speed := velocity.dot(ahead)
	air_speed = maxf(forward_speed, 0.0)
	if global_position.y > altitude_limit:
		global_position.y = altitude_limit
		velocity.y = minf(velocity.y, 0.0)
	if c.throttle > 0.0 and forward_speed >= transition:
		# Fast enough: the jets swing back and it flies on its wings.
		vtol_hover = false
		air_speed = forward_speed
		flight_pitch = 0.0
		return
	if not def.get("landing", {}).is_empty() and _takeoff_grace <= 0.0 and is_on_floor() \
			and c.vertical <= 0.0 and Vector2(velocity.x, velocity.z).length() < 4.0:
		_land()
		velocity = Vector3.ZERO


## How far the body is above the ground straight below it (INF when there is none close by).
func _ground_gap() -> float:
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * 8.0, LAYER_WORLD)
	query.exclude = _own_rids
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return INF if hit.is_empty() else global_position.y - float(hit["position"].y)


## Puts a flyer down on its feet: level, and no longer moving along its nose.
func _land() -> void:
	landed = true
	air_speed = -1.0
	flight_pitch = 0.0
	flight_roll = 0.0
	_sink = 0.0
	rotation.x = 0.0
	rotation.z = 0.0
	boosting = false
	vtol_hover = false


## Walking on its feet, slowly: the legs, not the wings, carry a landed flyer. Space takes off again.
func _walk_landed(delta: float) -> void:
	var landing: Dictionary = def["landing"]
	var c := controls
	if c.jump and _jump_cooldown <= 0.0:
		_take_off()
		return
	rotation.y -= c.turn * float(landing.get("turn_rate", 1.5)) * damage.turn_mult() * _turn_scale() * delta
	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	var wish := forward * c.throttle + right * c.strafe
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target := wish * float(landing.get("walk_speed", 5.0)) * damage.speed_mult() * _reverse_scale()
	var flat := Vector2(velocity.x, velocity.z).lerp(Vector2(target.x, target.z), clampf(GROUND_ACCEL * delta, 0.0, 1.0))
	velocity.x = flat.x
	velocity.z = flat.y
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	_slide()
	_hold_aim()


## Lifts off from the ground at cruise speed with the nose a little up, and does not settle again
## for a moment.
func _take_off() -> void:
	landed = false
	_takeoff_grace = 1.5
	_jump_cooldown = 0.5
	air_speed = float(def["base"]["speed"]) * damage.speed_mult() * Points.flight("max_speed_mult") * Points.flight("cruise_fraction")
	flight_pitch = deg_to_rad(15.0)
	flight_roll = 0.0
	_sink = 0.0
	global_position.y += 0.6
	if controls.banshee or controls.vtol:
		# The Banshee and the VTOL lift straight up and hover, level, instead of launching along
		# the nose like a plane.
		flight_pitch = 0.0
		velocity = Vector3.UP * 8.0
		vtol_hover = controls.vtol


func _fall(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, clampf(2.0 * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, 0.0, clampf(2.0 * delta, 0.0, 1.0))
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	_slide()


func _handle_fire(delta: float) -> void:
	# F switches the sniper scope on and off.
	var equip_pressed := controls.use_equipment and not _equip_was_down
	_equip_was_down = controls.use_equipment
	if equip_pressed and _sniper_online():
		set_sniping(not sniping)
	elif equip_pressed and not Countermeasures.kind(self).is_empty() and countermeasure_charges > 0 and countermeasure_cooldown <= 0.0 and not _dead:
		countermeasure_charges -= 1
		countermeasure_cooldown = float(Countermeasures.settings(self).get("cooldown", 3.0))
		Countermeasures.use(self)
	countermeasure_cooldown = maxf(0.0, countermeasure_cooldown - delta)
	for weapon in weapons:
		if sniping and not weapon.is_scoped():
			continue  # the guns are put away while the mech is lined up for the sniper
		var wanted := false
		if weapon.is_two_slot():
			wanted = controls.fire_primary or controls.fire_secondary
		else:
			match weapon.slot():
				"primary":
					wanted = controls.fire_primary
				"secondary":
					wanted = controls.fire_secondary
				"melee":
					wanted = controls.fire_melee
				"equipment":
					# Equipment that is a weapon (the pterodactyl's Air Bomb) drops on F.
					wanted = controls.use_equipment and weapon.is_bomb()
		var usable := weapon.ready_to_fire() and weapon.has_ammo(rules) and damage.mount_online(weapon.mount_id)
		if weapon.def.has("blades"):
			# Held, not fired: the blades are out while the button is down, folded when it is let go.
			var out := wanted and not _dead and damage.mount_online(weapon.mount_id)
			if out != blades_out:
				blades_out = out
				_blade_cuts.clear()
				if out:
					_weapon_sound(weapon)
			continue
		if weapon.def.has("shield"):
			# Switched, not fired: each press raises or drops the shield.
			var pressed := wanted and not weapon.button_was_down
			weapon.button_was_down = wanted
			if pressed and not _dead and damage.mount_online(weapon.mount_id):
				_toggle(weapon)
			continue
		if weapon.is_scoped():
			# With the scope up, clicking either fire button fires at once (if the tail is on the
			# aim). One shot per click: holding the button does not fire again, and a button
			# already held when the scope came up does not fire.
			wanted = controls.fire_primary or controls.fire_secondary
			var fresh_press := wanted and not weapon.button_was_down
			weapon.button_was_down = wanted
			if sniping and fresh_press and usable and sniper_aligned():
				weapon.consume(rules)
				_fire(weapon)
			continue
		if weapon.is_charged():
			# Hold to cock it, let go to fire. The longer the hold, the higher the burst. It can be
			# cocked straight after a shot, while it is still cooling down; let go before the
			# cool-down ends and the shot waits, then goes off the moment it can.
			var chargeable := weapon.has_ammo(rules) and damage.mount_online(weapon.mount_id)
			if weapon.queued_charge > 0.0:
				if not chargeable:
					weapon.queued_charge = 0.0
				elif weapon.ready_to_fire():
					_fire_charged(weapon, weapon.queued_charge)
					weapon.queued_charge = 0.0
				continue
			if wanted and chargeable:
				if weapon.charge_time <= 0.0:
					_start_charge_sound(weapon)
				weapon.charge_time = minf(weapon.charge_time + delta, weapon.charge_max())
				continue
			if weapon.charge_time <= 0.0:
				continue
			var held := weapon.charge_time
			weapon.charge_time = 0.0
			_stop_charge_sound()
			if not chargeable:
				continue
			if weapon.needs_full_charge() and held < weapon.charge_max() - 0.001:
				continue  # let go too soon: the shot is lost
			if not weapon.ready_to_fire():
				weapon.queued_charge = held  # still cooling down: fire as soon as it can
				continue
			_fire_charged(weapon, held)
			continue
		if not weapon.trigger(wanted) or not usable:
			continue
		weapon.consume(rules)
		_fire(weapon)


## Fires a cocked weapon, held for `held` seconds.
func _fire_charged(weapon: WeaponState, held: float) -> void:
	weapon.consume(rules)
	if weapon.def.has("projectile"):
		_launch(weapon, weapon.burst_height(held))
	else:
		_fire(weapon)


func _fire(weapon: WeaponState) -> void:
	if weapon.is_melee():
		play_strike(weapon.mount_id)
		melee_struck.emit(weapon.mount_id)
	if weapon.def.has("projectile"):
		_launch(weapon)
		return
	_weapon_sound(weapon)
	if not weapon.is_melee():
		begin_shot()
	# A splitter laser sends out several beams at once.
	for ray in maxi(1, int(weapon.def.get("pellets", 1))):
		_fire_ray(weapon)


## One straight, instant shot (or strike) along the aim.
func _fire_ray(weapon: WeaponState) -> void:
	var origin := aim_origin()
	var dir := aim_direction()
	var spread := deg_to_rad(weapon.spread_deg())
	if spread > 0.0:
		dir = _apply_spread(dir, spread)
	var reach := float(weapon.def["range"])
	var end := origin + dir * reach

	var query := PhysicsRayQueryParameters3D.create(origin, end, LAYER_WORLD | LAYER_HITBOX)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = _own_rids
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	# An energy shield in the way stops the shot (or the strike) there.
	var shield: Array = shield_along(get_tree(), origin, hit["position"] if not hit.is_empty() else end, self)
	if not shield.is_empty():
		end = shield[1]
		Countermeasures.show_effect(get_parent(), "shield_hit", end, Vector3.ZERO)
		countermeasure_used.emit("shield_hit", end, Vector3.ZERO)
	elif not hit.is_empty():
		end = hit["position"]
		var collider: Object = hit["collider"]
		if collider is Node and collider.has_meta("part_id"):
			var target: Mech = collider.get_meta("mech")
			if is_instance_valid(target) and target.shield_covers(origin):
				# Too close for the line to cross the shield's curve, but in front of it all the same.
				Countermeasures.show_effect(get_parent(), "shield_hit", end, Vector3.ZERO)
				countermeasure_used.emit("shield_hit", end, Vector3.ZERO)
			elif is_instance_valid(target):
				if bool(weapon.def.get("knockout", false)):
					var amount := float(weapon.def["damage"]) * float(def.get("damage_mult", 1.0))
					target.take_knockout(collider.get_meta("part_id"), amount, self, str(weapon.def.get("id", "")))
				elif bool(weapon.def.get("kill", false)):
					target.take_kill(self, str(weapon.def.get("id", "")))
				else:
					var amount := float(weapon.def["damage"]) * float(def.get("damage_mult", 1.0))
					amount = Projectile.through_armor(target, amount, float(weapon.def.get("penetration", 0.0)), float(weapon.def.get("glance_mult", 0.15)))
					target.take_hit(collider.get_meta("part_id"), amount, self, str(weapon.def.get("id", "")))
					_element_hit(weapon.def, target, str(collider.get_meta("part_id")), amount)
				if not weapon.is_melee():
					note_hit(current_shot, target)

	if weapon.def.has("beam"):
		var beam: Dictionary = weapon.def["beam"]
		var beam_color := Color.html(weapon.def.get("tracer_color", "#ffffff"))
		var beam_from := mount_position(weapon.mount_id)
		beam_fired.emit(beam_from, end, beam_color, float(beam["width"]), float(beam["fade"]))
		spawn_beam(get_parent(), beam_from, end, beam_color, float(beam["width"]), float(beam["fade"]))
	elif not weapon.is_melee():
		var tracer_color := Color.html(weapon.def.get("tracer_color", "#ffffff"))
		var muzzle := mount_position(weapon.mount_id)
		fired.emit(muzzle, end, tracer_color)
		spawn_tracer(get_parent(), muzzle, end, tracer_color)


## What a laser's element does to a mech it hit, as Projectile does for rounds.
func _element_hit(weapon_def: Dictionary, target: Mech, part_id: String, amount: float) -> void:
	if target.is_dead():
		return
	var id := str(weapon_def.get("id", ""))
	if weapon_def.has("burn_time"):
		target.ignite(part_id, float(weapon_def.get("burn_dps", amount * 0.5)), float(weapon_def["burn_time"]), self, id)
	if weapon_def.has("acid_time"):
		target.ignite(part_id, float(weapon_def["acid_dps"]), float(weapon_def["acid_time"]), self, id, true)
	if weapon_def.has("emp_time"):
		target.emp(float(weapon_def["emp_time"]), self)
	if weapon_def.has("chill_time"):
		target.chill(float(weapon_def["chill_time"]), self)


## Counts a ranged shot for accuracy, and makes it the shot that hits are credited to.
func begin_shot() -> int:
	current_shot += 1
	shot_counted.emit(false)
	return current_shot


## Credits shot `shot` with a hit on `target`, once per shot, if the target is an enemy.
func note_hit(shot: int, target: Mech) -> void:
	if shot <= 0 or target == null or target == self or target.team == team or _shots_that_hit.has(shot):
		return
	_shots_that_hit.append(shot)
	if _shots_that_hit.size() > 32:
		_shots_that_hit.pop_front()
	shot_counted.emit(true)


## Plays the strike animation of a melee mount.
func play_strike(mount_id: String) -> void:
	if animator != null:
		animator.start_strike(mount_id)


## Plays the weapon's "sound" clip at its muzzle and reports it for network clients.
func _weapon_sound(weapon: WeaponState) -> void:
	var clip := str(weapon.def.get("sound", ""))
	if clip.is_empty():
		return
	var at := mount_position(weapon.mount_id)
	Sfx.play_at(get_parent(), clip, at, float(weapon.def.get("sound_db", 0.0)), 1.0, team)
	sound_cue.emit(clip, at, team)


## A sound that follows this mech (the ion cannon charging); stopped by `_stop_charge_sound`.
func _start_charge_sound(weapon: WeaponState) -> void:
	var clip := Sfx.stream(str(weapon.def.get("sound_charge", "")))
	if clip == null or _charge_player != null:
		return
	_charge_player = Sfx.make_player(clip, float(weapon.def.get("sound_db", 0.0)))
	add_child(_charge_player)
	_charge_player.position = mount_position(weapon.mount_id)
	_charge_player.play()


func _stop_charge_sound() -> void:
	if _charge_player != null:
		_charge_player.queue_free()
		_charge_player = null


## Where a bomb dropped now would land: its arc is followed step by step until it meets the world
## or a mech. Returns the point, or null if it would not land within a few seconds.
func predict_drop(weapon: WeaponState) -> Variant:
	var cfg: Dictionary = weapon.def["projectile"]
	var gravity := float(cfg.get("gravity", 0.0))
	var position := mount_position(weapon.mount_id)
	var speed := velocity + Vector3.DOWN * float(cfg["speed"])
	var space := get_world_3d().direct_space_state
	for step in 160:
		var next := position + speed * 0.05
		var query := PhysicsRayQueryParameters3D.create(position, next, LAYER_WORLD | LAYER_HITBOX)
		query.collide_with_areas = true
		query.exclude = _own_rids
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			return hit["position"]
		position = next
		speed.y -= gravity * 0.05
	return null


## Fires a projectile from the muzzle at the point the crosshair is on. Grenades are lobbed
## on an arc to land there.
func _launch(weapon: WeaponState, burst_height: float = 0.0) -> void:
	_weapon_sound(weapon)
	begin_shot()
	# A scatter gun fires several pellets at once, each on its own spread.
	for pellet in maxi(1, int(weapon.def.get("pellets", 1))):
		_launch_one(weapon, burst_height)


func _launch_one(weapon: WeaponState, burst_height: float) -> void:
	var origin := aim_origin()
	var dir := aim_direction()
	var spread := deg_to_rad(weapon.spread_deg())
	# With a targeting computer, a shot fired with the aim on an enemy's lead marker goes to it.
	var led: Variant = Targeting.locked_lead(self, weapon, origin, dir)
	if led != null:
		var to_lead: Vector3 = led - origin
		dir = to_lead.normalized()
		if spread > 0.0:
			dir = _apply_spread(dir, spread)
		var muzzle_at := mount_position(weapon.mount_id)
		var led_shot := Projectile.fire(weapon.def, muzzle_at, origin + dir * to_lead.length(), self, float(def.get("damage_mult", 1.0)), burst_height)
		_send_shot(weapon, led_shot, muzzle_at)
		return
	if spread > 0.0:
		dir = _apply_spread(dir, spread)
	var reach := float(weapon.def["range"])
	var aim_point := origin + dir * reach
	var query := PhysicsRayQueryParameters3D.create(origin, aim_point, LAYER_WORLD | LAYER_HITBOX)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = _own_rids
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		aim_point = hit["position"]
	var muzzle := mount_position(weapon.mount_id)
	var shot := Projectile.fire(weapon.def, muzzle, aim_point, self, float(def.get("damage_mult", 1.0)), burst_height)
	_send_shot(weapon, shot, muzzle)


## Puts a fired shot into the world, with its burst sound, and reports it for network clients.
func _send_shot(weapon: WeaponState, shot: Projectile, muzzle: Vector3) -> void:
	match Guidance.kind(weapon.def):
		"lock":
			if Guidance.locked(self):
				shot.guide_target = lock_target
				shot.guide_height = float(weapon.def["guidance"].get("min_height", 0.0))
		"laser":
			shot.guide_laser = true
			shot.laser_mount = weapon.mount_id
	if shot.is_guided():
		var guidance: Dictionary = weapon.def["guidance"]
		shot.turn_rate = deg_to_rad(float(guidance.get("turn_deg", 90.0)))
		shot.life *= 1.6  # room to chase
		shot.add_to_group("guided_shots")
	var parent := get_parent()
	if parent == null:
		shot.free()
		return
	parent.add_child(shot)
	shot.global_position = muzzle
	var burst_clip := str(weapon.def.get("sound_burst", ""))
	shot.finished.connect(func(id: int, pos: Vector3, exploded: bool) -> void:
		if exploded and not burst_clip.is_empty():
			Sfx.play_at(parent, burst_clip, pos, float(weapon.def.get("sound_burst_db", 0.0)), 1.0, team)
			sound_cue.emit(burst_clip, pos, team)
		projectile_ended.emit(id, pos, exploded))
	projectile_launched.emit(shot.to_info())


func own_rids() -> Array[RID]:
	return _own_rids


## The part whose hitbox is nearest a point, as [part id, distance]. Used for blast damage.
func nearest_part(point: Vector3) -> Array:
	var best_id := ""
	var best := INF
	for part_id in _hitboxes:
		var distance := (_hitboxes[part_id] as Node3D).global_position.distance_to(point)
		if distance < best:
			best = distance
			best_id = part_id
	return [best_id, best]


## The part whose hitbox is nearest the line from `a` to `b`, as [part id, distance].
func nearest_part_to_segment(a: Vector3, b: Vector3) -> Array:
	var best_id := ""
	var best := INF
	for part_id in _hitboxes:
		var c := (_hitboxes[part_id] as Node3D).global_position
		var distance := Geometry3D.get_closest_point_to_segment(c, a, b).distance_to(c)
		if distance < best:
			best = distance
			best_id = part_id
	return [best_id, best]


func _apply_spread(dir: Vector3, spread: float) -> Vector3:
	var helper := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var side := dir.cross(helper).normalized()
	var up := side.cross(dir).normalized()
	var angle := _rng.randf() * TAU
	if crouching:
		spread *= float(Points.table().get("crouch", {}).get("spread_mult", 1.0))
	var amount := _rng.randf() * spread * float(def.get("spread_mult", 1.0))
	return (dir + (side * cos(angle) + up * sin(angle)) * tan(amount)).normalized()


## Draws a short-lived line between two points. Clients use it for tracers the server reports.
static func spawn_tracer(parent: Node, from: Vector3, to: Vector3, color: Color) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var length := from.distance_to(to)
	if length < 0.1:
		return
	var tracer := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.12, length)
	tracer.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer.material_override = material
	parent.add_child(tracer)
	var dir := (to - from).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	tracer.look_at_from_position((from + to) * 0.5, to, up)
	parent.get_tree().create_timer(0.08).timeout.connect(tracer.queue_free)


## Draws a beam that stays where it was fired and fades away over `fade` seconds: a white core
## inside a coloured sheath. Clients use it for the beams the server reports.
static func spawn_beam(parent: Node, from: Vector3, to: Vector3, color: Color, width: float, fade: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var length := from.distance_to(to)
	if length < 0.1:
		return
	var holder := Node3D.new()
	parent.add_child(holder)
	var dir := (to - from).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	holder.look_at_from_position((from + to) * 0.5, to, up)
	var materials: Array[StandardMaterial3D] = []
	for layer in [[width, color], [width * 0.35, Color.WHITE]]:
		var piece := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(layer[0], layer[0], length)
		piece.mesh = box
		var material := StandardMaterial3D.new()
		material.albedo_color = layer[1]
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		piece.material_override = material
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(piece)
		materials.append(material)
	var tween := holder.create_tween()
	tween.tween_method(func(alpha: float) -> void:
		for material in materials:
			material.albedo_color.a = alpha, 1.0, 0.0, fade)
	tween.tween_callback(holder.queue_free)


func _build_body() -> void:
	collision_layer = LAYER_MECH
	collision_mask = LAYER_WORLD | LAYER_MECH

	var collider: Dictionary = def["collider"]
	var body_shape := CollisionShape3D.new()
	var body_box := BoxShape3D.new()
	body_box.size = _vec3(collider["size"])
	body_shape.shape = body_box
	body_shape.position = _vec3(collider["center"])
	add_child(body_shape)

	rig = Node3D.new()
	rig.name = "Rig"
	add_child(rig)

	var palette: Dictionary = def["palette"]
	var parts: Array = def["parts"]
	# Story mode's part upgrades show on the mech (UpgradeLook).
	var levels: Dictionary = def.get("part_upgrades", {})
	var rear := UpgradeLook.rear_torso(parts)
	for part in parts:
		_part_defs[part["id"]] = part
	var hip_world := Vector3.ZERO
	if def.get("animation", {}).has("stand_pivot"):
		hip_world = _vec3(def["animation"]["stand_pivot"])
		body_rig = Node3D.new()
		body_rig.name = "BodyRig"
		body_rig.position = hip_world
		rig.add_child(body_rig)

	# Pivots first, parents before children, so each part can hang from its parent's pivot.
	var pivot_world: Dictionary = {}
	var pending: Array = parts.duplicate()
	while not pending.is_empty():
		var progressed := false
		for part in pending.duplicate():
			var part_id: String = part["id"]
			var parent_id: String = part.get("parent", "")
			if parent_id != "" and not pivots.has(parent_id):
				continue
			var world := _vec3(part.get("anim", {}).get("pivot", part["pos"]))
			var pivot := Node3D.new()
			pivot.name = "Pivot_" + part_id
			var upper_body: bool = parent_id == "" and body_rig != null and part.get("kind", "") != "leg"
			var parent_world: Vector3 = pivot_world[parent_id] if parent_id != "" else (hip_world if upper_body else Vector3.ZERO)
			pivot.position = world - parent_world
			(pivots[parent_id] if parent_id != "" else (body_rig if upper_body else rig)).add_child(pivot)
			pivots[part_id] = pivot
			pivot_world[part_id] = world
			pending.erase(part)
			progressed = true
		if not progressed:
			push_error("%s: parts have a parent loop" % name)
			break

	for part in parts:
		var part_id: String = part["id"]
		var size := _vec3(part["size"])
		var pivot_pos: Vector3 = pivot_world[part_id]
		var local: Vector3 = _vec3(part["pos"]) - pivot_pos
		var rot := _vec3(part.get("rot_deg", [0.0, 0.0, 0.0]))

		var mesh_node := MeshInstance3D.new()
		mesh_node.name = "Part_" + part_id
		var box := BoxMesh.new()
		box.size = size
		mesh_node.mesh = box
		var material := StandardMaterial3D.new()
		var color := Color.html(palette[part["tone"]])
		material.albedo_color = color
		material.roughness = 1.0
		mesh_node.material_override = material
		mesh_node.position = local
		mesh_node.rotation_degrees = rot
		# A part can be drawn slimmer or fuller than its pieces were made ("visual_scale" [x, y, z]).
		if part.has("visual_scale"):
			mesh_node.scale = _vec3(part["visual_scale"])
		if part.has("visual"):
			# The part is drawn as a set of shaped pieces instead of its plain box. Its hitbox
			# still uses `size`, so the look can change without changing gameplay.
			mesh_node.mesh = null
			var pieces: Array = part["visual"]
			if not levels.is_empty():
				pieces = pieces + UpgradeLook.pieces_for(part, levels, rear)
			_build_visual(part_id, mesh_node, pieces, palette)
		pivots[part_id].add_child(mesh_node)
		_part_meshes[part_id] = mesh_node
		_base_colors[part_id] = color

		var hitbox := Area3D.new()
		hitbox.name = "Hitbox_" + part_id
		hitbox.collision_layer = LAYER_HITBOX
		hitbox.collision_mask = 0
		hitbox.monitoring = false
		hitbox.position = local
		hitbox.rotation_degrees = rot
		var hit_shape := CollisionShape3D.new()
		var hit_box := BoxShape3D.new()
		hit_box.size = size
		hit_shape.shape = hit_box
		hitbox.add_child(hit_shape)
		hitbox.set_meta("part_id", part_id)
		hitbox.set_meta("mech", self)
		pivots[part_id].add_child(hitbox)
		_hitboxes[part_id] = hitbox
		_own_rids.append(hitbox.get_rid())

	_build_guns(palette)

	var head: Dictionary = _part_defs["head"]
	var cockpit_pos := _vec3(head["pos"]) + _vec3(def["cockpit"])
	_aim_pivot = Node3D.new()
	_aim_pivot.name = "AimPivot"
	_aim_pivot.position = cockpit_pos
	_aim_base_y = cockpit_pos.y
	_aim_base = cockpit_pos
	add_child(_aim_pivot)
	_third_pivot = Node3D.new()
	_third_pivot.name = "ThirdPersonPivot"
	_third_pivot.position = cockpit_pos
	add_child(_third_pivot)


## A glowing ball at the muzzle of a weapon that needs a full charge, growing as it charges.
func _update_charge_glow() -> void:
	for weapon in weapons:
		if not weapon.needs_full_charge() or not _guns.has(weapon.mount_id):
			continue
		var glow: MeshInstance3D = _guns[weapon.mount_id].get_node_or_null("ChargeGlow")
		if glow == null:
			glow = MeshInstance3D.new()
			glow.name = "ChargeGlow"
			var ball := SphereMesh.new()
			ball.radius = 0.5
			ball.height = 1.0
			glow.mesh = ball
			var material := StandardMaterial3D.new()
			material.albedo_color = Color.html(str(weapon.def.get("tracer_color", "#ffffff")))
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			glow.material_override = material
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			glow.position = Vector3(0.0, 0.0, -float(weapon.def.get("muzzle", 1.0)))
			_guns[weapon.mount_id].add_child(glow)
		var ratio := weapon.charge_ratio()
		glow.visible = ratio > 0.0
		glow.scale = Vector3.ONE * (0.3 + 1.7 * ratio)


## Draws each ranged mount's weapon (its `visual` in the weapon data) on the part that carries it,
## pointing forward. A mount can set `gun_scale` and `gun_offset` for a small or offset mount.
func _build_guns(palette: Dictionary) -> void:
	for mount in def.get("mounts", []):
		var weapon_def := GameData.get_entry("weapons", str(mount["weapon"]))
		if not weapon_def.has("visual") or not _part_meshes.has(mount["part"]):
			continue
		var gun := Node3D.new()
		gun.name = "Gun_" + str(mount["id"])
		gun.scale = Vector3.ONE * float(mount.get("gun_scale", 1.0))
		gun.position = _vec3(mount.get("gun_offset", [0.0, 0.0, 0.0]))
		if mount.has("gun_rot_deg"):
			gun.rotation_degrees = _vec3(mount["gun_rot_deg"])
		_part_meshes[mount["part"]].add_child(gun)
		# An epic or legendary gun keeps its own colours (Guns.paint_of).
		var colours := palette
		if mount.get("gun_paint") is Dictionary:
			colours = palette.duplicate()
			for tone: String in mount["gun_paint"]:
				if tone != "name":
					colours[tone] = str(mount["gun_paint"][tone])
		_build_visual(mount["part"], gun, weapon_def["visual"], colours)
		_guns[mount["id"]] = gun
		if weapon_def.has("blades"):
			_build_katanas(gun, weapon_def["blades"])


## Builds the shaped pieces of a part (see data/README.md, "visual").
##
## The pieces never move against each other, so they are joined into one mesh, coloured per
## vertex, and drawn in one call a part instead of one per piece. That matters most in a web
## browser, where every draw call is expensive (a 3v3 match had about 1,650 of them).
func _build_visual(part_id: String, holder: Node3D, pieces: Array, palette: Dictionary) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for piece in pieces:
		var size := _vec3(piece["size"]) if piece.has("size") else Vector3.ONE
		var mesh: Mesh
		match piece.get("shape", "box"):
			"plate":
				mesh = _plate_mesh(piece["points"], float(piece["thickness"]), float(piece.get("round", 0.0)), piece.get("holes", []))
			"sphere":
				var sphere := SphereMesh.new()
				sphere.radius = size.x * 0.5
				sphere.height = size.x
				sphere.radial_segments = 16
				sphere.rings = 8
				mesh = sphere
			"cylinder", "hex":
				var cylinder := CylinderMesh.new()
				cylinder.top_radius = size.x * 0.5
				cylinder.bottom_radius = size.x * 0.5
				cylinder.height = size.y
				cylinder.radial_segments = 6 if piece["shape"] == "hex" else 16
				cylinder.rings = 1
				mesh = cylinder
			_:
				var box := BoxMesh.new()
				box.size = size
				mesh = box
		var tone: String = piece["tone"]
		var color: Color = Color.html(str(palette[tone])) if palette.has(tone) else FIXED_TONES[tone]
		var rot := _vec3(piece.get("rot_deg", [0.0, 0.0, 0.0]))
		var place := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z))), _vec3(piece.get("pos", [0.0, 0.0, 0.0])))
		var before := vertices.size()
		_append_triangles(mesh, place, vertices, normals)
		# Eyes and lights glow: the shader reads a vertex alpha of 0 as "lit from within".
		# Bare metal (bolts, pistons, black frames) is drawn as metal, not paint: alpha 0.5.
		if tone in GLOW_TONES:
			color.a = 0.0
		elif tone in ["metal", "black"]:
			color.a = 0.5
		for k in vertices.size() - before:
			colors.append(color)
	if vertices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var joined := ArrayMesh.new()
	joined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = _pieces_shader()
	if Surface.enabled():
		material.set_shader_parameter("detail", Surface.noise())
	material.set_shader_parameter("dead_color", Vector3(DEAD_COLOR.r, DEAD_COLOR.g, DEAD_COLOR.b))
	material.set_shader_parameter("tint", 0.0)
	var mesh_node := MeshInstance3D.new()
	mesh_node.name = "Pieces"
	mesh_node.mesh = joined
	mesh_node.material_override = material
	holder.add_child(mesh_node)
	var materials: Array = _piece_materials.get(part_id, [])
	materials.append(material)
	_piece_materials[part_id] = materials


static var _shader: Shader


## Pieces take their colour from the vertices (sRGB, like the palette) and darken toward
## DEAD_COLOR by `tint` (0 to 1), as damage does. The blend is in sRGB and the result is turned
## linear where the renderer works in linear light, as a StandardMaterial3D does with its colour,
## so pieces look the same in every renderer (Forward+ on desktop, Compatibility in a browser).
static func _pieces_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		var detailed := Surface.enabled()
		_shader.code = """shader_type spatial;
uniform vec3 dead_color;
uniform float tint = 0.0;
varying vec3 color;
varying float glow;
varying float paint;
varying vec3 model_pos;
varying vec3 model_normal;
varying float world_y;
""" + (Surface.COMMON if detailed else "") + """
void vertex() {
	color = mix(COLOR.rgb, dead_color, tint);
	glow = smoothstep(0.25, 0.0, COLOR.a) * (1.0 - tint);
	paint = COLOR.a;
	model_pos = VERTEX;
	model_normal = NORMAL;
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - NODE_POSITION_WORLD.y;
	if (!OUTPUT_IS_SRGB) {
		color = mix(pow((color + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), color * (1.0 / 12.92), lessThan(color, vec3(0.04045)));
	}
}
void fragment() {
	ALBEDO = color;
	ROUGHNESS = 1.0;
""" + (Surface.PAINT_CODE if detailed else "") + """
	EMISSION = color * glow * 1.4;
}
"""
	return _shader


## Adds every triangle of `mesh`, moved by `place`, to `vertices` and `normals` (unindexed).
static func _append_triangles(mesh: Mesh, place: Transform3D, vertices: PackedVector3Array, normals: PackedVector3Array) -> void:
	var turn := place.basis.inverse().transposed()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var faces: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := order.size() if not order.is_empty() else points.size()
		for k in count:
			var i := order[k] if not order.is_empty() else k
			vertices.append(place * points[i])
			normals.append((turn * faces[i]).normalized() if i < faces.size() else Vector3.UP)


## A flat plate: the outline `points` ([x, y] pairs, drawn in the piece's own XY plane) pushed out
## to `thickness` along Z, with corners rounded by `round_radius`. Like a stamped metal plate.
## `holes` cuts openings through it: [x, y, radius] circles, or lists of [x, y] points.
static func _plate_mesh(points: Array, thickness: float, round_radius: float, holes: Array = []) -> ArrayMesh:
	var outline := PackedVector2Array()
	for point in points:
		outline.append(Vector2(float(point[0]), float(point[1])))
	if round_radius > 0.0:
		outline = _round_outline(outline, round_radius)
	if Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	var hole_loops: Array[PackedVector2Array] = []
	for hole in holes:
		var loop := PackedVector2Array()
		if hole.size() == 3 and not hole[0] is Array:
			for k in 8:
				var a := TAU * float(k) / 8.0
				loop.append(Vector2(float(hole[0]) + cos(a) * float(hole[2]), float(hole[1]) + sin(a) * float(hole[2])))
		else:
			for point in hole:
				loop.append(Vector2(float(point[0]), float(point[1])))
		if not Geometry2D.is_polygon_clockwise(loop):
			loop.reverse()
		hole_loops.append(loop)
	var merged := _join_holes(outline, hole_loops)
	var half := thickness * 0.5
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cap := Geometry2D.triangulate_polygon(merged)
	for face in [1.0, -1.0]:
		var normal := Vector3(0.0, 0.0, face)
		for k in range(0, cap.size(), 3):
			_add_triangle(tool, normal,
				Vector3(merged[cap[k]].x, merged[cap[k]].y, half * face),
				Vector3(merged[cap[k + 1]].x, merged[cap[k + 1]].y, half * face),
				Vector3(merged[cap[k + 2]].x, merged[cap[k + 2]].y, half * face))
	var loops: Array[PackedVector2Array] = [outline]
	loops.append_array(hole_loops)
	for loop in loops:
		for i in loop.size():
			var a := loop[i]
			var b := loop[(i + 1) % loop.size()]
			if a.is_equal_approx(b):
				continue
			var edge := b - a
			var side := Vector3(edge.y, -edge.x, 0.0).normalized()
			var a_top := Vector3(a.x, a.y, half)
			var b_top := Vector3(b.x, b.y, half)
			var a_bottom := Vector3(a.x, a.y, -half)
			var b_bottom := Vector3(b.x, b.y, -half)
			_add_triangle(tool, side, a_top, b_top, b_bottom)
			_add_triangle(tool, side, a_top, b_bottom, a_bottom)
	return tool.commit()


## Joins each hole to the outline with a zero-width bridge, giving one polygon that can be triangulated.
static func _join_holes(outline: PackedVector2Array, hole_loops: Array[PackedVector2Array]) -> PackedVector2Array:
	var merged := outline
	var order: Array = hole_loops.duplicate()
	order.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool: return _max_x(a) > _max_x(b))
	for hole: PackedVector2Array in order:
		var m := 0
		for i in hole.size():
			if hole[i].x > hole[m].x:
				m = i
		var best := -1
		var best_distance := INF
		for i in merged.size():
			var distance := merged[i].distance_squared_to(hole[m])
			if distance < best_distance and _bridge_is_clear(merged, i, hole[m], order, hole):
				best = i
				best_distance = distance
		if best == -1:
			continue
		var joined := PackedVector2Array()
		for i in best + 1:
			joined.append(merged[i])
		for k in hole.size() + 1:
			joined.append(hole[(m + k) % hole.size()])
		for i in range(best, merged.size()):
			joined.append(merged[i])
		merged = joined
	return merged


static func _max_x(loop: PackedVector2Array) -> float:
	var result := -INF
	for point in loop:
		result = maxf(result, point.x)
	return result


## True if the bridge from merged[index] to a hole's corner crosses no outline or hole edge.
static func _bridge_is_clear(merged: PackedVector2Array, index: int, target: Vector2, holes: Array, own_hole: PackedVector2Array) -> bool:
	var from := merged[index]
	var loops: Array = [merged]
	loops.append_array(holes)
	for loop: PackedVector2Array in loops:
		for i in loop.size():
			var a := loop[i]
			var b := loop[(i + 1) % loop.size()]
			if a.is_equal_approx(from) or b.is_equal_approx(from) or a.is_equal_approx(target) or b.is_equal_approx(target):
				continue
			if Geometry2D.segment_intersects_segment(from, target, a, b) != null:
				return false
	return true


## Adds one triangle, ordered so that it faces along `normal` (Godot treats clockwise as the front).
static func _add_triangle(tool: SurfaceTool, normal: Vector3, p0: Vector3, p1: Vector3, p2: Vector3) -> void:
	if (p1 - p0).cross(p2 - p0).dot(normal) > 0.0:
		var swap := p1
		p1 = p2
		p2 = swap
	for point in [p0, p1, p2]:
		tool.set_normal(normal)
		tool.add_vertex(point)


## Rounds every corner of an outline with a small curve of the given radius.
static func _round_outline(outline: PackedVector2Array, radius: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	var count := outline.size()
	var steps := 4
	for i in count:
		var corner := outline[i]
		var to_prev := outline[(i - 1 + count) % count] - corner
		var to_next := outline[(i + 1) % count] - corner
		var reach := minf(radius, minf(to_prev.length(), to_next.length()) * 0.5)
		var start := corner + to_prev.normalized() * reach
		var end := corner + to_next.normalized() * reach
		for k in steps + 1:
			var f := float(k) / float(steps)
			result.append(start * (1.0 - f) * (1.0 - f) + corner * 2.0 * f * (1.0 - f) + end * f * f)
	return result


func _update_cameras() -> void:
	if cockpit_camera == null:
		return
	cockpit_camera.current = not view_third_person
	third_person_camera.current = view_third_person
	# From inside the cockpit the pilot should not see the inside of their own head, nor anything
	# hanging from it (the pterodactyl's beak swings across the view when it perches).
	for part_id in _head_parts():
		_part_meshes[part_id].visible = view_third_person
	_show_cockpit()


## The cockpit pod shows in cockpit view, except through the sniper scope, which fills the view.
func _show_cockpit() -> void:
	if cockpit_interior != null:
		cockpit_interior.visible = not view_third_person and not sniping


## A copy of one of the mech's own parts fixed to the cockpit, seen ahead of the pilot like an
## aircraft's nose ("nose" in "cockpit_frame": the part, where it sits in cockpit space, its
## rotation and size). The real part is hidden in cockpit view with the head, so it can never
## swing across the view (the pterodactyl's beak did when it perched).
func _attach_nose() -> void:
	var nose: Dictionary = def["cockpit_frame"].get("nose", {})
	var part_id := str(nose.get("part", ""))
	if part_id == "" or not _part_meshes.has(part_id):
		return
	var copy := (_part_meshes[part_id] as Node3D).duplicate() as Node3D
	copy.name = "Nose"
	var rot := _vec3(nose.get("rot_deg", [0.0, 0.0, 0.0]))
	var basis := Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z))).scaled(Vector3.ONE * float(nose.get("scale", 1.0)))
	copy.transform = Transform3D(basis, _vec3(nose["pos"]))
	copy.visible = true
	var stack: Array[Node] = [copy]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if node is GeometryInstance3D:
			(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cockpit_interior.add_nose(copy)


## The head and every part attached to it.
func _head_parts() -> Array[String]:
	var found: Array[String] = []
	for part in def["parts"]:
		var id: String = part["id"]
		while id != "":
			if id == "head":
				found.append(part["id"])
				break
			id = str(_part_defs.get(id, {}).get("parent", ""))
	return found


## Starts the mech worn: each part's health as a share of its full health ({part: 0..1}), as a
## story-mode mech carries damage from one match to the next. A part is never started at 0.
func apply_condition(condition: Dictionary) -> void:
	for part_id: String in condition:
		if damage.health.has(part_id):
			damage.health[part_id] = float(damage.max_health[part_id]) * clampf(float(condition[part_id]), 0.01, 1.0)
	_refresh_colors()


func _refresh_colors() -> void:
	for part_id in _part_meshes:
		var color: Color = _base_colors[part_id]
		var ratio := damage.part_ratio(part_id)
		if _dead or (rules.location_damage and damage.is_part_disabled(part_id)):
			color = DEAD_COLOR
		else:
			color = color.lerp(DEAD_COLOR, (1.0 - ratio) * 0.6)
		_part_meshes[part_id].material_override.albedo_color = color
		var tint := 1.0 if (_dead or (rules.location_damage and damage.is_part_disabled(part_id))) else (1.0 - ratio) * 0.6
		for material: ShaderMaterial in _piece_materials.get(part_id, []):
			material.set_shader_parameter("tint", tint)


func _on_part_disabled(part_id: String) -> void:
	part_disabled.emit(part_id)


func _on_destroyed() -> void:
	_dead = true
	shield_left = 0.0
	blades_out = false
	dash_left = 0.0
	controls.clear()
	_refresh_colors()
	Sfx.play_at(get_parent(), str(def.get("sounds", {}).get("destroyed", "mech_destroyed")), global_position + Vector3.UP * 3.0, 0.0, 1.0, team)
	destroyed.emit(self)


static func _vec3(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


# ---- the Thruster

## move_and_slide with the Thruster's charge on top of the mech's own movement. A charge into a
## wall or another mech stops there.
func _slide() -> void:
	var push := dash_velocity()
	if push == Vector3.ZERO:
		move_and_slide()
		return
	velocity += push
	move_and_slide()
	velocity -= push
	for i in get_slide_collision_count():
		var normal := get_slide_collision(i).get_normal()
		if normal.dot(dash_dir) < -0.5:
			dash_left = 0.0
			velocity = velocity.slide(normal)
			break


## The Thruster's push now: full at first, easing off over the end of the charge.
func dash_velocity() -> Vector3:
	if dash_left <= 0.0 or dash_time <= 0.0:
		return Vector3.ZERO
	var through := 1.0 - dash_left / dash_time
	var strength := 1.0 if through < 0.55 else lerpf(1.0, 0.0, (through - 0.55) / 0.45)
	return dash_dir * dash_speed * strength


## Fires the thrusters: a hard charge in the direction the mech is going (ahead if it is standing
## still, or the way the pilot is steering). Returns the direction.
func start_dash(speed: float, time: float) -> Vector3:
	var dir := Vector3.ZERO
	if is_flying() and not landed:
		dir = velocity.normalized() if velocity.length() > 2.0 else -global_transform.basis.z
	else:
		var flat := Vector3(velocity.x, 0.0, velocity.z)
		var wish := -global_transform.basis.z * controls.throttle + global_transform.basis.x * controls.strafe
		if flat.length() > 2.0:
			dir = flat.normalized()
		elif wish.length() > 0.1:
			dir = Vector3(wish.x, 0.0, wish.z).normalized()
		else:
			dir = -global_transform.basis.z
			dir = Vector3(dir.x, 0.0, dir.z).normalized()
	dash_dir = dir
	dash_speed = speed
	dash_time = time
	dash_left = time
	return dir


# ---- the Energy Shield (a weapon)

func shield_settings() -> Dictionary:
	for weapon in weapons:
		if weapon.def.has("shield"):
			return weapon.def["shield"]
	return {}


func _shield_weapon() -> WeaponState:
	for weapon in weapons:
		if weapon.def.has("shield"):
			return weapon
	return null


func shield_up() -> bool:
	return shield_left > 0.0 and not _dead


## The shield's button was pressed.
func _toggle(weapon: WeaponState) -> void:
	if weapon.def.has("shield"):
		if shield_up():
			drop_shield()
		elif shield_recharge <= 0.0:
			raise_shield()


## Raises the shield for its full time (on the server, or offline).
func raise_shield() -> void:
	shield_left = float(shield_settings().get("duration", 5.0))
	_shield_rammed.clear()
	var weapon := _shield_weapon()
	if weapon != null:
		_weapon_sound(weapon)


## Lowers the shield; it recharges from now.
func drop_shield() -> void:
	if shield_left <= 0.0:
		return
	shield_left = 0.0
	shield_recharge = float(shield_settings().get("cooldown", 8.0))


## The shield is the front half of an egg-shaped shell round the front of the mech: centred on
## the front shoulders, it curves from above the guns out past the nose and back down under the
## chest, and from one shoulder round the front to the other. It turns with the aim.
## Where the shell is centred: the front shoulders, about two thirds of the way up the body.
func shield_center() -> Vector3:
	var size := _collider_size()
	var collider: Dictionary = def.get("collider", {})
	var centre: Array = collider.get("center", [0.0, 2.0, 0.0])
	var bottom := float(centre[1]) - size.y * 0.5
	return global_position + Vector3.UP * (bottom + size.y * 0.72) + shield_facing() * size.z * 0.5 * 0.45


func _collider_size() -> Vector3:
	var size: Array = def.get("collider", {}).get("size", [3.0, 4.0, 5.0])
	return Vector3(float(size[0]), float(size[1]), float(size[2]))


## The shell's half sizes: [ahead, to each side, up and down] from its centre, in metres.
func shield_axes() -> Vector3:
	var size := _collider_size()
	var settings := shield_settings()
	return Vector3(
		size.z * 0.5 * 0.55 + float(settings.get("reach", 2.4)),
		size.x * 0.5 + float(settings.get("side", 1.6)),
		size.y * 0.72 + float(settings.get("over", 0.6)))


## How far out the shield stands at its furthest (straight ahead).
func shield_radius() -> float:
	return shield_axes().x


## Which way the shield faces: where the pilot is aiming, level.
func shield_facing() -> Vector3:
	var aim := aim_direction() if is_inside_tree() else -global_transform.basis.z
	var flat := Vector3(aim.x, 0.0, aim.z)
	return flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD


## A point in the shell's own measure: x ahead, y to the side, z up, each divided by the shell's
## half size that way (so the shell itself is where the length is 1).
func _shield_local(point: Vector3) -> Vector3:
	var facing := shield_facing()
	var side := facing.cross(Vector3.UP).normalized()
	var axes := shield_axes()
	var d := point - shield_center()
	return Vector3(d.dot(facing) / axes.x, d.dot(side) / axes.y, d.y / axes.z)


## Whether the shield is between the mech and a point: anything in front of the shoulders.
func shield_covers(point: Vector3) -> bool:
	if not shield_up():
		return false
	var local := _shield_local(point)
	return local.x >= 0.0 and local.length() > 0.2


## Where the line from `a` to `b` meets the shield coming in from outside, or null.
func shield_point(a: Vector3, b: Vector3) -> Variant:
	if not shield_up():
		return null
	var la := _shield_local(a)
	var lb := _shield_local(b)
	if la.length() <= 1.0:
		return null  # started inside the shell (right up against the mech)
	var d := lb - la
	var qa := d.dot(d)
	if qa < 0.000001:
		return null
	var qb := 2.0 * la.dot(d)
	var qc := la.dot(la) - 1.0
	var disc := qb * qb - 4.0 * qa * qc
	if disc < 0.0:
		return null
	var t := (-qb - sqrt(disc)) / (2.0 * qa)
	if t < 0.0 or t > 1.0:
		return null
	if (la + d * t).x < 0.0:
		return null  # met the back half, where there is no shield
	return a + (b - a) * t


## The first shield (not `shooter`'s own) the line from `a` to `b` meets: [mech, point], or [].
static func shield_along(tree: SceneTree, a: Vector3, b: Vector3, shooter: Mech) -> Array:
	if tree == null:
		return []
	var best: Array = []
	var nearest := INF
	for node in tree.get_nodes_in_group("mechs"):
		var other := node as Mech
		if other == null or other == shooter or not other.shield_up() or other.remote_mode:
			continue
		var p: Variant = other.shield_point(a, b)
		if p != null and a.distance_to(p) < nearest:
			nearest = a.distance_to(p)
			best = [other, p]
	return best


## Keeps the shield's time and rams anyone it touches: a melee hit, and a shove away.
func _update_shield(delta: float) -> void:
	shield_recharge = maxf(0.0, shield_recharge - delta)
	if shield_left > 0.0:
		var weapon := _shield_weapon()
		shield_left -= delta
		if shield_left <= 0.0 or _dead or weapon == null or not damage.mount_online(weapon.mount_id):
			shield_left = 0.01
			drop_shield()
		else:
			_ram_with_shield()
	_show_shield()


func _ram_with_shield() -> void:
	var settings_now := shield_settings()
	var c := shield_center()
	var r := shield_radius()
	for node in get_tree().get_nodes_in_group("mechs"):
		var other := node as Mech
		if other == null or other == self or other.is_dead() or other.remote_mode or _shield_rammed.has(other):
			continue
		if other.team == team and not rules.friendly_fire:
			continue
		if other.global_position.distance_to(global_position) > r + 12.0:
			continue
		var near := other.nearest_part(c)
		var part_at := other.part_position(str(near[0]))
		var local := _shield_local(part_at)
		if local.x < 0.0 or local.length() > 1.0 + 2.0 / maxf(r, 1.0):
			continue  # not touching the front of the shell
		_shield_rammed.append(other)
		other.take_hit(str(near[0]), float(settings_now.get("bash_damage", 45.0)) * float(def.get("damage_mult", 1.0)), self, "energy_shield")
		var shove := Vector3(part_at.x - c.x, 0.0, part_at.z - c.z).normalized() * float(settings_now.get("bash_push", 14.0))
		other.velocity += shove + Vector3.UP * 4.0
		Sfx.play_at(get_parent(), "claw_strike", part_at, 0.0, 0.8, team)
		sound_cue.emit("claw_strike", part_at, team)
		Countermeasures.show_effect(get_parent(), "shield_hit", part_at, Vector3.ZERO)
		countermeasure_used.emit("shield_hit", part_at, Vector3.ZERO)


## Where a part's hitbox is (the mech's middle if it has none).
func part_position(part_id: String) -> Vector3:
	if _hitboxes.has(part_id):
		return (_hitboxes[part_id] as Node3D).global_position
	return global_position


## Draws the shield while it is up.
func _show_shield() -> void:
	if not is_inside_tree():
		return
	if not shield_up():
		if _shield_mesh != null:
			_shield_mesh.visible = false
		return
	if _shield_mesh == null:
		_shield_mesh = _build_shield_mesh()
		add_child(_shield_mesh)
	_shield_mesh.visible = true
	var facing := shield_facing()
	_shield_mesh.global_transform = Transform3D(Basis(Vector3.UP, atan2(-facing.x, -facing.z)), shield_center())
	_shield_mesh.global_position.y = shield_center().y
	var material := _shield_mesh.material_override as StandardMaterial3D
	# Flickers as it runs out.
	var fade := 1.0 if shield_left > 1.0 else (0.45 + 0.55 * absf(sin(shield_left * 18.0)))
	material.albedo_color.a = fade


## The shell: the front half of an egg shape, faint in the middle and bright round its rim. Built
## facing -z (ahead), centred on the shoulders.
func _build_shield_mesh() -> MeshInstance3D:
	var axes := shield_axes()
	var rows := 18
	var columns := 24
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid := []
	for j in rows + 1:
		var up := lerpf(-PI * 0.5, PI * 0.5, float(j) / rows)
		var row := []
		for i in columns + 1:
			var across := lerpf(-PI * 0.5, PI * 0.5, float(i) / columns)
			var p := Vector3(sin(across) * cos(up) * axes.y, sin(up) * axes.z, -cos(across) * cos(up) * axes.x)
			# Bright toward the rim (where the shell meets the shoulders), faint across the middle.
			var rim := clampf(absf(sin(across)) * cos(up), 0.0, 1.0)
			rim = maxf(rim, absf(sin(up)) * 0.6)
			row.append([p, rim])
		grid.append(row)
	for j in rows:
		for i in columns:
			var quad: Array = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j][i], grid[j + 1][i + 1], grid[j + 1][i]]
			for corner: Array in quad:
				var p: Vector3 = corner[0]
				var edge: float = corner[1]
				surface.set_color(Color(0.45 + 0.4 * edge, 0.85 + 0.15 * edge, 1.0, 0.14 + 0.5 * pow(edge, 4.0)))
				surface.set_normal(Vector3(p.x / axes.y, p.y / axes.z, p.z / axes.x).normalized())
				surface.add_vertex(p)
	var instance := MeshInstance3D.new()
	instance.name = "Shield"
	instance.mesh = surface.commit()
	instance.top_level = true
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	material.emission_enabled = true
	material.emission = Color(0.3, 0.75, 1.0)
	material.emission_energy_multiplier = 1.2
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	instance.material_override = material
	return instance


# ---- the Side Blades

## A katana on each side: a pivot in the blade housing with the sword on it, pointing out (+x on the
## right, -x on the left) when unfolded.
func _build_katanas(gun: Node3D, settings: Dictionary) -> void:
	var length := float(settings.get("length", 5.4))
	var pivot_x := float(settings.get("pivot_x", 1.9))
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.name = "KatanaL" if side < 0.0 else "KatanaR"
		pivot.position = Vector3(side * pivot_x, 0.33, 0.0)
		gun.add_child(pivot)
		var sword := MeshInstance3D.new()
		sword.mesh = _katana_mesh(length)
		sword.scale = Vector3(side, 1.0, 1.0)  # the left one is the right one mirrored
		# Turned about its length so the cutting edge faces forward (and the curve sweeps back);
		# folded along the flank, the edge faces out.
		sword.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		pivot.add_child(sword)
		_katanas.append(pivot)
	_pose_katanas()


## A katana blade along +x from the housing (no grip or guard): long and slim, curving toward its
## back (+y) near the tip, with a bright edge along its underside and an angled point.
static func _katana_mesh(length: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel := Color("#cfd6dc")
	var edge := Color("#f4f7f9")
	# The blade, in segments bending toward its back edge, mostly toward the tip (seen from above
	# when it is out, it runs straight out to the side and sweeps back at the end).
	var segments := 10
	var curve := length * 0.13
	for k in segments:
		var t0 := float(k) / segments
		var t1 := float(k + 1) / segments
		var x0 := 0.22 + t0 * length
		var x1 := 0.22 + t1 * length
		var y0 := curve * pow(t0, 2.6)
		var y1 := curve * pow(t1, 2.6)
		var h0 := lerpf(0.34, 0.26, t0)
		var h1 := lerpf(0.34, 0.26, t1)
		if k == segments - 1:
			h1 = 0.04  # the point (kissaki), cut at an angle
		_katana_slab(surface, x0, x1, y0 - h0 * 0.35, y0 + h0 * 0.65, y1 - h1 * 0.35, y1 + h1 * 0.65, 0.05, steel)
		# The hardened edge (hamon) along the underside.
		_katana_slab(surface, x0, x1, y0 - h0 * 0.35, y0 - h0 * 0.12, y1 - h1 * 0.35, y1 - h1 * 0.12, 0.055, edge)
	return surface.commit()


## A flat-sided slab from x0 to x1, its bottom and top edges going from (b0, t0) to (b1, t1), `half`
## thick each side of z = 0.
static func _katana_slab(surface: SurfaceTool, x0: float, x1: float, b0: float, t0: float, b1: float, t1: float, half: float, color: Color) -> void:
	var c := [Vector3(x0, b0, -half), Vector3(x1, b1, -half), Vector3(x1, t1, -half), Vector3(x0, t0, -half),
		Vector3(x0, b0, half), Vector3(x1, b1, half), Vector3(x1, t1, half), Vector3(x0, t0, half)]
	var faces := [[0, 1, 2, 3, Vector3.FORWARD], [5, 4, 7, 6, Vector3.BACK], [3, 2, 6, 7, Vector3.UP], [4, 5, 1, 0, Vector3.DOWN], [1, 5, 6, 2, Vector3.RIGHT], [4, 0, 3, 7, Vector3.LEFT]]
	for face: Array in faces:
		var shade := color.darkened(0.15) if face[4] == Vector3.DOWN else color
		for index in [0, 1, 2, 0, 2, 3]:
			surface.set_color(shade)
			surface.set_normal(face[4])
			surface.add_vertex(c[face[index]])


## Swings the blades toward out or folded, and sets their pose.
func _update_blades(delta: float) -> void:
	if _katanas.is_empty():
		return
	var settings := _blade_settings()
	var rate := delta / maxf(0.05, float(settings.get("unfold_time", 0.35)))
	blades_unfold = move_toward(blades_unfold, 1.0 if blades_out else 0.0, rate)
	_pose_katanas()


func _blade_settings() -> Dictionary:
	for weapon in weapons:
		if weapon.def.has("blades"):
			return weapon.def["blades"]
	return {}


## Folded, each katana lies back along the flank; out, it points straight out to the side
## (`out_deg` turns it forward, or back if below 0).
func _pose_katanas() -> void:
	var out := deg_to_rad(float(_blade_settings().get("out_deg", 8.0)))
	var eased := blades_unfold * blades_unfold * (3.0 - 2.0 * blades_unfold)
	for pivot in _katanas:
		var side := -1.0 if pivot.name == "KatanaL" else 1.0
		var folded := -side * PI * 0.5
		pivot.rotation = Vector3(0.0, lerpf(folded, side * out, eased), 0.0)
		if pivot.is_inside_tree():
			# The part it hangs from may be drawn stretched; the sword keeps its true shape and length.
			pivot.global_basis = pivot.global_basis.orthonormalized()


## The blades' two cutting lines while they are out: [[root, tip], [root, tip]].
func blade_lines() -> Array:
	var lines: Array = []
	if blades_unfold < 0.9 or _katanas.is_empty():
		return lines
	var length := float(_blade_settings().get("length", 5.4))
	for pivot in _katanas:
		if not pivot.is_inside_tree():
			continue
		var side := -1.0 if pivot.name == "KatanaL" else 1.0
		var along := pivot.global_basis.x.normalized() * side
		lines.append([pivot.global_position + along * 0.3, pivot.global_position + along * (length + 0.22)])
	return lines


## While the blades are out, any enemy a blade touches is cut on the part it touches; that part
## is put out of action (a knockout weapon). The same enemy is not cut again for `rehit` seconds.
func _cut_with_blades() -> void:
	if not blades_out or _dead:
		return
	var weapon: WeaponState = null
	for w in weapons:
		if w.def.has("blades"):
			weapon = w
	if weapon == null or not damage.mount_online(weapon.mount_id):
		return
	var settings := weapon.def["blades"] as Dictionary
	var lines := blade_lines()
	if lines.is_empty():
		return
	var now := Time.get_ticks_msec()
	var touch := float(settings.get("touch", 2.0))
	for node in get_tree().get_nodes_in_group("mechs"):
		var other := node as Mech
		if other == null or other == self or other.is_dead() or other.remote_mode:
			continue
		if other.team == team and not rules.friendly_fire:
			continue
		if other.global_position.distance_to(global_position) > 30.0:
			continue
		if _blade_cuts.has(other) and now - int(_blade_cuts[other]) < int(float(settings.get("rehit", 1.0)) * 1000.0):
			continue
		var best: Array = ["", INF]
		var root := global_position
		for line: Array in lines:
			var near := other.nearest_part_to_segment(line[0], line[1])
			if float(near[1]) < float(best[1]):
				best = near
				root = line[0]
		if str(best[0]) == "" or float(best[1]) > touch:
			continue
		_blade_cuts[other] = now
		if other.shield_covers(root):
			continue  # the blade is on the far side of its shield
		var amount := float(weapon.def["damage"]) * float(def.get("damage_mult", 1.0))
		other.take_knockout(str(best[0]), amount, self, str(weapon.def.get("id", "")))
		var at := other.part_position(str(best[0]))
		Sfx.play_at(get_parent(), "claw_strike", at, 0.0, 1.1, team)
		sound_cue.emit("claw_strike", at, team)
