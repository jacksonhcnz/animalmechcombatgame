class_name UpgradeLook
extends RefCounted
## What story mode's part upgrades look like on a mech: extra pieces added to its parts' shapes
## (in the same form as a part's "visual" pieces, see data/README.md), more of them at each level.
##   Armour        plates on the body's sides, then on top, the legs and the head
##   Actuators     hydraulic rams on the legs (on the wings for a flyer)
##   Servos        caps on the joints, bigger with each level
##   Reactor       exhaust stacks on the back, with a glow, one more each level
##   Fire control  an antenna on the head, then a dish, a sensor and a second antenna
## Pieces are placed from each part's box (`size`), with the mech facing -z, so they fit any mech.

## The extra pieces for a part, for a mech's upgrade levels ({"armour": 2, ...}). `rear_torso` is
## the id of the body part furthest back, which carries the exhausts.
static func pieces_for(part: Dictionary, levels: Dictionary, rear_torso: String) -> Array:
	var extra: Array = []
	if levels.is_empty():
		return extra
	var kind := str(part.get("kind", ""))
	var size: Array = part.get("size", [1, 1, 1])
	var sx := float(size[0])
	var sy := float(size[1])
	var sz := float(size[2])
	# Which way is out from the mech's middle for a part on one side (+1 right, -1 left, 0 middle).
	var pos: Array = part.get("pos", [0, 0, 0])
	var side := signf(float(pos[0])) if absf(float(pos[0])) > 0.2 else 0.0
	var armour := int(levels.get("armour", 0))
	var actuators := int(levels.get("actuators", 0))
	var servos := int(levels.get("servos", 0))
	var reactor := int(levels.get("reactor", 0))
	var fire_control := int(levels.get("fire_control", 0))

	if armour > 0 and kind == "torso":
		var thick := 0.1 + 0.035 * armour
		for x in [-1.0, 1.0]:
			extra.append(_box([thick, sy * 0.4, sz * (0.3 + 0.06 * armour)], [x * (sx * 0.5 + thick * 0.5 - 0.03), -sy * 0.05, 0.0], "dark"))
		if armour >= 3:
			extra.append(_box([sx * 0.55, 0.14, sz * 0.5], [0.0, sy * 0.5 + 0.05, 0.0], "accent"))
	if armour >= 4 and kind == "leg":
		var out := side if side != 0.0 else 1.0
		extra.append(_box([0.1, sy * 0.6, sz * 0.8], [out * (sx * 0.5 + 0.04), sy * 0.1, 0.0], "dark"))
	if armour >= 5 and kind == "head":
		extra.append(_box([sx * 0.8, 0.12, sz * 0.45], [0.0, sy * 0.5 + 0.04, -sz * 0.1], "dark"))

	if actuators > 0 and kind == "leg":
		var radius := 0.07 + 0.025 * actuators
		extra.append(_cylinder(radius, sy * 0.8, [0.0, 0.0, sz * 0.5 + radius], [0, 0, 0], "metal"))
		if actuators >= 2:
			extra.append(_cylinder(radius * 1.5, 0.12, [0.0, sy * 0.38, sz * 0.5 + radius], [0, 0, 0], "black"))
		if actuators >= 3 and side != 0.0:
			extra.append(_cylinder(radius, sy * 0.7, [side * (sx * 0.5 + radius), 0.0, 0.0], [0, 0, 0], "metal"))
		if actuators >= 4:
			extra.append(_box([sx * 0.7, 0.12, sz * 0.7], [0.0, -sy * 0.3, 0.0], "accent"))
	if actuators > 0 and kind == "wing" and side != 0.0:
		var radius := 0.05 + 0.02 * actuators
		extra.append(_cylinder(radius, sx * 0.8, [0.0, -sy * 0.5 - radius, sz * 0.2], [0, 0, 90], "black"))
		if actuators >= 3:
			extra.append(_cylinder(radius, sx * 0.6, [0.0, -sy * 0.5 - radius, -sz * 0.2], [0, 0, 90], "black"))

	if servos > 0 and kind == "joint":
		var radius := 0.2 + 0.07 * servos
		for x in [-1.0, 1.0]:
			extra.append(_cylinder(radius, 0.14, [x * (sx * 0.5 + 0.05), 0.0, 0.0], [0, 0, 90], "accent"))
			if servos >= 3:
				extra.append(_cylinder(radius * 0.55, 0.2, [x * (sx * 0.5 + 0.13), 0.0, 0.0], [0, 0, 90], "metal"))

	if reactor > 0 and str(part.get("id", "")) == rear_torso:
		var stacks := clampi(reactor, 1, 4)
		var length := 0.5 + 0.1 * reactor
		for i in stacks:
			var x := (float(i) - float(stacks - 1) * 0.5) * minf(0.55, sx / maxf(1.0, stacks))
			var at := [x, sy * 0.2, sz * 0.5 + length * 0.5 - 0.1]
			extra.append(_cylinder(0.18, length, at, [90, 0, 0], "black"))
			extra.append(_cylinder(0.1, 0.06, [x, sy * 0.2, sz * 0.5 + length - 0.08], [90, 0, 0], "eye"))

	if fire_control > 0 and kind == "head":
		# Sized to the head, so a small head gets a small antenna.
		var height := sy * (0.25 + 0.12 * fire_control)
		var thin := maxf(0.025, sx * 0.022)
		extra.append(_cylinder(thin, height, [sx * 0.25, sy * 0.5 + height * 0.5, sz * 0.25], [0, 0, 0], "black"))
		if fire_control >= 2:
			extra.append(_cylinder(sx * 0.1, 0.04, [sx * 0.25, sy * 0.5 + height, sz * 0.25], [20, 0, 0], "metal"))
		if fire_control >= 3:
			extra.append(_box([sx * 0.1, sx * 0.1, sx * 0.16], [-sx * 0.5 - sx * 0.03, sy * 0.15, -sz * 0.2], "eye"))
		if fire_control >= 4:
			extra.append(_cylinder(thin, height * 0.7, [-sx * 0.25, sy * 0.5 + height * 0.35, sz * 0.25], [0, 0, 0], "black"))
	return extra


## The body part furthest back (the exhausts go on it).
static func rear_torso(parts: Array) -> String:
	var best := ""
	var best_z := -INF
	for part: Dictionary in parts:
		if str(part.get("kind", "")) == "torso" and float(part.get("pos", [0, 0, 0])[2]) > best_z:
			best_z = float(part["pos"][2])
			best = str(part["id"])
	return best


static func _box(size: Array, pos: Array, tone: String) -> Dictionary:
	return {"shape": "box", "size": size, "pos": pos, "tone": tone}


static func _cylinder(radius: float, height: float, pos: Array, rot: Array, tone: String) -> Dictionary:
	return {"shape": "cylinder", "size": [radius * 2.0, height, radius * 2.0], "pos": pos, "rot_deg": rot, "tone": tone}
