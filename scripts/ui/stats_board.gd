class_name StatsBoard
extends CanvasLayer
## The stats of every pilot on the server, from the pause menu's Pilot stats: a ranked table
## (StatsTable) of what each pilot's game sent on joining, plus this session's play. It updates as
## the match goes on. Esc or Close goes back to the pause menu (MatchScene handles the Esc).

var session: NetSession
var table: StatsTable
var _panel: Control
var _title: Label


func _ready() -> void:
	layer = 21
	_panel = ColorRect.new()
	(_panel as ColorRect).color = Color(0.0, 0.0, 0.0, 0.8)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.visible = false
	add_child(_panel)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(center)
	var frame := UiKit.panel(UiKit.BG, UiKit.BORDER, 26)
	frame.custom_minimum_size = Vector2(1080, 0)
	center.add_child(frame)
	var box := UiKit.vbox(frame, 14)
	var top := UiKit.hbox(box, 12)
	var titles := UiKit.vbox(top, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.mono("Pilot stats"))
	_title = UiKit.heading("Pilots here", UiKit.PANEL_TITLE_SIZE)
	titles.add_child(_title)
	titles.add_child(UiKit.label("Each pilot's own stats, from all their matches. Kept on their PCs, not by the server.", UiKit.SMALL_SIZE, UiKit.DIM))
	var close_button := UiKit.outline_button("Close", close)
	close_button.custom_minimum_size = Vector2(120, 0)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(close_button)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	box.add_child(scroll)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", 16)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inset)
	table = StatsTable.new()
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.empty_text = "No pilots here yet."
	inset.add_child(table)


func is_open() -> bool:
	return _panel.visible


func open() -> void:
	_panel.visible = true
	refresh()
	if session != null and not session.match_changed.is_connected(refresh):
		session.match_changed.connect(refresh)


func close() -> void:
	_panel.visible = false


## The rows for the table: every pilot here with their stats, and which row is yours.
static func rows_from(pilot_stats: Array) -> Array:
	var rows := []
	for entry: Variant in pilot_stats:
		if entry is Array and (entry as Array).size() >= 3:
			var row := StatsStore.clean_record(entry[2])
			row["name"] = str(entry[1]).left(24)
			row["id"] = str(entry[0])
			rows.append(row)
	return rows


func refresh() -> void:
	if not is_open() or session == null:
		return
	var name := session.server_name if session.server_name != "" else "this server"
	_title.text = "Pilots on %s" % name
	table.show_rows(rows_from(session.pilot_stats), str(session.my_id))
