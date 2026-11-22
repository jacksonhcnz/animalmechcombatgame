extends SceneTree
## Checks the cockpit interior: it surrounds the camera, shows only in cockpit view, never
## blocks the crosshair, and is forced on in hardcore. Run with:
##   godot --headless --path . --script tests/cockpit_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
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
		_check(player.cockpit_interior != null, "%s has a cockpit interior" % mech_id)
		_check(player.cockpit_interior.get_parent() == player.get_node("AimPivot"), "%s interior is attached to the cockpit camera pivot" % mech_id)
		_check(player.cockpit_interior.visible, "%s interior shows in cockpit view" % mech_id)

		# The opening around the crosshair stays clear: no structure crosses the centre of the view.
		var camera: Camera3D = player.cockpit_camera
		var clear := true
		var has_console := false
		for child in player.cockpit_interior.get_children():
			var node := child as MeshInstance3D
			if node.name == "Nose" or not node.mesh is BoxMesh:
				if node.name == "Console":
					has_console = true
					# The console is below the line of sight, from its near edge to its far edge.
					for vertex in (node.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
						if (vertex as Vector3).y > 0.0:
							clear = false
				continue
			var local: Vector3 = camera.global_transform.affine_inverse() * node.global_position
			var half: Vector3 = (node.mesh as BoxMesh).size * 0.5
			var rotated := node.global_transform.basis.inverse() * (camera.global_position - node.global_position)
			if absf(rotated.x) < half.x and absf(rotated.y) < half.y and absf(rotated.z) < half.z:
				clear = false
			# A ray straight ahead of the camera must pass the frame without touching it.
			var ahead := node.global_transform.basis.inverse() * (camera.global_position - camera.global_transform.basis.z * local.length() - node.global_position)
			if absf(ahead.x) < half.x and absf(ahead.y) < half.y and absf(ahead.z) < half.z:
				clear = false
		_check(has_console, "%s has a console for the readouts" % mech_id)
		_check(clear, "%s cockpit frame leaves the centre of the view clear" % mech_id)
		# No piece of the cockpit, whatever its shape, covers the area round the crosshair: the
		# middle fifth of the screen across and a third of it down.
		var covering: Array[String] = []
		var outlines: Array[PackedVector2Array] = []
		for child in player.cockpit_interior.get_children():
			var piece := child as MeshInstance3D
			if piece.name == "Console" or piece.name.begins_with("Bay"):
				continue
			# The piece's real outline on screen: its corners (a box) or its vertices (a flat plate);
			# for the nose (a copy of a body part), the corners of each of its pieces.
			var points: Array[Vector3] = []
			if piece.mesh is ArrayMesh:
				for vertex in (piece.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					points.append(piece.global_transform * vertex)
			elif piece.mesh != null:
				for i in 8:
					points.append(piece.global_transform * piece.mesh.get_aabb().get_endpoint(i))
			else:
				for sub in piece.find_children("*", "MeshInstance3D", true, false):
					if (sub as MeshInstance3D).mesh != null:
						for i in 8:
							points.append(sub.global_transform * (sub as MeshInstance3D).mesh.get_aabb().get_endpoint(i))
			var flat := PackedVector2Array()
			var behind := false
			for world in points:
				if camera.is_position_behind(world):
					behind = true
					break
				flat.append(camera.unproject_position(world) / Vector2(root.get_visible_rect().size))
			if behind:
				continue
			var outline := Geometry2D.convex_hull(flat)
			outlines.append(outline)
			var hits := false
			for gx in 5:
				for gy in 5:
					if Geometry2D.is_point_in_polygon(Vector2(0.4 + 0.05 * gx, 0.34 + 0.08 * gy), outline):
						hits = true
			if hits:
				covering.append(str(piece.name))
		_check(covering.is_empty(), "%s cockpit keeps clear of the crosshair (%s)" % [mech_id, ", ".join(covering)])
		# How much of the screen above the console the cockpit hides. The lion's once walled the
		# pilot in; now it hides less than a fifth of the view.
		var hidden := 0
		var samples := 0
		for gx in 48:
			for gy in 27:
				var spot := Vector2((gx + 0.5) / 48.0, (gy + 0.5) / 27.0)
				if spot.y > CockpitInterior.console_top(player.def["cockpit_frame"]):
					continue
				samples += 1
				for outline in outlines:
					if Geometry2D.is_point_in_polygon(spot, outline):
						hidden += 1
						break
		var share := float(hidden) / maxf(samples, 1.0)
		print("%s cockpit hides %.0f%% of the view above the console" % [mech_id, share * 100.0])
		if mech_id == "lion":
			_check(share < 0.2, "the lion cockpit leaves most of the view open (hides %.0f%%)" % (share * 100.0))
		_check(str(player.def["cockpit_frame"].get("style", "frame")) != "frame", "%s has its own cockpit style" % mech_id)
		if player.def["cockpit_frame"].has("nose"):
			var nose := player.cockpit_interior.get_node_or_null("Nose")
			_check(nose != null and nose.is_visible_in_tree(), "%s's nose is fixed to the cockpit, ahead of the pilot" % mech_id)
		# Nor does any of the mech's own body, landed or flying (the pterodactyl's beak once did).
		for flying in ([false, true] if player.is_flying() else [false]):
			if flying:
				player.start_airborne()
				await _frames(30)
			var blocked := ""
			var stack: Array = [player.rig]
			while not stack.is_empty():
				var node: Node = stack.pop_back()
				stack.append_array(node.get_children())
				if node is MeshInstance3D and node.mesh != null and node.is_visible_in_tree():
					var shape: AABB = node.global_transform * node.mesh.get_aabb()
					for step in 60:
						if shape.has_point(camera.global_position - camera.global_transform.basis.z * (0.2 + step * 0.2)):
							blocked = str(player.rig.get_path_to(node)).get_slice("/@", 0)
							break
			_check(blocked == "", "%s's own body stays out of the cockpit view%s (%s)" % [mech_id, " in flight" if flying else "", blocked])

		player.toggle_view()
		_check(not player.cockpit_interior.visible, "%s interior hides in third-person view" % mech_id)
		player.toggle_view()

	# Hardcore forces the cockpit view, so the interior is on.
	range_scene.start("lion", "hardcore")
	await _frames(40)
	var hardcore_player: Mech = range_scene.player
	hardcore_player.toggle_view()
	_check(hardcore_player.cockpit_interior.visible, "hardcore keeps the cockpit view and its interior")

	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
