class_name LockIndicator
extends Control
## The lock-on rockets' sight. While the aim is on an enemy, yellow corner brackets close in round
## it and a slow beep sounds; once locked they turn red, "LOCKED" shows under them and the beep
## turns quick and high. Rockets fired then chase that enemy.

const SEEK := Color("#ffd166")
const LOCKED := Color("#ff3b30")
## Seconds between beeps while locking, and once locked.
const SEEK_BEEP := 0.28
const LOCK_BEEP := 0.11

var _screen := Vector2.ZERO
var _size := 0.0
var _ratio := 0.0
var _showing := false
var _beep_left := 0.0
var _player: AudioStreamPlayer
var _seek_clip: AudioStream
var _lock_clip: AudioStream
var _font: Font


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_player = AudioStreamPlayer.new()
	_player.bus = "Effects"
	_player.volume_db = -6.0
	add_child(_player)
	_seek_clip = Sfx.stream("lock_seek")
	_lock_clip = Sfx.stream("lock_tone")
	_font = ThemeDB.fallback_font


## Follows `mech`'s lock as seen through `camera`; `to_local_point` turns a screen point into this
## control's coordinates.
func refresh(mech: Mech, camera: Camera3D, to_local_point: Callable, delta: float) -> void:
	var target := mech.lock_target if mech != null else null
	_showing = target != null and is_instance_valid(target) and not target.is_dead() and not mech.is_dead() and camera != null
	if _showing:
		var point := Targeting.target_point(target)
		_showing = not camera.is_position_behind(point)
		if _showing:
			_screen = to_local_point.call(camera.unproject_position(point))
			var distance := camera.global_position.distance_to(point)
			_size = clampf(2600.0 / maxf(distance, 1.0), 22.0, 120.0)
			_ratio = mech.lock_ratio
	_beep(delta, _showing and mech.is_player)
	queue_redraw()


func _beep(delta: float, active: bool) -> void:
	if not active:
		_beep_left = 0.0
		return
	_beep_left -= delta
	if _beep_left > 0.0:
		return
	var locked := _ratio >= 1.0
	_beep_left = LOCK_BEEP if locked else SEEK_BEEP
	var clip := _lock_clip if locked else _seek_clip
	if clip != null:
		_player.stream = clip
		_player.play()


func is_locked() -> bool:
	return _showing and _ratio >= 1.0


func _draw() -> void:
	if not _showing:
		return
	var locked := _ratio >= 1.0
	var color := LOCKED if locked else SEEK
	# Locking: the brackets start wide and close in as the lock builds.
	var half := _size * (1.0 + (1.0 - _ratio) * 1.2)
	var arm := maxf(8.0, half * 0.45)
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var tip: Vector2 = _screen + corner * half
		for line: Array in [[tip, tip - Vector2(corner.x * arm, 0)], [tip, tip - Vector2(0, corner.y * arm)]]:
			draw_line(line[0], line[1], Color(0, 0, 0, 0.6), 5.0, true)
			draw_line(line[0], line[1], color, 2.5, true)
	if locked:
		var d := 6.0
		var diamond := PackedVector2Array([_screen + Vector2(0, -d), _screen + Vector2(d, 0), _screen + Vector2(0, d), _screen + Vector2(-d, 0)])
		draw_colored_polygon(diamond, color)
		var text := "LOCKED"
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var spot := _screen + Vector2(-width * 0.5, half + 20.0)
		draw_string_outline(_font, spot, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.7))
		draw_string(_font, spot, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, color)
