class_name ChatLogView
extends CanvasLayer
## The Chat logs screen (temporary, see ChatLog): the saved matches down the left, what was said in
## the one picked on the right. While a match is on it also shows that one, your own team's side
## only until it's over. Opened from the main menu, the story garage and the pause menu.

var _list: VBoxContainer
var _text: RichTextLabel
var _shown: String = ""


static func open(parent: Node) -> ChatLogView:
	var view := ChatLogView.new()
	parent.add_child(view)
	return view


func _ready() -> void:
	name = "ChatLogView"
	layer = 40
	var back := ColorRect.new()
	back.color = UiKit.BG
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	back.add_child(margin)
	var page := UiKit.vbox(margin, 12)
	var top := UiKit.hbox(page, 12)
	var titles := UiKit.vbox(top, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.mono("Temporary / Team radio"))
	titles.add_child(UiKit.heading("Chat logs", UiKit.TITLE_SIZE))
	var close := UiKit.outline_button("Close", queue_free)
	close.name = "CloseChatLogs"
	close.custom_minimum_size = Vector2(140, UiKit.CONTROL_HEIGHT)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(close)
	var columns := UiKit.hbox(page, 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(280, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	columns.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 16)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(panel)
	_text = RichTextLabel.new()
	_text.name = "ChatLogText"
	_text.selection_enabled = true
	_text.add_theme_color_override("default_color", UiKit.TEXT)
	_text.add_theme_font_size_override("normal_font_size", 15)
	panel.add_child(_text)
	_fill()


func _fill() -> void:
	var files := ChatLog.saved()
	if ChatLog.live != null:
		_add_button("This match", func() -> void: _show(ChatLog.live.text(1) + "\n(The other team's radio shows once the match is over.)"))
	for file in files:
		_add_button(file.trim_suffix(".txt").replace("_", "   "), func() -> void: _show(ChatLog.read(file)))
	if ChatLog.live != null:
		_show(ChatLog.live.text(1) + "\n(The other team's radio shows once the match is over.)")
	elif not files.is_empty():
		_show(ChatLog.read(files[0]))
	else:
		_show("No matches with computer pilots yet. Play one (2v2 or 3v3) and what they said shows up here.")


func _add_button(text: String, action: Callable) -> void:
	var button := UiKit.outline_button(text, action)
	_list.add_child(button)


func _show(text: String) -> void:
	_shown = text
	_text.text = text
	_text.scroll_to_line(0)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
