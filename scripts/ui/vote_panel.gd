class_name VotePanel
extends CanvasLayer
## At the end of a match with "vote" rotation: the maps on offer, with how many votes each has.
## Click one (or press 1, 2 or 3) to vote; a vote can be changed until the result screen ends.
## The map with the most votes is played next (a tie goes to the first).

var session: NetSession
var voted: String = ""
var _root: Control
var _row: HBoxContainer
var _shown: Array = []
var _counts_shown: Array = []


func _ready() -> void:
	layer = 16
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.visible = false
	add_child(_root)
	var anchor := CenterContainer.new()
	anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	anchor.offset_top = 40.0
	anchor.offset_bottom = 220.0
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(anchor)
	var panel := UiKit.panel(Color(UiKit.PANEL, 0.94), UiKit.BORDER, 16)
	anchor.add_child(panel)
	var box := UiKit.vbox(panel, 10)
	box.add_child(UiKit.mono("Vote for the next map", UiKit.LIME, UiKit.CAPTION_SIZE))
	_row = UiKit.hbox(box, 10)


func is_open() -> bool:
	return _root != null and _root.visible


func _process(_delta: float) -> void:
	if session == null:
		return
	var wanted := session.phase == NetSession.Phase.FINISHED and not session.vote_options.is_empty()
	if wanted != is_open():
		_root.visible = wanted
		if wanted:
			voted = ""
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if wanted and (session.vote_options != _shown or session.vote_counts != _counts_shown):
		_build()


func _build() -> void:
	_shown = session.vote_options.duplicate()
	_counts_shown = session.vote_counts.duplicate()
	for child in _row.get_children():
		child.queue_free()
	for i in _shown.size():
		var id := str(_shown[i])
		var count := _counts_shown.count(id)
		var text := "%d   %s\n%d vote%s" % [i + 1, HostSettings.map_name(id), count, "" if count == 1 else "s"]
		var button := UiKit.primary_button(text, cast.bind(id)) if id == voted else UiKit.outline_button(text, cast.bind(id))
		button.custom_minimum_size = Vector2(200, 64)
		_row.add_child(button)


func cast(map_id: String) -> void:
	voted = map_id
	session.vote(map_id)
	_build()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open() or not (event is InputEventKey and event.pressed and not event.echo):
		return
	var index := [KEY_1, KEY_2, KEY_3].find(event.keycode)
	if index >= 0 and index < _shown.size():
		cast(str(_shown[index]))
		get_viewport().set_input_as_handled()
