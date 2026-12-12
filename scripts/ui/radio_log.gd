class_name RadioLog
extends VBoxContainer
## Story mode's team radio, down the left of the screen: your orders and your teammates' answers,
## one line each ("Rook Hale: Copy, flanking."), with a click of static as each one comes in. Lines
## can be queued with a delay, so answers come in one after another, and fade after a few seconds.
## It shows in every ruleset, hardcore included: it's the radio, not the HUD.
##
## Voice clips: a line plays `assets/audio/radio/<speaker>/<key>_<n>.ogg` when that file exists
## (`speaker` "you" or the teammate's personality, `key` the order or "refuse_<order>", `n` which
## of its lines in data/career.json, from 0). No clips are shipped yet: the game is text-only
## until recorded voices are added.

const VOICE_DIR := "res://assets/audio/radio/"
const MAX_LINES := 5
const SHOW_TIME := 5.0
const FADE_TIME := 1.0
const YOU_COLOUR := Color("#c8f560")
const MATE_COLOUR := Color("#e8edf2")
const REFUSE_COLOUR := Color("#ffb347")

## Lines waiting their turn: [{"left": seconds, "who", "text", "colour", "voice"}].
var _queue: Array[Dictionary] = []
var _static: AudioStreamPlayer
var _voice: AudioStreamPlayer
static var _click: AudioStreamWAV


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	name = "RadioLog"
	set_anchors_preset(Control.PRESET_CENTER_LEFT)
	offset_left = 24.0
	offset_top = -20.0
	add_theme_constant_override("separation", 2)
	_static = AudioStreamPlayer.new()
	_static.stream = click_sound()
	_static.bus = "Voice" if AudioServer.get_bus_index("Voice") != -1 else "Master"
	_static.volume_db = -14.0
	add_child(_static)
	_voice = AudioStreamPlayer.new()
	_voice.bus = _static.bus
	add_child(_voice)


## Queues a line to come over the radio in `delay` seconds. `voice` is the clip's name under
## VOICE_DIR without ".ogg" ("" for none).
func say(who: String, text: String, delay: float = 0.0, colour: Color = MATE_COLOUR, voice: String = "") -> void:
	if text.is_empty():
		return
	_queue.append({"left": delay, "who": who, "text": text, "colour": colour, "voice": voice})


## How many lines are showing (for tests).
func line_count() -> int:
	var count := 0
	for child in get_children():
		if child is Label:
			count += 1
	return count


func _process(delta: float) -> void:
	var due: Array[Dictionary] = []
	for entry in _queue:
		entry["left"] = float(entry["left"]) - delta
		if float(entry["left"]) <= 0.0:
			due.append(entry)
	for entry in due:
		_queue.erase(entry)
		_show(entry)


func _show(entry: Dictionary) -> void:
	var line := Label.new()
	line.text = "%s: %s" % [entry["who"], entry["text"]]
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_color_override("font_color", entry["colour"])
	line.add_theme_color_override("font_outline_color", Color("#101010"))
	line.add_theme_constant_override("outline_size", 5)
	line.add_theme_font_size_override("font_size", 18)
	add_child(line)
	var lines: Array[Label] = []
	for child in get_children():
		if child is Label and not child.is_queued_for_deletion():
			lines.append(child)
	while lines.size() > MAX_LINES:
		lines.pop_front().queue_free()
	if is_inside_tree():
		var fade := line.create_tween()
		fade.tween_interval(SHOW_TIME)
		fade.tween_property(line, "modulate:a", 0.0, FADE_TIME)
		fade.tween_callback(line.queue_free)
		_static.play()
		var clip := voice_clip(str(entry["voice"]))
		if clip != null:
			_voice.stream = clip
			_voice.play()


## The recorded clip for a line, or null when there's none.
static func voice_clip(voice: String) -> AudioStream:
	if voice.is_empty():
		return null
	var path := VOICE_DIR + voice + ".ogg"
	return load(path) if ResourceLoader.exists(path) else null


## A short burst of radio static, made here rather than recorded: fading noise, 0.12 s.
static func click_sound() -> AudioStreamWAV:
	if _click != null:
		return _click
	var rate := 22050
	var count := int(rate * 0.12)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in count:
		var fade := pow(1.0 - float(i) / count, 2.0)
		var sample := int(clampf(rng.randf_range(-1.0, 1.0) * fade * 0.6, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, sample)
	_click = AudioStreamWAV.new()
	_click.format = AudioStreamWAV.FORMAT_16_BITS
	_click.mix_rate = rate
	_click.data = data
	return _click
