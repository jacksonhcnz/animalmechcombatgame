class_name Silhouette
extends RefCounted
## Draws a copy of part of a mech's 3D model as a flat black silhouette, for the HUD. The copy lives
## in its own small world inside a SubViewport with an orthographic camera, and is drawn once (and
## again only when asked), so it costs nothing frame to frame.

## The silhouette colour, and the colour of a part that has been knocked out.
const INK := Color(0.0, 0.0, 0.0)
const LOST := Color(0.62, 0.62, 0.6)
## Draws a picture with a thin white line round its edge (about `width` screen pixels), so the
## black silhouette shows up on dark ground as well as light.
const OUTLINE_SHADER := """
shader_type canvas_item;
uniform float width = 1.4;
uniform vec4 outline_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
varying vec4 tint;
void vertex() {
	tint = COLOR;
}
void fragment() {
	vec4 own = texture(TEXTURE, UV);
	vec2 step_uv = vec2(abs(dFdx(UV.x)), abs(dFdy(UV.y))) * width;
	float near = 0.0;
	for (int i = 0; i < 8; i++) {
		float angle = float(i) * 0.785398;
		near = max(near, texture(TEXTURE, UV + vec2(cos(angle), sin(angle)) * step_uv).a);
	}
	vec4 edge = vec4(outline_color.rgb, outline_color.a * near);
	COLOR = mix(edge, own, own.a) * tint;
}
"""

static var _outline: Shader

var viewport: SubViewport
var camera: Camera3D
## The copied model, in the viewport's own world.
var model: Node3D

var _view_dir: Vector3
var _up_hint: Vector3
var _ink := _flat(INK)
var _lost := _flat(LOST)


## Copies `source` (and everything under it) into a new viewport of `pixels` size, seen from
## `view_dir` (pointing from the model toward the camera), with `up_hint` pointing up the picture.
## `reset` puts the copy at the origin with no rotation, for a weapon that is mounted at an angle.
func _init(source: Node3D, pixels: Vector2i, view_dir: Vector3, reset: bool = false, up_hint: Vector3 = Vector3.UP) -> void:
	viewport = SubViewport.new()
	viewport.size = pixels
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	model = source.duplicate() as Node3D
	if reset:
		model.transform = Transform3D(Basis.from_scale(source.scale), Vector3.ZERO)
	_strip(model)
	viewport.add_child(model)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.05
	camera.far = 1000.0
	viewport.add_child(camera)
	_view_dir = view_dir.normalized()
	_up_hint = up_hint


## Adds the viewport to the scene (it must be in the tree to draw) and points the camera.
func attach(parent: Node) -> void:
	parent.add_child(viewport)
	_frame(_view_dir)


## A TextureRect showing the silhouette with its white outline. Size and place it yourself.
func make_rect() -> TextureRect:
	if _outline == null:
		_outline = Shader.new()
		_outline.code = OUTLINE_SHADER
	var rect := TextureRect.new()
	rect.texture = viewport.get_texture()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = _outline
	rect.material = material
	return rect


## Where the picture goes inside `area`: as big as fits, keeping its shape, centred.
func fit(area: Rect2) -> Rect2:
	var shape := Vector2(viewport.size)
	var scale := minf(area.size.x / shape.x, area.size.y / shape.y)
	return Rect2(area.position + (area.size - shape * scale) * 0.5, shape * scale)


## Draws the silhouette again (after a part changed colour).
func redraw() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Colours one copied node and everything under it: black, or grey when it has been knocked out.
func set_lost(node: Node, lost: bool) -> void:
	for mesh in _meshes(node):
		mesh.material_override = _lost if lost else _ink


## Where a point of the model shows up in the viewport, in pixels.
func to_pixels(point: Vector3) -> Vector2:
	return camera.unproject_position(point)


## The middle of some copied nodes' visible pieces, in the model's world.
func centre_of(nodes: Array) -> Vector3:
	var box := AABB()
	var first := true
	for node in nodes:
		var piece := _bounds(node)
		if piece.size == Vector3.ZERO:
			continue
		box = piece if first else box.merge(piece)
		first = false
	if first:
		return (nodes[0] as Node3D).global_position
	return box.get_center()


## Keeps only what can be seen, all of it shown, in flat black.
func _strip(node: Node) -> void:
	for child in node.get_children():
		if child is Area3D or child is CollisionShape3D or child is Camera3D or child is Light3D \
				or child is GPUParticles3D or child is CPUParticles3D or child is AudioStreamPlayer3D \
				or child.name == "ChargeGlow":
			node.remove_child(child)
			child.free()
		else:
			_strip(child)
	if node is Node3D:
		(node as Node3D).visible = true
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = _ink


func _frame(view_dir: Vector3) -> void:
	# Fit the camera to the model as seen from this side, with a little room round the edge. Each
	# piece's own box is measured, which fits far closer than one box round the whole model.
	var box := _bounds(model)
	var centre := box.get_center()
	var up := _up_hint if absf(view_dir.dot(_up_hint.normalized())) < 0.98 else Vector3.FORWARD
	camera.look_at_from_position(centre + view_dir * 200.0, centre, up)
	var right := camera.global_transform.basis.x
	var cam_up := camera.global_transform.basis.y
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for mesh in _meshes(model):
		if mesh.mesh == null:
			continue
		var piece := mesh.mesh.get_aabb()
		for i in 8:
			var corner := mesh.global_transform * piece.get_endpoint(i) - centre
			var p := Vector2(corner.dot(right), corner.dot(cam_up))
			lo = lo.min(p)
			hi = hi.max(p)
	if lo.x == INF:
		return
	var middle := (lo + hi) * 0.5
	camera.global_position += right * middle.x + cam_up * middle.y
	var aspect := float(viewport.size.x) / float(viewport.size.y)
	camera.size = maxf(maxf(hi.y - lo.y, (hi.x - lo.x) / aspect) * 1.04, 0.1)


func _bounds(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for mesh in _meshes(node):
		if mesh.mesh == null:
			continue
		var piece := mesh.global_transform * mesh.mesh.get_aabb()
		box = piece if first else box.merge(piece)
		first = false
	return box


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		found.append(node)
	for child in node.get_children():
		found.append_array(_meshes(child))
	return found


static func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material
