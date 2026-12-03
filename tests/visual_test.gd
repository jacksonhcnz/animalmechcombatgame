extends SceneTree
## Checks the shaped visual pieces of a part: pieces exist, hitboxes stay plain boxes, damage
## colours reach the pieces, and all three mechs are drawn from pieces.
## Run with: godot --headless --path . --script tests/visual_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _run() -> void:
	var rules := Ruleset.load_id("standard")
	var lion := Mech.create("lion", rules)
	var raptor := Mech.create("velociraptor", rules)
	root.add_child(lion)
	root.add_child(raptor)
	await physics_frame

	var meshes: Dictionary = lion.get("_part_meshes")
	var triangles := 0
	var nodes := 0
	for part_id in meshes:
		for child in (meshes[part_id] as Node).get_children():
			if child is MeshInstance3D and child.name == "Pieces":
				nodes += 1
				var mesh := (child as MeshInstance3D).mesh
				_check(mesh.get_surface_count() == 1, "%s's pieces are drawn in one call" % part_id)
				triangles += mesh.surface_get_array_len(0) / 3
	_check(triangles > 2000, "the lion is built from many shaped pieces (%d triangles)" % triangles)
	_check(nodes <= meshes.size(), "one joined mesh a part at most (%d for %d parts)" % [nodes, meshes.size()])
	_check((meshes["torso"] as MeshInstance3D).mesh == null, "a visual part has no plain box")
	var hitbox: Area3D = lion.get("_hitboxes")["torso"]
	_check((hitbox.get_child(0) as CollisionShape3D).shape is BoxShape3D, "its hitbox is still a box")
	_check(((hitbox.get_child(0) as CollisionShape3D).shape as BoxShape3D).size.is_equal_approx(Vector3(2.592, 2.6, 3.2)), "hitbox keeps the data size")
	_check((raptor.get("_part_meshes")["torso"] as MeshInstance3D).mesh == null, "the velociraptor is drawn from pieces too")
	var pterodactyl := Mech.create("pterodactyl", rules)
	root.add_child(pterodactyl)
	var wing := (pterodactyl.get("_part_meshes")["wing_l"] as Node).get_node("Pieces") as MeshInstance3D
	_check(wing.mesh.surface_get_array_len(0) / 3 > 60, "the pterodactyl wing is a built truss")
	pterodactyl.queue_free()

	var piece := (meshes["torso"] as Node).get_node("Pieces") as MeshInstance3D
	var colors: PackedColorArray = piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	_check(colors.size() == piece.mesh.surface_get_array_len(0), "every vertex has its piece's colour")
	var shade := piece.material_override as ShaderMaterial
	var before := float(shade.get_shader_parameter("tint"))
	lion.take_hit("torso", 60.0)
	var after := float(shade.get_shader_parameter("tint"))
	_check(is_zero_approx(before) and after > 0.0, "damage darkens the pieces of a part (%.2f to %.2f)" % [before, after])

	lion.queue_free()
	raptor.queue_free()
	await process_frame
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
