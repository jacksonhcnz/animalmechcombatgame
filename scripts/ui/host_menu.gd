class_name HostMenu
extends Control
## The host screen: every setting for a hosted match (HostSettings), the map rotation, and named
## presets. Start hosting saves the settings as the last used, so they come back next time.

## What's being edited (HostSettings.clean shape).
var settings: Dictionary = {}

var _rows: VBoxContainer
var _maps_box: VBoxContainer
var _preset_pick: OptionButton
var _preset_name: LineEdit
var _note: Label


func _ready() -> void:
	Settings.apply_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameSettings.load_settings()
	settings = HostSettings.last()
	_build()
	render()


## What players outside your home network need, shown when you hover over Start hosting.
const FIREWALL_TIP := "For players outside your home network, open these ports on your firewall and router (port forwarding):\n  UDP %d: players on the desktop game\n  TCP %d: players in a web browser\nOn your own network, Scan also uses UDP %d.\nWindows may ask to let the game through its firewall the first time: say yes." % [NetProtocol.DEFAULT_PORT, NetProtocol.DEFAULT_PORT, NetProtocol.DISCOVERY_PORT]


func _build() -> void:
	var page := UiKit.page(self, UiKit.WIDE_SIDE)
	var back := UiKit.primary_button("Main menu", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	back.name = "MainMenu"
	back.custom_minimum_size = Vector2(140, UiKit.CONTROL_HEIGHT)
	var start := UiKit.primary_button("Start hosting", start_hosting)
	start.name = "StartHosting"
	start.tooltip_text = FIREWALL_TIP
	UiKit.header(page, [start, back])
	UiKit.page_title(page, "Operations / Host a match", "Host a match", "Others join from Join by address or Scan on their main menu. You fly %s with your active loadout." % UiKit.mech_name(LaunchConfig.mech_id), true)

	# Presets.
	var presets := UiKit.hbox(page, 10)
	presets.add_child(UiKit.mono("Preset", UiKit.DIM, UiKit.CAPTION_SIZE))
	_preset_pick = OptionButton.new()
	UiKit.style_input(_preset_pick)
	_preset_pick.custom_minimum_size = Vector2(230, UiKit.CONTROL_HEIGHT)
	_preset_pick.item_selected.connect(_load_preset)
	presets.add_child(_preset_pick)
	var delete := UiKit.link_button("Delete", UiKit.DIM, _delete_preset, true)
	presets.add_child(delete)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(24, 0)
	presets.add_child(gap)
	_preset_name = LineEdit.new()
	UiKit.style_input(_preset_name)
	_preset_name.placeholder_text = "Preset name"
	_preset_name.custom_minimum_size = Vector2(220, UiKit.CONTROL_HEIGHT)
	_preset_name.max_length = 32
	_preset_name.text_submitted.connect(func(_t: String) -> void: _save_preset())
	presets.add_child(_preset_name)
	var save := UiKit.outline_button("Save as preset", _save_preset)
	save.custom_minimum_size = Vector2(160, UiKit.CONTROL_HEIGHT)
	presets.add_child(save)
	_note = UiKit.label("", UiKit.SMALL_SIZE, UiKit.DIM)
	_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	presets.add_child(_note)

	var columns := UiKit.hbox(page, 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	columns.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	left.add_child(scroll)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", 14)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inset)
	_rows = UiKit.vbox(inset, 4)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	_maps_box = UiKit.vbox(right, 8)



func render() -> void:
	_render_presets()
	_render_rows()
	_render_maps()


func _render_presets() -> void:
	_preset_pick.clear()
	_preset_pick.add_item("Last used")
	for name in HostSettings.preset_names():
		_preset_pick.add_item(name)


func _render_rows() -> void:
	for child in _rows.get_children():
		child.queue_free()
	var teams: bool = settings["mode"] == "teams"
	var name_edit := LineEdit.new()
	UiKit.style_input(name_edit)
	name_edit.custom_minimum_size = Vector2(260, UiKit.CONTROL_HEIGHT)
	name_edit.max_length = 48
	name_edit.placeholder_text = HostSettings.server_name_for({}, LaunchConfig.player_name)
	name_edit.text = str(settings["server_name"])
	name_edit.text_changed.connect(func(t: String) -> void: settings["server_name"] = t.strip_edges())
	_row("Server name", "What others see when they scan for games.", name_edit)
	var password := LineEdit.new()
	UiKit.style_input(password)
	password.custom_minimum_size = Vector2(260, UiKit.CONTROL_HEIGHT)
	password.max_length = 32
	password.placeholder_text = "No password"
	password.secret = true
	password.text = str(settings["password"])
	password.text_changed.connect(func(t: String) -> void: settings["password"] = t.strip_edges())
	_row("Password", "Pilots type it to join. Leave empty for an open game.", password)
	var sizes := range(HostSettings.MIN_PLAYERS, NetProtocol.MAX_PLAYERS + 1)
	_row("Max players", "Including you and any computer pilots.", _pick("max_players", sizes.map(func(n: int) -> String: return str(n)), sizes))
	_row("Mode", "Teams play rounds, one life each by default. Free-for-all is a timed match, everyone for themselves.", _pick("mode", ["Teams", "Free-for-all"], HostSettings.MODES, true))
	var rule_names := HostSettings.RULES.map(func(id: String) -> String: return str(GameData.get_entry("rulesets", id).get("display_name", id.capitalize())))
	_row("Rules", "Hardcore: no HUD, cockpit only, tougher damage. Arcade: no part damage or ammo limits.", _pick("rules", rule_names, HostSettings.RULES))
	_row("Guns", "Loot: bring guns from your inventory, and find more after every match. Standard: everyone picks from the same guns.", _pick("guns", ["Loot", "Standard"], HostSettings.GUNS))
	if teams:
		_row("Rounds per map", "The match on each map is best of this many rounds.", _pick("best_of", HostSettings.BEST_OF.map(func(n: int) -> String: return "Best of %d" % n), HostSettings.BEST_OF))
	_row("Time per round" if teams else "Time per match", "How long a round lasts before it goes to the team ahead." if teams else "How long the match on each map lasts.", _pick("round_time", HostSettings.ROUND_TIMES.map(func(n: int) -> String: return "%d min" % (n / 60)), HostSettings.ROUND_TIMES))
	if teams:
		_row("Lives", "Respawn: the round goes to the team with more kills when time runs out.", _pick("lives", ["One per round", "Respawn"], HostSettings.LIVES))
		_row("Teams", "Auto-balance keeps them level. Players choose: pick a team between rounds.", _pick("teams", ["Auto-balance", "Players choose"], HostSettings.TEAMS))
	_row("Friendly fire", "Your shots hurt your own team.", _toggle("friendly_fire"))
	_row("Fill with bots", "Computer pilots take the empty seats and leave as people join.", _toggle("bots", true))
	if settings["bots"]:
		_row("Bot skill", "How well the computer pilots aim and react.", _pick("bot_level", ["Easy", "Normal", "Hard"], HostSettings.BOT_LEVELS))
	_row("Show on LAN", "Off: only people you give the address to can join.", _toggle("lan_visible"))
	_row("Idle kick", "Kicks a pilot who does nothing while their mech is in play. Never you.", _pick("idle_kick", HostSettings.IDLE_KICKS.map(func(n: int) -> String: return "Off" if n == 0 else "%d min" % (n / 60)), HostSettings.IDLE_KICKS))


func _row(title: String, desc: String, control: Control) -> void:
	UiKit.rule(_rows)
	var row := UiKit.hbox(_rows, 12)
	row.custom_minimum_size = Vector2(0, 52)
	var text := UiKit.vbox(row, 2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_child(UiKit.label(title, UiKit.BODY_SIZE))
	var help := UiKit.label(desc, UiKit.SMALL_SIZE, UiKit.DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(help)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)


func _pick(key: String, labels: Array, values: Array, rebuild: bool = false) -> OptionButton:
	var pick := OptionButton.new()
	UiKit.style_input(pick)
	pick.custom_minimum_size = Vector2(210, UiKit.CONTROL_HEIGHT)
	for i in labels.size():
		pick.add_item(str(labels[i]))
		pick.set_item_metadata(i, values[i])
	pick.select(maxi(0, values.find(settings[key])))
	pick.item_selected.connect(func(i: int) -> void:
		settings[key] = pick.get_item_metadata(i)
		if rebuild:
			_render_rows.call_deferred())
	return pick


func _toggle(key: String, rebuild: bool = false) -> UiKit.Toggle:
	var t := UiKit.Toggle.new(bool(settings[key]))
	t.toggled.connect(func(on: bool) -> void:
		settings[key] = on
		if rebuild:
			_render_rows.call_deferred())
	return t


# ---------------------------------------------------------------- map rotation

## The maps as listed: those in the rotation first, in order, then the rest.
func map_order() -> Array[String]:
	var chosen := HostSettings.rotation_maps(settings)
	var order: Array[String] = chosen.duplicate()
	for id in HostSettings.all_maps():
		if not order.has(id):
			order.append(id)
	return order


func _render_maps() -> void:
	for child in _maps_box.get_children():
		child.queue_free()
	_maps_box.add_child(UiKit.mono("Map rotation", UiKit.DIM, UiKit.CAPTION_SIZE))
	var order_row := UiKit.hbox(_maps_box, 10)
	var order_text := UiKit.label("Order", UiKit.BODY_SIZE)
	order_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order_row.add_child(order_text)
	var rotation := OptionButton.new()
	UiKit.style_input(rotation)
	rotation.custom_minimum_size = Vector2(210, UiKit.CONTROL_HEIGHT)
	for label in ["In order", "Shuffle", "Pilots vote"]:
		rotation.add_item(label)
	rotation.select(HostSettings.ROTATIONS.find(settings["rotation"]))
	rotation.item_selected.connect(func(i: int) -> void:
		settings["rotation"] = HostSettings.ROTATIONS[i]
		_render_maps.call_deferred())
	order_row.add_child(rotation)
	var help := {
		"in_order": "Played top to bottom, then round again. Use the arrows to change the order.",
		"shuffle": "Played in a random order, shuffled again each time round.",
		"vote": "At the end of each match, pilots vote between %d of the other maps." % HostSettings.VOTE_CHOICES,
	}
	var help_label := UiKit.label(str(help[settings["rotation"]]), UiKit.SMALL_SIZE, UiKit.DIM)
	help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_maps_box.add_child(help_label)
	UiKit.rule(_maps_box)
	var chosen := HostSettings.rotation_maps(settings)
	var order := map_order()
	for i in order.size():
		var id := order[i]
		var on := chosen.has(id)
		var row := UiKit.hbox(_maps_box, 8)
		var tick := UiKit.Toggle.new(on)
		tick.toggled.connect(func(want: bool) -> void: set_map(id, want))
		row.add_child(tick)
		var name := UiKit.label(HostSettings.map_name(id) + ("  (yours)" if MapStore.is_custom(id) else ""), UiKit.BODY_SIZE, UiKit.TEXT if on else UiKit.DIM)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		if on and settings["rotation"] == "in_order":
			var at := chosen.find(id)
			var up := UiKit.link_button("▲", UiKit.LIME if at > 0 else UiKit.DIM, move_map.bind(id, -1), true)
			up.disabled = at == 0
			row.add_child(up)
			var down := UiKit.link_button("▼", UiKit.LIME if at < chosen.size() - 1 else UiKit.DIM, move_map.bind(id, 1), true)
			down.disabled = at == chosen.size() - 1
			row.add_child(down)
	_maps_box.add_child(UiKit.label("%d map%s in rotation." % [chosen.size(), "" if chosen.size() == 1 else "s"], UiKit.SMALL_SIZE, UiKit.DIM))


## Puts a map in the rotation (at the end) or takes it out (at least one map stays in).
func set_map(id: String, on: bool) -> void:
	var chosen := HostSettings.rotation_maps(settings)
	if on and not chosen.has(id):
		chosen.append(id)
	elif not on and chosen.has(id):
		if chosen.size() <= 1:
			_note.text = "Keep at least one map in the rotation."
			_render_maps.call_deferred()
			return
		chosen.erase(id)
	_store_maps(chosen)
	_render_maps.call_deferred()


## Moves a map up (-1) or down (1) the rotation.
func move_map(id: String, step: int) -> void:
	var chosen := HostSettings.rotation_maps(settings)
	var at := chosen.find(id)
	var to := at + step
	if at < 0 or to < 0 or to >= chosen.size():
		return
	chosen[at] = chosen[to]
	chosen[to] = id
	_store_maps(chosen)
	_render_maps.call_deferred()


## Keeps "every built-in map, in the usual order" as [] (so maps added in later versions join
## in), and anything else as the list itself.
func _store_maps(chosen: Array[String]) -> void:
	settings["maps"] = [] if chosen == HostSettings.all_maps(false) else Array(chosen)


# ---------------------------------------------------------------- presets and starting

func _load_preset(index: int) -> void:
	settings = HostSettings.last() if index == 0 else HostSettings.preset(_preset_pick.get_item_text(index))
	_preset_name.text = "" if index == 0 else _preset_pick.get_item_text(index)
	_note.text = ""
	_render_rows()
	_render_maps()


func _save_preset() -> void:
	var saved := HostSettings.save_preset(_preset_name.text, settings)
	if saved == "":
		_note.text = "Give the preset a name first."
		return
	_render_presets()
	for i in _preset_pick.item_count:
		if _preset_pick.get_item_text(i) == saved:
			_preset_pick.select(i)
	_note.text = "Saved \"%s\"." % saved


func _delete_preset() -> void:
	var index := _preset_pick.selected
	if index <= 0:
		_note.text = "Pick a saved preset to delete."
		return
	var name := _preset_pick.get_item_text(index)
	HostSettings.delete_preset(name)
	_render_presets()
	_preset_pick.select(0)
	_preset_name.text = ""
	_note.text = "Deleted \"%s\"." % name


## Starts the hosted match with these settings (and remembers them for next time).
func start_hosting() -> void:
	settings = HostSettings.clean(settings)
	HostSettings.save_last(settings)
	LaunchConfig.mode = LaunchConfig.HOST
	LaunchConfig.host = settings
	LaunchConfig.server_name = HostSettings.server_name_for(settings, LaunchConfig.player_name)
	LaunchConfig.max_players = int(settings["max_players"])
	LaunchConfig.map = HostSettings.rotation_maps(settings)[0]
	LaunchConfig.port = NetProtocol.DEFAULT_PORT
	LaunchConfig.loadout = LoadoutStore.choice_for(LaunchConfig.mech_id)
	get_tree().change_scene_to_file("res://scenes/match.tscn")
