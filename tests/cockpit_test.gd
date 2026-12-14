extends SceneTree
## Checks the cockpit: every mech sits in the cockpit pod model, drawn over the view from the
## pilot's eyes. It shows only in cockpit view (not third person, not through the sniper scope),
## never blocks the crosshair, leaves most of the view open, keeps up with the window size, and is
## forced on in hardcore. Run with:
##   godot --headless --path . --script tests/cockpit_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	OldWeapons.use()
	create_timer(150.0).timeout.connect(func() -> void:
		printerr("FAIL: cockpit test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


## Gives every mesh in the pod a collision shape, so rays can be cast through it.
func _make_solid(node: Node) -> int:
	var count := 0
	for child in node.get_children():
		count += _make_solid(child)
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		(node as MeshInstance3D).create_trimesh_collision()
		count += 1
	return count


## Whether the pod covers this spot on the screen (fractions of the width and height).
func _covered(cockpit: CockpitInterior, spot: Vector2) -> bool:
	var camera := cockpit.pilot_camera()
	var size := Vector2(cockpit.view().size)
	var pixel := spot * size
	var from := camera.project_ray_origin(pixel)
	var ray := PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(pixel) * 15.0)
	return not camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _run() -> void:
	var range_scene: Node3D = load("res://scenes/test_range.tscn").instantiate()
	root.add_child(range_scene)
	await _frames(40)
	range_scene.controller.set_physics_process(false)

	for mech_id in GameData.ids("mechs"):
		range_scene.start(mech_id, "practice")
		await _frames(40)
		var player: Mech = range_scene.player
		range_scene.controller.set_physics_process(false)
		var cockpit := player.cockpit_interior
		_check(cockpit != null, "%s has a cockpit" % mech_id)
		_check(cockpit.get_parent() == player.get_node("AimPivot"), "%s cockpit follows the cockpit camera" % mech_id)
		_check(cockpit.visible and cockpit.showing(), "%s cockpit shows in cockpit view" % mech_id)
		var meshes := _make_solid(cockpit.pod())
		_check(meshes > 20, "%s sits in the cockpit pod model (%d pieces)" % [mech_id, meshes])
		_check(is_equal_approx(cockpit.pilot_camera().fov, player.cockpit_camera.fov), "the pod is seen with the cockpit camera's view")
		_check(cockpit.view().size == Vector2i(root.get_visible_rect().size), "the pod is drawn at the window's size")
		await _frames(3)

		# The middle of the view, round the crosshair, is clear.
		var blocked: Array[String] = []
		for dx in [-0.1, 0.0, 0.1]:
			for dy in [-0.12, 0.0, 0.12]:
				if _covered(cockpit, Vector2(0.5 + dx, 0.5 + dy)):
					blocked.append("(%.2f, %.2f)" % [0.5 + dx, 0.5 + dy])
		_check(blocked.is_empty(), "%s cockpit keeps clear of the crosshair (blocked at %s)" % [mech_id, ", ".join(blocked)])
		# Above the console, most of the view is open.
		var hidden := 0
		var samples := 0
		for gx in 32:
			for gy in 18:
				var spot := Vector2((gx + 0.5) / 32.0, (gy + 0.5) / 18.0)
				if spot.y > CockpitInterior.console_top({}):
					continue
				samples += 1
				if _covered(cockpit, spot):
					hidden += 1
		var share := float(hidden) / maxf(samples, 1.0)
		print("%s cockpit hides %.0f%% of the view above the console" % [mech_id, share * 100.0])
		_check(share > 0.05 and share < 0.35, "%s cockpit frames the view but leaves most of it open (hides %.0f%%)" % [mech_id, share * 100.0])

		player.toggle_view()
		await _frames(2)
		_check(not cockpit.showing(), "%s cockpit hides in third-person view" % mech_id)
		player.toggle_view()
		await _frames(2)
		_check(cockpit.showing(), "and comes back in cockpit view")

	# Through the sniper scope the pod gets out of the way, and comes back after.
	LoadoutStore.path = "user://cockpit_test_loadouts.json"
	DirAccess.remove_absolute(LoadoutStore.path)
	LoadoutStore.reset()
	LoadoutStore.save_slot("velociraptor", 0, "Sniper", {"primary": "autocannon", "secondary": "rocket_pod", "equipment": "sniper_rifle", "perk": "none"})
	LoadoutStore.set_active("velociraptor", 0)
	range_scene.start("velociraptor", "practice")
	await _frames(30)
	range_scene.controller.set_physics_process(false)
	var sniper: Mech = range_scene.player
	sniper.controls.clear()
	sniper.controls.use_equipment = true
	await _frames(2)
	sniper.controls.use_equipment = false
	await _frames(30)
	_check(sniper.sniping and not sniper.cockpit_interior.showing(), "the cockpit gets out of the way of the sniper scope")
	sniper.controls.use_equipment = true
	await _frames(2)
	sniper.controls.use_equipment = false
	await _frames(30)
	_check(not sniper.sniping and sniper.cockpit_interior.showing(), "and comes back after")
	DirAccess.remove_absolute(LoadoutStore.path)

	range_scene.start("lion", "hardcore")
	await _frames(20)
	var hardcore_player: Mech = range_scene.player
	hardcore_player.toggle_view()
	await _frames(2)
	_check(hardcore_player.cockpit_interior.showing(), "hardcore keeps the cockpit view and its cockpit")

	print("cockpit_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
