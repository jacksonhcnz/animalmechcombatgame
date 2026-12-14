class_name VoiceWheel
extends Control
## The voice menu: a ring of radio calls in the middle of the screen while its button (the middle
## mouse button) is held. Moving the mouse or the right stick toward a call picks it, letting go
## sends it, and letting go in the middle sends nothing. The match scene opens and closes it, and
## PlayerController turns the aim over to it while it's open.

## The calls, clockwise from the top.
const CALLS: Array[Dictionary] = [
	{"id": "follow", "title": "Follow me"},
	{"id": "attack", "title": "Attack\nmy target"},
	{"id": "spotted", "title": "Enemy\nspotted"},
	{"id": "flank", "title": "Flank\nmy target"},
	{"id": "hold", "title": "Hold here"},
	{"id": "free", "title": "Weapons\nfree"},
	{"id": "help", "title": "Need help"},
	{"id": "thanks", "title": "Nice work"},
]
const INNER := 74.0
const OUTER := 196.0
## How far the pointer goes, and how far out it must be to pick a call (in pixels of mouse travel).
const REACH := 100.0
const DEAD := 34.0
## A stick springs back when let go: the pick is kept this long, so both can be released together.
const STICK_HOLD := 0.35

var _open := false
var _aim := Vector2.ZERO
var _stick_left := 0.0


static func ids() -> Array[String]:
	var all: Array[String] = []
	for call in CALLS:
		all.append(str(call["id"]))
	return all


func _ready() -> void:
	name = "VoiceWheel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


## Opens with nothing picked.
func open() -> void:
	_open = true
	_aim = Vector2.ZERO
	_stick_left = 0.0
	visible = true
	queue_redraw()


func is_open() -> bool:
	return _open


## Closes it without sending anything.
func close() -> void:
	_open = false
	visible = false


## Closes it; returns the call that was picked ("" for none).
func release() -> String:
	var at := picked()
	close()
	return str(CALLS[at]["id"]) if at >= 0 else ""


## Which call the pointer is on (its place in CALLS), or -1 in the middle.
func picked() -> int:
	if _aim.length() < DEAD:
		return -1
	return posmod(roundi(_aim.angle_to(Vector2.UP) / -TAU * CALLS.size()), CALLS.size())


## The mouse moved.
func point(relative: Vector2) -> void:
	_aim = (_aim + relative).limit_length(REACH)
	queue_redraw()


## Where the aiming stick is held (each axis -1 to 1, down positive).
func point_stick(stick: Vector2, delta: float) -> void:
	if stick.length() > 0.5:
		_aim = stick.normalized() * REACH
		_stick_left = STICK_HOLD
		queue_redraw()
	elif _stick_left > 0.0:
		_stick_left -= delta
		if _stick_left <= 0.0:
			_aim = Vector2.ZERO
			queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	var chosen := picked()
	var step := TAU / CALLS.size()
	var font := get_theme_default_font()
	for i in CALLS.size():
		var middle := -PI / 2.0 + step * i
		var on := i == chosen
		var fill := Color(UiKit.PANEL, 0.86)
		if on:
			fill = Color(UiKit.LIME, 0.94)
		var wedge := PackedVector2Array()
		for k in 13:
			wedge.append(centre + Vector2.from_angle(middle + step * (k / 12.0 - 0.5) * 0.96) * OUTER)
		for k in 13:
			wedge.append(centre + Vector2.from_angle(middle - step * (k / 12.0 - 0.5) * 0.92) * INNER)
		draw_colored_polygon(wedge, fill)
		wedge.append(wedge[0])
		draw_polyline(wedge, UiKit.LIME if on else UiKit.BORDER, 1.5, true)
		var ink := UiKit.BG if on else UiKit.TEXT
		_text(font, centre + Vector2.from_angle(middle) * (INNER + OUTER) * 0.5, str(CALLS[i]["title"]), 16, ink)
	draw_circle(centre, INNER - 8.0, Color(UiKit.BG, 0.8))
	var hint := "Let go\nto send" if chosen >= 0 else "Let go\nto cancel"
	_text(font, centre, hint, 14, UiKit.DIM)
	if chosen >= 0:
		draw_circle(centre + _aim.normalized() * (INNER - 8.0), 5.0, UiKit.LIME)


## Text centred on a point, a line at a time.
func _text(font: Font, at: Vector2, text: String, font_size: int, colour: Color) -> void:
	var lines := text.split("\n")
	var height := font.get_height(font_size)
	var y := at.y - height * lines.size() * 0.5 + font.get_ascent(font_size)
	for line in lines:
		var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, Vector2(at.x - width * 0.5, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)
		y += height
