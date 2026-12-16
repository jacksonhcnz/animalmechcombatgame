class_name PilotsView
extends CanvasLayer
## Story mode's Pilots screen, over the garage: everyone in your league, team by team, with how they
## fight, their traits, their form and their record, and the league's news down the side.

const TRAIT_WIDTH := 68.0


static func open(parent: Node) -> PilotsView:
	var view := PilotsView.new()
	parent.add_child(view)
	return view


func _ready() -> void:
	name = "PilotsView"
	layer = 30
	var back := ColorRect.new()
	back.color = UiKit.BG
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	back.add_child(margin)
	var page := UiKit.vbox(margin, 12)
	var top := UiKit.hbox(page, 12)
	var titles := UiKit.vbox(top, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.mono(str(Career.league()["name"])))
	titles.add_child(UiKit.heading("Pilots", UiKit.TITLE_SIZE))
	var close := UiKit.outline_button("Close", queue_free)
	close.name = "ClosePilots"
	close.custom_minimum_size = Vector2(140, UiKit.CONTROL_HEIGHT)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(close)
	var columns := UiKit.hbox(page, 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var teams := _scroll(columns)
	teams.get_parent_control().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mates: Array = []
	for mate: Dictionary in Career.teammates():
		mates.append(str(mate["name"]))
	_team(teams, Career.my_team(), mates, true)
	for row: Dictionary in Career.standings():
		if str(row["team"]) != Career.my_team_id():
			_team(teams, Career.team(str(row["team"])), CareerPilots.lineup(str(row["team"])), false)
	var side := _scroll(columns)
	side.get_parent_control().custom_minimum_size = Vector2(230, 0)
	side.add_child(UiKit.mono("News", UiKit.DIM, UiKit.CAPTION_SIZE))
	var any := false
	for item: Dictionary in Career.current().get("pilot_news", []):
		any = true
		_text(side, "Season %d: %s" % [int(item.get("season", 1)), CareerPilots.news_text(item)], 13)
	if not any:
		_text(side, "Nothing yet. When a team keeps losing, its manager may drop the pilot who's costing them games.", 13)
	UiKit.rule(side)
	side.add_child(UiKit.mono("Free agents", UiKit.DIM, UiKit.CAPTION_SIZE))
	_text(side, ", ".join(Career.current().get("free_agents", [])), 13)


func _scroll(parent: Control) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	parent.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)
	return box


func _text(parent: Control, text: String, size: int) -> void:
	var label := UiKit.label(text, size, UiKit.DIM)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)


func _team(parent: Control, team: Dictionary, names: Array, mine: bool) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.LIME if mine else UiKit.BORDER, 14)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 6)
	var head := UiKit.hbox(box, 12)
	var title := UiKit.label(str(team.get("name", "")), UiKit.SUBHEADING_SIZE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var manager := CareerPilots.manager_word(str(team.get("id", "")))
	if manager != "" and (not Career.is_independent() or not mine):
		head.add_child(UiKit.mono("Manager: %s" % manager, UiKit.DIM, UiKit.CAPTION_SIZE))
	for name: Variant in names:
		_pilot(box, str(name))


func _pilot(parent: Control, who: String) -> void:
	var r := CareerPilots.record(who)
	UiKit.rule(parent)
	var row := UiKit.hbox(parent, 10)
	row.name = "Pilot_%s" % who.validate_node_name()
	var left := UiKit.vbox(row, 2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.custom_minimum_size = Vector2(150, 0)
	left.add_child(UiKit.label("%s  %d" % [who, CareerPilots.rating(who)], UiKit.BODY_SIZE))
	var form := float(r["form"])
	var line := UiKit.label("%s, %s  /  %d - %d  /  %d kills, %d deaths" % [CareerPilots.style_name(who), CareerPilots.form_word(form), int(r["w"]), int(r["l"]), int(r["kills"]), int(r["deaths"])], UiKit.SMALL_SIZE, UiKit.DIM)
	line.tooltip_text = str(PilotMind.style_info(str(r["style"])).get("text", ""))
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.mouse_filter = Control.MOUSE_FILTER_PASS
	left.add_child(line)
	for entry: Dictionary in GameData.ai_table()["traits"]["list"]:
		var cell := UiKit.vbox(row, 3)
		cell.custom_minimum_size = Vector2(TRAIT_WIDTH, 0)
		cell.tooltip_text = str(entry["text"])
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		cell.add_child(UiKit.label("%s %d" % [str(entry["name"]).replace("Combat smarts", "Smarts"), roundi(float(r["traits"][entry["id"]]))], UiKit.CAPTION_SIZE, UiKit.DIM))
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.value = float(r["traits"][entry["id"]])
		bar.custom_minimum_size = Vector2(TRAIT_WIDTH, 5)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := StyleBoxFlat.new()
		fill.bg_color = UiKit.LIME
		bar.add_theme_stylebox_override("fill", fill)
		var empty := StyleBoxFlat.new()
		empty.bg_color = UiKit.BORDER
		bar.add_theme_stylebox_override("background", empty)
		cell.add_child(bar)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
