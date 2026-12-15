class_name WeaponState
extends RefCounted
## One weapon on one mount: its data, remaining ammo and cooldown.

var mount_id: String
var def: Dictionary
var ammo: int = 0
var cooldown: float = 0.0
## Seconds the fire button has been held on a weapon that is cocked before it fires.
var charge_time: float = 0.0
## A cocked shot let go while the weapon was still cooling down, waiting to fire (how long it
## was held), or 0 when none is waiting.
var queued_charge: float = 0.0
## Whether the fire button was down on the last frame (to tell a new press from a hold).
var button_was_down: bool = false
## A weapon with a "magazine" fires that many shots, then reloads for "reload_time" seconds.
## `loaded` is what is left in it; `reload_left` the seconds until it is full again (0: not reloading).
var loaded: int = 0
## Whether the ammo runs out (the ruleset's ammo_limits, as the last shot found it): a reload then
## loads only what is left.
var ammo_limited: bool = true
var reload_left: float = 0.0
## Generated guns (Guns): shots left in the burst being fired, how settled a steady gun is (0 to 1),
## and for a semi-automatic the wait while the button is held and a press not yet fired.
var burst_left: int = 0
var settled: float = 0.0
var hold_wait: float = 0.0
var pressed: bool = false

const HOLD_SLOWDOWN := 1.8
const BURST_SPEED := 0.45


## Which fire button works the weapon. It belongs to the mount, not the weapon, so any ranged
## weapon can go in either weapon slot; with no mount slot given, the weapon's own is used.
var mount_slot: String = ""


func _init(mount: String, weapon_def: Dictionary, slot_override: String = "") -> void:
	mount_id = mount
	mount_slot = slot_override
	def = weapon_def
	ammo = int(weapon_def.get("ammo", 0))
	loaded = magazine()


func slot() -> String:
	return mount_slot if mount_slot != "" else def.get("slot", "primary")


## True for a weapon that takes both weapon slots (the ion cannon); either fire button works it.
func is_two_slot() -> bool:
	return bool(def.get("two_slot", false))


## True for a weapon that only fires after a full charge; letting go early cancels the shot.
func needs_full_charge() -> bool:
	return bool(def.get("charge", {}).get("full_only", false))


## True for a scoped weapon (the raptor's sniper): the first press of its button engages the scope
## and turns the mech tail first; after that the button fires.
func is_scoped() -> bool:
	return def.has("scope")


## True for a bomb: dropped from a flyer rather than aimed (the pterodactyl's Air Bomb equipment).
func is_bomb() -> bool:
	return bool(def.get("projectile", {}).get("drop", false))


func is_melee() -> bool:
	return def.get("kind", "ranged") == "melee"


## True for a weapon fired on release, after being cocked ("charge" in its data).
func is_charged() -> bool:
	return def.has("charge")


func charge_max() -> float:
	return float(def.get("charge", {}).get("max_time", 1.0))


## 0 to 1: how far the weapon is cocked.
func charge_ratio() -> float:
	return clampf(charge_time / maxf(0.01, charge_max()), 0.0, 1.0)


## How high above the aim point a shell cocked for `held` seconds bursts.
func burst_height(held: float) -> float:
	var charge: Dictionary = def.get("charge", {})
	return clampf(held / maxf(0.01, charge_max()), 0.0, 1.0) * float(charge.get("max_height", 0.0))


## Mirrors the cocking on a client's own mech so the HUD can show it (the server does the firing).
func show_charge(held: bool, delta: float) -> void:
	charge_time = minf(charge_time + delta, charge_max()) if held else 0.0


## Shots per magazine (0: no magazine, the weapon fires until its ammo runs out).
func magazine() -> int:
	return int(def.get("magazine", 0))


func reload_time() -> float:
	return float(def.get("reload_time", 0.0))


func reloading() -> bool:
	return reload_left > 0.0


## 0 to 1: how far a reload has got (1 when not reloading).
func reload_ratio() -> float:
	if not reloading() or reload_time() <= 0.0:
		return 1.0
	return clampf(1.0 - reload_left / reload_time(), 0.0, 1.0)


func tick(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	hold_wait = maxf(0.0, hold_wait - delta)
	if cooldown <= 0.0:
		settled = maxf(0.0, settled - delta * 1.5)
	if reload_left > 0.0:
		reload_left = maxf(0.0, reload_left - delta)
		if reload_left <= 0.0:
			# Only what is left: a full magazine of shots that aren't there would show ammo the
			# gun can't fire.
			loaded = mini(magazine(), ammo) if ammo_limited else magazine()


## Whether the trigger fires the gun this frame, given the button: a burst finishes by itself, and
## a semi-automatic fires on each press and more slowly while held.
func trigger(held: bool) -> bool:
	if def.has("semi"):
		if held and not button_was_down:
			pressed = true
		button_was_down = held
		return pressed or (held and hold_wait <= 0.0)
	return held or burst_left > 0


## The gun's spread now, in degrees: a steady one starts loose and tightens as it fires.
func spread_deg() -> float:
	var spread := float(def.get("spread_deg", 0.0))
	return spread * lerpf(1.5, 0.35, settled) if def.has("steady") else spread


func ready_to_fire() -> bool:
	return cooldown <= 0.0 and not reloading()


## Melee never needs ammo. Ranged weapons do unless the ruleset removes ammo limits.
func has_ammo(rules: Ruleset) -> bool:
	return is_melee() or not rules.ammo_limits or ammo > 0


## Uses one shot: starts the cooldown and spends ammo if limits are on.
func consume(rules: Ruleset) -> void:
	cooldown = float(def.get("fire_interval", 0.5))
	pressed = false
	hold_wait = cooldown * HOLD_SLOWDOWN
	if def.has("steady"):
		settled = minf(1.0, settled + maxf(0.08, cooldown * 0.6))
	if def.has("burst"):
		# The shots of a burst come quickly and the pause after makes up the time.
		var shots := int(def["burst"])
		burst_left = shots - 1 if burst_left <= 0 else burst_left - 1
		cooldown *= BURST_SPEED if burst_left > 0 else shots - (shots - 1) * BURST_SPEED
	ammo_limited = rules.ammo_limits
	if rules.ammo_limits and not is_melee():
		ammo = maxi(0, ammo - 1)
	if magazine() > 0:
		loaded -= 1
		# The magazine is empty: reload it, if there is ammo left for another.
		if loaded <= 0 and (ammo > 0 or not rules.ammo_limits):
			reload_left = reload_time()
		if loaded <= 0:
			burst_left = 0
