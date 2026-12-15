class_name PauseMenu
extends CanvasLayer
## Esc opens this panel in a match or the test range: resume, or go back to the main menu.
## The game keeps running behind it (a networked match cannot pause).

signal leave_requested
signal loadouts_requested
signal stats_requested
signal locker_requested

## The test range adds a Loadouts button.
var loadouts_button: bool = false
## Matches add a Pilot stats button (the stats of everyone on the server).
var stats_button: bool = false
## Matches add a Chat logs button (what the computer pilots said; see ChatLog).
var chat_button: bool = false
## What the leave button says (story mode leaves to the career hub).
var leave_text: String = "Main menu"

var _panel: Control
var _locker_button: Button


func _ready() -> void:
	layer = 20
	_panel = ColorRect.new()
	(_panel as ColorRect).color = Color(0.0, 0.0, 0.0, 0.55)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.visible = false
	add_child(_panel)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 8)
	center.add_child(box)
	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_button(box, "Resume", close)
	if loadouts_button:
		_button(box, "Loadouts", func() -> void: loadouts_requested.emit())
	if stats_button:
		_button(box, "Pilot stats", func() -> void: stats_requested.emit())
	if stats_button:
		_locker_button = _button(box, "Gun locker", func() -> void: locker_requested.emit())
		_locker_button.name = "GunLocker"
		_locker_button.visible = false
	if chat_button:
		_button(box, "Chat logs (temporary)", func() -> void: ChatLogView.open(get_tree().root))
	_button(box, leave_text, func() -> void: leave_requested.emit())


## Matches played with loot guns show the gun locker.
func show_locker(on: bool) -> void:
	if _locker_button != null:
		_locker_button.visible = on


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func is_open() -> bool:
	return _panel.visible


func open() -> void:
	_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	_panel.visible = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func toggle() -> void:
	if is_open():
		close()
	else:
		open()
