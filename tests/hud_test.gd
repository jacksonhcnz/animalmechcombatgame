extends SceneTree
## Checks the picture HUD: the mech silhouette with its areas' health, the weapon pictures, and the
## "HUD as plain text" option that brings back the text lists. Run with:
##   godot --headless --path . --script tests/hud_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: hud test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _run() -> void:
	Settings.get_value("hud_plain_text")  # loads the settings
	Settings.values["hud_plain_text"] = false
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(30)

	# Parts are grouped into a few areas: each limb with its joints, the body, the guns, head, tail.
	var expected := {"lion": 8, "velociraptor": 7, "pterodactyl": 7}
	for mech_id in expected:
		range_scene.start(mech_id, "standard")
		await _frames(10)
		var hud: Hud = range_scene.hud
		_check(hud._diagram._groups.size() == expected[mech_id], "%s shows %d areas (%d)" % [mech_id, expected[mech_id], hud._diagram._groups.size()])
		_check(hud._rack._cards.size() == range_scene.player.weapons.size(), "%s has a picture for each weapon" % mech_id)

	range_scene.start("lion", "standard")
	await _frames(10)
	var hud: Hud = range_scene.hud
	var lion: Mech = range_scene.player
	_check(hud._diagram.visible and hud._rack.visible, "the pictures are shown by default")
	_check(not hud._parts_label.visible and not hud._weapons_label.visible, "and the text lists are hidden")
	_check(MechDiagram.area_of(lion.def, "knee_fl") == "leg_fl", "a joint counts toward its limb")
	_check(MechDiagram.area_of(lion.def, "hips") == "body" and MechDiagram.area_of(lion.def, "pod_l") == "guns", "the hindquarters join the body and the guns are one area")

	# Damage shows in the area's number, weighed by how much each part can take.
	var leg: Array = []
	for group in hud._diagram._groups:
		if group.has("leg_fl"):
			leg = group
	_check(is_equal_approx(hud._diagram.area_ratio(leg), 1.0), "an untouched leg is at 100")
	lion.take_hit("knee_fl", 20.0, null)
	await _frames(2)
	var knee := lion.damage.part_ratio("knee_fl")
	_check(knee < 1.0, "the elbow took the hit")
	var expected_ratio := (90.0 + 40.0 * knee) / (90.0 + 40.0)
	_check(absf(hud._diagram.area_ratio(leg) - expected_ratio) < 0.01, "a hurt elbow lowers its leg's number (%.2f, want %.2f)" % [hud._diagram.area_ratio(leg), expected_ratio])

	# The plain-text option brings the lists back.
	Settings.values["hud_plain_text"] = true
	await _frames(2)
	_check(hud._parts_label.visible and hud._weapons_label.visible, "HUD as plain text shows the text lists")
	_check(not hud._diagram.visible and not hud._rack.visible, "and hides the pictures")
	_check(hud._parts_label.text.contains("Front left elbow"), "the text list names every part")
	Settings.values["hud_plain_text"] = false
	await _frames(2)
	_check(hud._diagram.visible, "turning it off brings the pictures back")

	print("hud_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
