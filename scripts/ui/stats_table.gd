class_name StatsTable
extends VBoxContainer
## A ranked table of pilots' stats: "Rank by" choices along the top, then one row per pilot with
## K/D, accuracy, kills, deaths, win rate and games in 1v1, 2v2, 3v3 and other formats. Every column
## header ranks by its column too. Your row is picked out.
##
## Rows are StatsStore records with a "name" and an "id" (the id `mine` names is yours).

const RANK_BY: Array[String] = ["kd", "accuracy", "kills", "win_rate", "games"]
## [id, title, width]
const COLUMNS := [
	["kd", "K/D", 66], ["accuracy", "Accuracy", 86], ["kills", "Kills", 62], ["deaths", "Deaths", 66],
	["win_rate", "Win rate", 80], ["1v1", "1v1", 50], ["2v2", "2v2", 50], ["3v3", "3v3", 50],
	["other", "Other", 58], ["games", "Games", 62],
]
const TITLES := {"kd": "K/D", "accuracy": "Accuracy", "kills": "Kills", "deaths": "Deaths", "win_rate": "Win rate", "games": "Games", "1v1": "1v1 games", "2v2": "2v2 games", "3v3": "3v3 games", "other": "Other games"}

var column: String = "kd"
var rows: Array = []
var mine: String = ""
var empty_text: String = "No pilots to show."

var _chips: HBoxContainer
var _grid: GridContainer


func _init() -> void:
	add_theme_constant_override("separation", 12)
	_chips = HBoxContainer.new()
	_chips.add_theme_constant_override("separation", 8)
	add_child(_chips)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS.size() + 2
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 8)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_grid)


func show_rows(new_rows: Array, my_id: String) -> void:
	rows = new_rows
	mine = my_id
	render()


func rank_by(id: String) -> void:
	column = id
	render()


func ranked() -> Array:
	return StatsStore.ranked(rows, column)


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
	for child in _chips.get_children():
		child.queue_free()
	_chips.add_child(UiKit.mono("Rank by", UiKit.DIM, UiKit.CAPTION_SIZE))
	for id in RANK_BY:
		var chip := UiKit.outline_button(str(TITLES[id]), rank_by.bind(id))
		chip.custom_minimum_size = Vector2(104, 34)
		if id == column:
			var on := UiKit.box(UiKit.LIME_SOFT, UiKit.LIME, 0, 4)
			on.content_margin_left = 16
			on.content_margin_right = 16
			chip.add_theme_stylebox_override("normal", on)
			chip.add_theme_color_override("font_color", UiKit.LIME)
		_chips.add_child(chip)
	for child in _grid.get_children():
		child.queue_free()
	_cell("#", 34, UiKit.DIM, true)
	_cell("PILOT", 0, UiKit.DIM, true, true)
	for col in COLUMNS:
		var header := UiKit.link_button(str(col[1]).to_upper(), UiKit.LIME if col[0] == column else UiKit.DIM, rank_by.bind(str(col[0])), true)
		header.custom_minimum_size = Vector2(int(col[2]), 0)
		header.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		header.tooltip_text = "Rank by %s" % TITLES.get(col[0], col[1])
		_grid.add_child(header)
	if rows.is_empty():
		_cell("", 34)
		_cell(empty_text, 0, UiKit.DIM, false, true)
		for col in COLUMNS:
			_cell("", int(col[2]))
		return
	var told := false
	var any_ranked := false
	for entry in ranked():
		var rank: int = entry[0]
		var row: Dictionary = entry[1]
		any_ranked = any_ranked or rank > 0
		if rank == 0 and not told and any_ranked:
			told = true
			_cell("", 34)
			_cell("NOT RANKED BY %s YET: NEEDS %s" % [str(TITLES[column]).to_upper(), ("%d GAMES AND %d SHOTS" % [StatsStore.MIN_GAMES, StatsStore.MIN_SHOTS]) if column == "accuracy" else "%d GAMES" % StatsStore.MIN_GAMES], 0, UiKit.DIM, true, true)
			for col in COLUMNS:
				_cell("", int(col[2]))
		var is_me := mine != "" and str(row.get("id", "")) == mine
		var color := UiKit.LIME if is_me else (UiKit.TEXT if rank > 0 else UiKit.DIM)
		_cell(str(rank) if rank > 0 else "-", 34, color, true)
		_cell(str(row.get("name", "Pilot")) + ("  (you)" if is_me else ""), 0, color, false, true)
		for col in COLUMNS:
			_cell(shown(row, str(col[0])), int(col[2]), UiKit.LIME if (col[0] == column or is_me) else color, true)


func _cell(text: String, width: int, color: Color = UiKit.TEXT, mono: bool = false, expand: bool = false) -> Label:
	var label := UiKit.mono(text, color, UiKit.BODY_SIZE) if mono else UiKit.label(text, UiKit.BODY_SIZE, color)
	label.custom_minimum_size = Vector2(width, 0)
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.clip_text = true
	else:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_grid.add_child(label)
	return label


## The text of every cell, for tests.
func cell_texts() -> Array:
	return _grid.get_children().map(func(node: Node) -> String: return node.text if (node is Label or node is Button) else "")
