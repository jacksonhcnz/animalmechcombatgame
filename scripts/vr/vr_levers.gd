class_name VrLevers
extends Node3D
## The cockpit's throttle and joystick for VR "levers" controls: reach out, squeeze the grip
## button on a handle to take hold, and move it.
##
## The throttle (left side) slides forward and back and stays where it is let go: forward drives
## forward, back reverses, with a notch in the middle for stop. The joystick (right side) tilts:
## left and right turn, pulled back climbs (or jumps) and pushed forward dives; let go, it springs
## back to the middle. Positions are in the VR origin's space, which is the pilot's head once the
## view has been re-centred (x right, y up, -z ahead), so they sit by a seated pilot's hands.

const THROTTLE_REST := Vector3(-0.3, -0.42, -0.3)
const THROTTLE_TRAVEL := 0.14
const STICK_BASE := Vector3(0.3, -0.52, -0.3)
const STICK_HEIGHT := 0.16
const STICK_TRAVEL := 0.12
const STICK_TILT_DEG := 25.0
## How close a hand must be to a handle to take hold of it (metres).
const GRAB_REACH := 0.13
## Throttle positions this close to the middle count as stop.
const DETENT := 0.12

## The throttle, -1 (full reverse) to 1 (full ahead).
var throttle: float = 0.0
## The joystick: x is right, y is pushed forward. Each -1 to 1.
var stick: Vector2 = Vector2.ZERO
## Which handle each hand holds: "left"/"right" -> "throttle"/"stick".
var held: Dictionary = {}

var _was_gripping: Dictionary = {}
var _throttle_handle: MeshInstance3D
var _stick_pivot: Node3D
var _stick_handle: MeshInstance3D
var _glow: StandardMaterial3D
var _plain: StandardMaterial3D


func _init() -> void:
	name = "Levers"
	_plain = _material(Color("#2b3138"))
	_glow = _material(Color("#c8f560"))
	var rail := _box(Vector3(0.05, 0.03, THROTTLE_TRAVEL * 2.0 + 0.06), _material(Color("#1b1f24")))
	rail.position = THROTTLE_REST + Vector3(0.0, -0.06, 0.0)
	add_child(rail)
	_throttle_handle = _box(Vector3(0.06, 0.1, 0.05), _plain)
	_throttle_handle.position = THROTTLE_REST
	add_child(_throttle_handle)
	var base := _box(Vector3(0.1, 0.04, 0.1), _material(Color("#1b1f24")))
	base.position = STICK_BASE
	add_child(base)
	_stick_pivot = Node3D.new()
	_stick_pivot.position = STICK_BASE
	add_child(_stick_pivot)
	var shaft := _box(Vector3(0.025, STICK_HEIGHT, 0.025), _material(Color("#454c55")))
	shaft.position = Vector3(0.0, STICK_HEIGHT * 0.5, 0.0)
	_stick_pivot.add_child(shaft)
	_stick_handle = _box(Vector3(0.045, 0.09, 0.045), _plain)
	_stick_handle.position = Vector3(0.0, STICK_HEIGHT, 0.0)
	_stick_pivot.add_child(_stick_handle)


static func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m


static func _box(size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.material_override = material
	return box


## Where the throttle's handle is now (origin space).
func throttle_handle() -> Vector3:
	return THROTTLE_REST + Vector3(0.0, 0.0, -throttle * THROTTLE_TRAVEL)


## Where the top of the joystick is now (origin space).
func stick_handle() -> Vector3:
	return _stick_pivot.transform * Vector3(0.0, STICK_HEIGHT, 0.0)


## Takes the hands (see VrRig.hand) and moves the handles they hold.
func update(hands: Dictionary) -> void:
	for side in ["left", "right"]:
		var hand: Dictionary = hands.get(side, {})
		var gripping := float(hand.get("grip", 0.0)) > 0.6 and hand.has("pose")
		var at: Vector3 = (hand["pose"] as Transform3D).origin if hand.has("pose") else Vector3.ZERO
		if held.has(side):
			if not gripping:
				if held[side] == "stick":
					stick = Vector2.ZERO
				held.erase(side)
			elif held[side] == "throttle":
				var t := clampf(-(at.z - THROTTLE_REST.z) / THROTTLE_TRAVEL, -1.0, 1.0)
				throttle = 0.0 if absf(t) < DETENT else t
			else:
				var top := STICK_BASE + Vector3.UP * STICK_HEIGHT
				stick = Vector2(clampf((at.x - top.x) / STICK_TRAVEL, -1.0, 1.0), clampf(-(at.z - top.z) / STICK_TRAVEL, -1.0, 1.0))
		elif gripping and not bool(_was_gripping.get(side, false)):
			# Take hold of whichever free handle is within reach, the nearer first.
			var best := ""
			var nearest := GRAB_REACH
			for handle: Array in [["throttle", throttle_handle()], ["stick", stick_handle()]]:
				var taken := held.values().has(handle[0])
				if not taken and at.distance_to(handle[1]) <= nearest:
					nearest = at.distance_to(handle[1])
					best = handle[0]
			if best != "":
				held[side] = best
		_was_gripping[side] = gripping
	_pose(hands)


func _pose(hands: Dictionary) -> void:
	_throttle_handle.position = throttle_handle()
	_stick_pivot.rotation = Vector3(-stick.y * deg_to_rad(STICK_TILT_DEG), 0.0, -stick.x * deg_to_rad(STICK_TILT_DEG))
	# A handle glows while it is held, or while a free hand is close enough to take it.
	var near := {"throttle": false, "stick": false}
	for side in ["left", "right"]:
		if held.has(side):
			near[held[side]] = true
			continue
		var hand: Dictionary = hands.get(side, {})
		if hand.has("pose"):
			var at := (hand["pose"] as Transform3D).origin
			near["throttle"] = near["throttle"] or at.distance_to(throttle_handle()) <= GRAB_REACH
			near["stick"] = near["stick"] or at.distance_to(stick_handle()) <= GRAB_REACH
	_throttle_handle.material_override = _glow if near["throttle"] else _plain
	_stick_handle.material_override = _glow if near["stick"] else _plain


## Whether a hand is holding a handle (its grip then is not a button press).
func holding(side: String) -> bool:
	return held.has(side)
