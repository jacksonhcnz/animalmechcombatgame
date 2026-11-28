class_name StatsMenu
extends Control
## Your player stats (StatsStore, kept on this PC): K/D, accuracy, kills, deaths and win rate, and
## your games and wins in 1v1, 2v2 and 3v3. In a match, the pause menu's Pilot stats compares you
## with everyone on the same server.

var _cards: HBoxContainer
var _formats: GridContainer
var _reset: Button
var _reset_armed: bool = false


func _ready() -> void:
	Settings.apply_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	render()


func _build() -> void:
	var page := UiKit.page(self)
	UiKit.header(page)
	page.add_child(UiKit.mono("Operations / Player stats"))
	var title_row := UiKit.hbox(page, 12)
	var titles := UiKit.vbox(title_row, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.heading("Your stats", 44))
	titles.add_child(UiKit.label("Kept on this PC from every match you play: online, hosted and offline practice.", 15, UiKit.DIM))
	var back := UiKit.outline_button("Back", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	back.custom_minimum_size = Vector2(130, 0)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(back)

	_cards = UiKit.hbox(page, 10)

	var lower := UiKit.hbox(page, 16)
	var by_format := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	by_format.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower.add_child(by_format)
	var format_box := UiKit.vbox(by_format, 12)
	format_box.add_child(UiKit.mono("Games by format", UiKit.DIM, 11))
	_formats = GridContainer.new()
	_formats.columns = 4
	_formats.add_theme_constant_override("h_separation", 28)
	_formats.add_theme_constant_override("v_separation", 10)
	format_box.add_child(_formats)

	var about := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	about.custom_minimum_size = Vector2(420, 0)
	lower.add_child(about)
	var about_box := UiKit.vbox(about, 8)
	about_box.add_child(UiKit.mono("Sharing", UiKit.DIM, 11))
	var text := UiKit.label("Your stats stay on this PC. When you join a server they go with you, so everyone playing there can compare: in a match, open the pause menu (Esc) and pick Pilot stats. Servers don't keep them.\n\nAccuracy counts each trigger pull of a ranged weapon as one shot, and a shot that hurts an enemy as one hit. A game counts when you're still there at the end of the match; Other is free-for-all and uneven teams.", 13, UiKit.DIM)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about_box.add_child(text)
	_reset = UiKit.link_button("Reset my stats", UiKit.DIM, _press_reset, true)
	_reset.alignment = HORIZONTAL_ALIGNMENT_LEFT
	about_box.add_child(_reset)


func render() -> void:
	var me := StatsStore.mine()
	for child in _cards.get_children():
		child.queue_free()
	_card("K/D", StatsTable.shown(me, "kd"), "%d kills, %d deaths" % [int(me["kills"]), int(me["deaths"])])
	_card("Accuracy", StatsTable.shown(me, "accuracy"), "%d of %d shots hit" % [int(me["hits"]), int(me["shots"])])
	_card("Win rate", StatsTable.shown(me, "win_rate"), "%d won of %d" % [StatsStore.total_wins(me), StatsStore.total_games(me)])
	_card("Games", str(StatsStore.total_games(me)), "played to the end")
	for child in _formats.get_children():
		child.queue_free()
	for title in ["FORMAT", "GAMES", "WON", "WIN RATE"]:
		_formats.add_child(UiKit.mono(title, UiKit.DIM, 11))
	for format in StatsStore.FORMATS + ["other"]:
		var games := StatsStore.games_in(me, format)
		var wins := StatsStore.games_in(me, format, "wins")
		_formats.add_child(UiKit.label(format if format != "other" else "Other", 16))
		_formats.add_child(UiKit.mono(str(games), UiKit.TEXT, 15))
		_formats.add_child(UiKit.mono(str(wins), UiKit.TEXT, 15))
		_formats.add_child(UiKit.mono("%d%%" % roundi(100.0 * wins / games) if games > 0 else "-", UiKit.LIME if games > 0 else UiKit.DIM, 15))


func _card(title: String, big: String, small: String) -> void:
	var card := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 16)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_child(card)
	var inner := UiKit.vbox(card, 2)
	inner.add_child(UiKit.mono(title.to_upper(), UiKit.DIM, 10))
	inner.add_child(UiKit.heading(big, 34))
	inner.add_child(UiKit.label(small, 13, UiKit.DIM))


## Asks once ("press again to reset"), then clears your stats.
func _press_reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		_reset.text = "Press again to reset your stats to zero"
		_reset.add_theme_color_override("font_color", Color("ff6b6b"))
		return
	StatsStore.wipe()
	_reset_armed = false
	_reset.text = "Stats reset"
	_reset.add_theme_color_override("font_color", UiKit.DIM)
	render()
