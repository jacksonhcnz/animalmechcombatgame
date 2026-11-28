class_name StatsMenu
extends Control
## The player stats screen: pilots ranked by K/D, accuracy, kills, win rate or games, with their
## games in 1v1, 2v2 and 3v3. It shows the stats this PC keeps (offline practice and matches it
## hosts), or a dedicated server's, fetched from the server's web page (/api/stats, see WebAdmin).
## Your own row is picked out, and your numbers are shown on their own above the table.

const DEFAULT_WEB_PORT := 7878
## The ranking choices along the top; every column header also ranks by its column.
const RANK_BY: Array[String] = ["kd", "accuracy", "kills", "win_rate", "games"]
## The table's columns: [id, title, width].
const COLUMNS := [
	["kd", "K/D", 70], ["accuracy", "Accuracy", 90], ["kills", "Kills", 70], ["deaths", "Deaths", 70],
	["win_rate", "Win rate", 84], ["1v1", "1v1", 56], ["2v2", "2v2", 56], ["3v3", "3v3", 56],
	["other", "Other", 60], ["games", "Games", 66],
]
const TITLES := {"kd": "K/D", "accuracy": "Accuracy", "kills": "Kills", "deaths": "Deaths", "win_rate": "Win rate", "games": "Games", "1v1": "1v1 games", "2v2": "2v2 games", "3v3": "3v3 games", "other": "Other games", "wins": "Wins"}
## Rows shown at most (your own row is always shown).
const SHOW_ROWS := 100

## Where the stats come from: "local" (this PC) or "server".
var source: String = "local"
var column: String = "kd"
## The pilots shown: StatsStore.page() rows, local or fetched.
var rows: Array = []
var min_games: int = StatsStore.MIN_GAMES
var min_shots: int = StatsStore.MIN_SHOTS
var server_label: String = ""

var _source_pick: OptionButton
var _host_edit: LineEdit
var _port_edit: LineEdit
var _load_button: Button
var _note: Label
var _you: HBoxContainer
var _chips: HBoxContainer
var _table: GridContainer
var _http: HTTPRequest


func _ready() -> void:
	Settings.apply_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	show_local()


func _build() -> void:
	var page := UiKit.page(self)
	UiKit.header(page)
	page.add_child(UiKit.mono("Operations / Player stats"))
	var title_row := UiKit.hbox(page, 12)
	var titles := UiKit.vbox(title_row, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.heading("Player stats", 44))
	titles.add_child(UiKit.label("Pilots ranked by kills, deaths, accuracy and wins, with their 1v1, 2v2 and 3v3 games.", 15, UiKit.DIM))
	var back := UiKit.outline_button("Back", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	back.custom_minimum_size = Vector2(130, 0)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(back)

	# Where from: this PC, or a server's web page.
	var from := UiKit.hbox(page, 10)
	from.add_child(UiKit.mono("Stats from", UiKit.DIM, 11))
	_source_pick = OptionButton.new()
	UiKit.style_input(_source_pick)
	_source_pick.custom_minimum_size = Vector2(190, 38)
	_source_pick.add_item("This PC")
	_source_pick.add_item("A server")
	_source_pick.item_selected.connect(func(i: int) -> void:
		if i == 0:
			show_local()
		else:
			source = "server"
			_refresh_controls())
	from.add_child(_source_pick)
	_host_edit = LineEdit.new()
	UiKit.style_input(_host_edit)
	_host_edit.placeholder_text = "Server address"
	_host_edit.custom_minimum_size = Vector2(240, 38)
	_host_edit.text = _last_host()
	_host_edit.text_submitted.connect(func(_t: String) -> void: fetch())
	from.add_child(_host_edit)
	_port_edit = LineEdit.new()
	UiKit.style_input(_port_edit)
	_port_edit.placeholder_text = "Web port"
	_port_edit.tooltip_text = "The server's web page port (WEB_PORT in server.cfg, %d unless changed)" % DEFAULT_WEB_PORT
	_port_edit.custom_minimum_size = Vector2(96, 38)
	_port_edit.text = str(DEFAULT_WEB_PORT)
	_port_edit.text_submitted.connect(func(_t: String) -> void: fetch())
	from.add_child(_port_edit)
	_load_button = UiKit.primary_button("LOAD", fetch)
	_load_button.custom_minimum_size = Vector2(110, 38)
	from.add_child(_load_button)
	_note = UiKit.label("", 13, UiKit.DIM)
	_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	from.add_child(_note)

	_you = UiKit.hbox(page, 10)

	_chips = UiKit.hbox(page, 8)

	var table_panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 14)
	table_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(table_panel)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 360)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	table_panel.add_child(scroll)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", 18)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inset)
	_table = GridContainer.new()
	_table.columns = COLUMNS.size() + 2
	_table.add_theme_constant_override("h_separation", 6)
	_table.add_theme_constant_override("v_separation", 8)
	_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_child(_table)

	_http = HTTPRequest.new()
	_http.timeout = 8.0
	_http.request_completed.connect(_on_fetched)
	add_child(_http)


func _last_host() -> String:
	GameSettings.load_settings()
	var last := GameSettings.last_join.strip_edges()
	if last.begins_with("["):
		return last.get_slice("]", 0).trim_prefix("[")
	return last.get_slice(":", 0) if last.count(":") == 1 else last


func _refresh_controls() -> void:
	var remote := source == "server"
	_source_pick.select(1 if remote else 0)
	_host_edit.visible = remote
	_port_edit.visible = remote
	_load_button.visible = remote
	if remote and rows.is_empty():
		_note.text = "Type the server's address and press Load."


## Shows the stats this PC keeps.
func show_local() -> void:
	source = "local"
	server_label = "This PC"
	rows = StatsStore.shared().page()
	min_games = StatsStore.MIN_GAMES
	min_shots = StatsStore.MIN_SHOTS
	_note.text = "Your offline practice and the matches you host. A server keeps its own stats: pick A server to see them."
	_refresh_controls()
	render()


## Fetches a server's stats from its web page.
func fetch() -> void:
	var host := _host_edit.text.strip_edges()
	if host == "":
		_note.text = "Type the server's address first."
		return
	var port := int(_port_edit.text) if _port_edit.text.strip_edges().is_valid_int() else DEFAULT_WEB_PORT
	var shown_host := "[%s]" % host if host.contains(":") else host
	_http.cancel_request()
	var error := _http.request("http://%s:%d/api/stats" % [shown_host, port])
	_note.text = "Loading from %s..." % host if error == OK else "Could not ask %s." % host
	server_label = host


func _on_fetched(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_note.text = "Could not reach the stats on %s. Check the address and that its web page is on (WEB_PORT in server.cfg)." % server_label
		return
	if not show_reply(JSON.parse_string(body.get_string_from_utf8())):
		_note.text = "%s didn't send player stats (is it an older server?)." % server_label


## Shows a server's /api/stats reply. Returns false if it isn't one.
func show_reply(reply: Variant) -> bool:
	if not (reply is Dictionary and reply.get("players") is Array):
		return false
	rows = []
	for row: Variant in reply["players"]:
		if row is Dictionary:
			rows.append(_clean(row))
	min_games = int(reply.get("min_games", StatsStore.MIN_GAMES))
	min_shots = int(reply.get("min_shots", StatsStore.MIN_SHOTS))
	if str(reply.get("server", "")) != "":
		server_label = str(reply["server"])
	source = "server"
	_note.text = "%s: %d pilot%s." % [server_label, rows.size(), "" if rows.size() == 1 else "s"]
	_refresh_controls()
	render()
	return true


## A row from a server, with every field the right type (a server is not trusted to send them so).
static func _clean(row: Dictionary) -> Dictionary:
	var clean := {"name": str(row.get("name", "Pilot")).left(24), "id": str(row.get("id", "")).left(16)}
	for counter in ["kills", "deaths", "shots", "hits"]:
		clean[counter] = maxi(0, int(row.get(counter, 0)))
	for table in ["games", "wins"]:
		var counts := {}
		var raw: Variant = row.get(table, {})
		if raw is Dictionary:
			for format in raw:
				counts[str(format).left(8)] = maxi(0, int(raw[format]))
		clean[table] = counts
	return clean


func my_id() -> String:
	return PlayerKey.my_hash().left(12)


func rank_by(id: String) -> void:
	column = id
	render()


## The rows ranked by the current column: [[rank or 0 for unranked, row], ...], with the minimum
## games and shots the source uses.
func ranked() -> Array:
	return StatsStore.ranked(rows, column, min_games, min_shots)


static func shown(row: Dictionary, id: String) -> String:
	match id:
		"kd":
			return "%.2f" % StatsStore.kd(row)
		"accuracy":
			return "%.1f%%" % (StatsStore.accuracy(row) * 100.0) if int(row.get("shots", 0)) > 0 else "-"
		"win_rate":
			return "%d%%" % roundi(StatsStore.win_rate(row) * 100.0) if StatsStore.total_games(row) > 0 else "-"
	return str(int(StatsStore.value(row, id)))


func render() -> void:
	_render_you()
	_render_chips()
	for child in _table.get_children():
		child.queue_free()
	_cell("#", 40, UiKit.DIM, true)
	_cell("PILOT", 0, UiKit.DIM, true, true)
	for col in COLUMNS:
		var header := UiKit.link_button(str(col[1]).to_upper(), UiKit.LIME if col[0] == column else UiKit.DIM, rank_by.bind(str(col[0])), true)
		header.custom_minimum_size = Vector2(int(col[2]), 0)
		header.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		header.tooltip_text = "Rank by %s" % TITLES.get(col[0], col[1])
		_table.add_child(header)
	if rows.is_empty():
		_cell("", 40)
		_cell("No stats yet. They count when a match finishes." if source == "local" else "No stats on this server yet.", 0, UiKit.DIM, false, true)
		for col in COLUMNS:
			_cell("", int(col[2]))
		return
	var list := ranked()
	var me := my_id()
	var shown_count := 0
	var told_unranked := false
	for entry in list:
		var rank: int = entry[0]
		var row: Dictionary = entry[1]
		var mine := str(row.get("id", "")) == me
		if shown_count >= SHOW_ROWS and not mine:
			continue
		if rank == 0 and not told_unranked and shown_count > 0:
			told_unranked = true
			_cell("", 40)
			_cell("NOT RANKED BY %s YET: NEEDS %s" % [str(TITLES[column]).to_upper(), ("%d GAMES AND %d SHOTS" % [min_games, min_shots]) if column == "accuracy" else "%d GAMES" % min_games], 0, UiKit.DIM, true, true)
			for col in COLUMNS:
				_cell("", int(col[2]))
		shown_count += 1
		var color := UiKit.LIME if mine else (UiKit.TEXT if rank > 0 else UiKit.DIM)
		_cell(str(rank) if rank > 0 else "-", 40, color, true)
		_cell(str(row.get("name", "Pilot")) + ("  (you)" if mine else ""), 0, color, false, true)
		for col in COLUMNS:
			_cell(shown(row, str(col[0])), int(col[2]), UiKit.LIME if (col[0] == column or mine) else color, true)


func _cell(text: String, width: int, color: Color = UiKit.TEXT, mono: bool = false, expand: bool = false) -> Label:
	var label := UiKit.mono(text, color, 13) if mono else UiKit.label(text, 14, color)
	label.custom_minimum_size = Vector2(width, 0)
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.clip_text = true
	else:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_table.add_child(label)
	return label


## Your numbers on their own, with your place by the current ranking.
func _render_you() -> void:
	for child in _you.get_children():
		child.queue_free()
	var me := my_id()
	var mine := {}
	var place := 0
	for entry in ranked():
		if str(entry[1].get("id", "")) == me:
			mine = entry[1]
			place = entry[0]
	if mine.is_empty():
		_you.add_child(UiKit.label("You have no stats %s yet." % ("on this PC" if source == "local" else "on %s" % server_label), 14, UiKit.DIM))
		return
	_stat_card("Your rank", ("#%d" % place) if place > 0 else "-", "by " + str(TITLES[column]))
	_stat_card("K/D", shown(mine, "kd"), "%d kills, %d deaths" % [int(mine["kills"]), int(mine["deaths"])])
	_stat_card("Accuracy", shown(mine, "accuracy"), "%d of %d shots" % [int(mine["hits"]), int(mine["shots"])])
	_stat_card("Win rate", shown(mine, "win_rate"), "%d wins" % StatsStore.total_wins(mine))
	for format in StatsStore.FORMATS:
		var wins_here := int(mine.get("wins", {}).get(format, 0))
		_stat_card(format, str(StatsStore.games_in(mine, format)), "games, %d won" % wins_here)


func _stat_card(title: String, big: String, small: String) -> void:
	var card := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 12)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_you.add_child(card)
	var inner := UiKit.vbox(card, 2)
	inner.add_child(UiKit.mono(title.to_upper(), UiKit.DIM, 10))
	inner.add_child(UiKit.heading(big, 26))
	inner.add_child(UiKit.label(small, 12, UiKit.DIM))


func _render_chips() -> void:
	for child in _chips.get_children():
		child.queue_free()
	_chips.add_child(UiKit.mono("Rank by", UiKit.DIM, 11))
	for id in RANK_BY:
		var chip := UiKit.outline_button(str(TITLES[id]), rank_by.bind(id))
		chip.custom_minimum_size = Vector2(110, 34)
		if id == column:
			chip.add_theme_color_override("font_color", UiKit.LIME)
			var on := UiKit.box(UiKit.LIME_SOFT, UiKit.LIME, 0, 4)
			on.content_margin_left = 16
			on.content_margin_right = 16
			chip.add_theme_stylebox_override("normal", on)
		_chips.add_child(chip)
