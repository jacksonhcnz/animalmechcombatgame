class_name MainMenu
extends Control
## The start screen: story mode (pick a pilot), the offline test range, and multiplayer (host,
## join by address, scan the local network, manage mechs). The same command-line options as LaunchConfig skip the menu,
## which is how a dedicated server starts.

## A message to show when the menu opens (for example why a connection ended).
static var pending_message: String = ""

var _name_edit: LineEdit
var _address_edit: LineEdit
var _password_edit: LineEdit
var _ruleset_pick: OptionButton
var _level_pick: OptionButton
var _map_pick: OptionButton
var _status: Label
var _list: VBoxContainer
var _scanner: LanDiscovery.Scanner
var _pilot_pick: OptionButton
var _pilot_mech: MechPreview
var _empty_stage: Label
var _pilot_line: Label
var _story_button: Button


func _ready() -> void:
	Settings.apply_all()
	MapEditor.reopen = ""
	var args := OS.get_cmdline_user_args()
	if OS.has_feature("dedicated_server"):
		# The server build takes its options with or without a "--" before them.
		for arg in OS.get_cmdline_args():
			if arg.begins_with("--") and "=" in arg and not args.has(arg):
				args.append(arg)
	if LaunchConfig.from_args(args):
		_start_match.call_deferred()
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Career.restore_pilot()
	_build()
	_set_status(pending_message)
	pending_message = ""


func _set_status(text: String) -> void:
	_status.text = "System status   /   %s" % (text.to_upper() if text != "" else "Standby")


func _build() -> void:
	var column := UiKit.page(self)
	_name_edit = UiKit.header(column)

	column.add_child(UiKit.mono("Operations / Main menu"))
	var title_row := UiKit.hbox(column, 0)
	var titles := UiKit.vbox(title_row, 6)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.heading("Ready for deployment?", 52))
	titles.add_child(UiKit.label("Configure your mech. Test your build. Enter the fight.", 15, UiKit.DIM))
	_status = UiKit.mono("", UiKit.DIM, 11)
	_status.size_flags_vertical = Control.SIZE_SHRINK_END
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(220, 0)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title_row.add_child(_status)

	var cards := UiKit.hbox(column, 22)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_story_card(cards)
	_build_range_card(cards)
	_build_multiplayer_card(cards)

	var footer := UiKit.hbox(column, 0)
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	if version != "":
		footer.add_child(UiKit.mono("v" + version, UiKit.DIM, 10))
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(fill)
	footer.add_child(UiKit.link_button("Player stats", UiKit.LIME, func() -> void: get_tree().change_scene_to_file("res://scenes/stats_menu.tscn")))
	var stats_gap := Control.new()
	stats_gap.custom_minimum_size = Vector2(24, 0)
	footer.add_child(stats_gap)
	footer.add_child(UiKit.link_button("Map editor", UiKit.LIME, func() -> void: get_tree().change_scene_to_file("res://scenes/map_editor.tscn")))
	var editor_gap := Control.new()
	editor_gap.custom_minimum_size = Vector2(24, 0)
	footer.add_child(editor_gap)
	footer.add_child(UiKit.link_button("Options", UiKit.LIME, func() -> void: get_tree().change_scene_to_file("res://scenes/options_menu.tscn")))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(24, 0)
	footer.add_child(gap)
	if not OS.has_feature("web"):  # a browser tab is closed, not quit
		footer.add_child(UiKit.link_button("Quit game", UiKit.DIM, func() -> void: get_tree().quit()))
	else:
		footer.add_child(UiKit.link_button("Full screen", UiKit.DIM, func() -> void:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)))


func _card(parent: Control, stretch: float, step: String, title: String, subtitle: String) -> VBoxContainer:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 20)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = stretch
	panel.custom_minimum_size = Vector2(0, 0)
	panel.clip_contents = true
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 10)
	box.add_child(UiKit.mono(step))
	box.add_child(UiKit.heading(title, 38))
	box.add_child(_wrapped(subtitle, 14))
	return box


## A dim note that wraps instead of widening its card: the three cards share the width evenly.
func _wrapped(text: String, font_size: int = 13) -> Label:
	var note := UiKit.label(text, font_size, UiKit.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(140, 0)
	return note


func _build_story_card(parent: Control) -> void:
	var box := _card(parent, 1.0, "01 / Career", "Story", "Join a team, earn credits, climb the leagues.")
	box.add_child(UiKit.mono("Pilot", UiKit.DIM, 10))
	_pilot_pick = OptionButton.new()
	_pilot_pick.name = "PilotPick"
	_pilot_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pilot_pick.clip_text = true
	for file in Career.pilot_paths():
		var summary := Career.pilot_summary(file)
		if summary.is_empty():
			continue
		var team := str(summary["team"])
		_pilot_pick.add_item(str(summary["pilot"]) + ("  /  " + team if team != "" else ""))
		_pilot_pick.set_item_metadata(_pilot_pick.item_count - 1, file)
		if file == Career.path:
			_pilot_pick.select(_pilot_pick.item_count - 1)
	_pilot_pick.add_item("+  New pilot")
	_pilot_pick.set_item_metadata(_pilot_pick.item_count - 1, "")
	if _pilot_pick.selected < 0 or not Career.has_career():
		_pilot_pick.select(_pilot_pick.item_count - 1)
	UiKit.style_input(_pilot_pick)
	_pilot_pick.item_selected.connect(func(_index: int) -> void: _show_pilot())
	box.add_child(_pilot_pick)
	var stage := UiKit.panel(UiKit.INNER, UiKit.BORDER, 0)
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(stage)
	_pilot_mech = MechPreview.new()
	_pilot_mech.name = "PilotMech"
	_pilot_mech.profile = true
	_pilot_mech.distance = 1.1
	_pilot_mech.custom_minimum_size = Vector2(0, 170)
	_pilot_mech.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.add_child(_pilot_mech)
	_empty_stage = UiKit.label("A new pilot picks a team and a mech.", 13, UiKit.DIM)
	_empty_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_stage.custom_minimum_size = Vector2(200, 0)
	stage.add_child(_empty_stage)
	_pilot_line = UiKit.mono("", UiKit.LIME)
	box.add_child(_pilot_line)
	_story_button = UiKit.primary_button("Continue career", _on_story)
	_story_button.name = "StoryMode"
	box.add_child(_story_button)
	_show_pilot()


## The chosen pilot: their mech side on in its paint, and what the button will do.
func _show_pilot() -> void:
	var file := str(_pilot_pick.get_item_metadata(_pilot_pick.selected))
	var summary := Career.pilot_summary(file) if file != "" else {}
	var has_mech := not summary.is_empty() and GameData.ids("mechs").has(str(summary["mech"]))
	_pilot_mech.visible = has_mech
	_empty_stage.visible = not has_mech
	if has_mech:
		_pilot_mech.show_mech(str(summary["mech"]), summary["loadout"], LoadoutStore.paint(str(summary["mech"])), summary["upgrades"])
		_pilot_line.text = str(GameData.get_entry("mechs", str(summary["mech"])).get("name", summary["mech"])).to_upper()
	else:
		_pilot_line.text = "NEW CAREER"
	_story_button.text = "Continue career" if not summary.is_empty() else "Start career"


func _on_story() -> void:
	var file := str(_pilot_pick.get_item_metadata(_pilot_pick.selected))
	Career.use_pilot(file if file != "" else Career.new_pilot_path())
	get_tree().change_scene_to_file("res://scenes/career_hub.tscn")


func _build_range_card(parent: Control) -> void:
	var box := _card(parent, 1.0, "02 / Practice", "Test range", "Fine-tune before the fight.")
	var picture := UiKit.panel(UiKit.INNER, UiKit.BORDER, 0)
	box.add_child(picture)
	var target := TargetGraphic.new()
	target.custom_minimum_size = Vector2(0, 90)
	picture.add_child(target)
	box.add_child(UiKit.mono("Offline / No match required"))
	var note := UiKit.label("Try your loadout on targets, or fight computer pilots.", 14, UiKit.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	UiKit.spacer(box)
	box.add_child(UiKit.outline_button("Enter test range", _on_test_range))
	UiKit.rule(box)
	box.add_child(UiKit.mono("Versus computer / Offline", UiKit.DIM, 10))
	var pickers := UiKit.hbox(box, 8)
	var map_box := UiKit.vbox(pickers, 4)
	map_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_box.add_child(UiKit.mono("Map", UiKit.DIM, 10))
	var level_box := UiKit.vbox(pickers, 4)
	level_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_box.add_child(UiKit.mono("Computer pilots' level", UiKit.DIM, 10))
	_map_pick = OptionButton.new()
	_map_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var map_ids: Array[String] = GameData.ids("maps")
	map_ids.append_array(MapStore.ids())
	for id in map_ids:
		var map_name := str(GameData.get_entry("maps", id).get("name", id.capitalize()))
		_map_pick.add_item(map_name + ("  (your map)" if MapStore.is_custom(id) else ""))
		_map_pick.set_item_metadata(_map_pick.item_count - 1, id)
		if id == LaunchConfig.map:
			_map_pick.select(_map_pick.item_count - 1)
	UiKit.style_input(_map_pick)
	map_box.add_child(_map_pick)
	_level_pick = OptionButton.new()
	_level_pick.name = "BotLevel"
	_level_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var levels: Dictionary = GameData.ai_table()["levels"]
	var default_level := LaunchConfig.bot_level if levels.has(LaunchConfig.bot_level) else str(GameData.ai_table()["default_level"])
	for level in levels:
		_level_pick.add_item(str(level).capitalize())
		_level_pick.set_item_metadata(_level_pick.item_count - 1, level)
		if level == default_level:
			_level_pick.select(_level_pick.item_count - 1)
	UiKit.style_input(_level_pick)
	level_box.add_child(_level_pick)
	var sizes := UiKit.hbox(box, 8)
	for size in [1, 2, 3]:
		var button := UiKit.primary_button("%dv%d" % [size, size], _on_practice.bind(size))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sizes.add_child(button)
	var logs := UiKit.link_button("Chat logs (temporary)", UiKit.DIM, func() -> void: ChatLogView.open(self))
	logs.name = "ChatLogs"
	box.add_child(logs)


func _build_multiplayer_card(parent: Control) -> void:
	var box := _card(parent, 1.0, "03 / Engage", "Multiplayer", "Create a match or find your next opponent.")
	if OS.has_feature("web"):
		_add_manage_mechs(box)
		_build_web_multiplayer(box)
		return
	_add_manage_mechs(box)
	var lower := UiKit.vbox(box, 10)
	lower.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box = lower
	UiKit.rule(box)
	var host_row := UiKit.hbox(box, 10)
	var host_text := UiKit.vbox(host_row, 2)
	host_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_text.add_child(UiKit.label("Host a match", 18))
	host_text.add_child(_wrapped(_host_summary()))
	var host := UiKit.primary_button("Host", _on_host)
	host.custom_minimum_size = Vector2(130, 44)
	host_row.add_child(host)
	UiKit.rule(box)
	box.add_child(UiKit.label("Join by address", 18))
	var join_row := UiKit.hbox(box, 10)
	_address_edit = LineEdit.new()
	GameSettings.load_settings()
	_address_edit.text = GameSettings.last_join if GameSettings.last_join != "" else "127.0.0.1"
	_address_edit.placeholder_text = "address or address:port"
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_edit.add_theme_font_override("font", UiKit.mono_font())
	UiKit.style_input(_address_edit)
	join_row.add_child(_address_edit)
	_password_edit = LineEdit.new()
	_password_edit.placeholder_text = "Password"
	_password_edit.tooltip_text = "Only for games that need one"
	_password_edit.secret = true
	_password_edit.max_length = 32
	_password_edit.custom_minimum_size = Vector2(110, 0)
	UiKit.style_input(_password_edit)
	join_row.add_child(_password_edit)
	var join := UiKit.outline_button("Join", _on_join)
	join.custom_minimum_size = Vector2(90, 44)
	join_row.add_child(join)
	UiKit.rule(box)
	var lan_row := UiKit.hbox(box, 10)
	var lan_text := UiKit.vbox(lan_row, 2)
	lan_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_text.add_child(UiKit.label("Local network", 16))
	lan_text.add_child(_wrapped("Find nearby matches on your LAN."))
	var scan := UiKit.outline_button("Scan", _on_scan)
	scan.custom_minimum_size = Vector2(130, 44)
	lan_row.add_child(scan)
	UiKit.rule(box)
	var browse_row := UiKit.hbox(box, 10)
	var browse_text := UiKit.vbox(browse_row, 2)
	browse_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browse_text.add_child(UiKit.label("Server browser", 16))
	browse_text.add_child(_wrapped("Find public matches online. Coming soon."))
	var browse := UiKit.outline_button("Browse", func() -> void: _set_status("The server browser is coming soon"))
	browse.name = "ServerBrowser"
	browse.tooltip_text = "Coming soon"
	browse.custom_minimum_size = Vector2(130, 44)
	browse_row.add_child(browse)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	box.add_child(_list)


## Loadouts and paint for the test range and online (story mode keeps its own): the top half of the
## multiplayer card, with each mech's loadout and one big button.
func _add_manage_mechs(box: VBoxContainer) -> void:
	var top := UiKit.vbox(box, 8)
	top.name = "YourMechs"
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiKit.rule(top)
	top.add_child(UiKit.label("Your mechs", 18))
	top.add_child(_wrapped("One loadout and paint scheme per mech, used online and on the test range. Buy more mechs with scrap."))
	var tiles := UiKit.hbox(top, 8)
	tiles.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for id in GameData.ids("mechs"):
		var load := LoadoutStore.active_loadout(id)
		var tile := UiKit.panel(UiKit.INNER, UiKit.BORDER, 10)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tiles.add_child(tile)
		var lines := UiKit.vbox(tile, 2)
		var title := UiKit.label(LoadoutStore.name_of(LoadoutStore.selected(id)), 15)
		title.clip_text = true
		title.custom_minimum_size = Vector2(60, 0)
		lines.add_child(title)
		for slot in Loadout.SLOTS:
			var item := UiKit.label(LockerProgress.gun_label(load, slot), 11, UiKit.DIM)
			item.clip_text = true
			item.custom_minimum_size = Vector2(60, 0)
			lines.add_child(item)
	var manage := UiKit.primary_button("Manage mechs", func() -> void: get_tree().change_scene_to_file("res://scenes/loadout_menu.tscn"))
	manage.name = "ManageMechs"
	manage.custom_minimum_size = Vector2(0, 52)
	manage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(manage)


## In a web browser the game came from a game server, so joining it is one button. A browser
## cannot host a match or search the network, but another address can still be typed in.
func _build_web_multiplayer(box: VBoxContainer) -> void:
	UiKit.rule(box)
	var here := page_server()
	box.add_child(UiKit.label("Join this server", 18))
	var shown := str(JavaScriptBridge.eval("window.location.host", true)) if here.begins_with("wss://") else here
	box.add_child(UiKit.label("The server this page came from (%s)." % shown if here != "" else "Type the server's address below.", 13, UiKit.DIM))
	if here != "":
		var join_here := UiKit.primary_button("Join", func() -> void:
			_address_edit.text = here
			_on_join())
		join_here.custom_minimum_size = Vector2(150, 44)
		box.add_child(join_here)
	UiKit.rule(box)
	box.add_child(UiKit.label("Join by address", 18))
	var join_row := UiKit.hbox(box, 10)
	_address_edit = LineEdit.new()
	_address_edit.text = here
	_address_edit.placeholder_text = "address or address:port"
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_edit.add_theme_font_override("font", UiKit.mono_font())
	UiKit.style_input(_address_edit)
	join_row.add_child(_address_edit)
	var join := UiKit.outline_button("Join", _on_join)
	join.custom_minimum_size = Vector2(150, 44)
	join_row.add_child(join)
	UiKit.rule(box)
	var desktop_row := UiKit.hbox(box, 10)
	var desktop_text := UiKit.vbox(desktop_row, 2)
	desktop_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desktop_text.add_child(UiKit.label("Desktop version", 16))
	var why := UiKit.label("Smoother online play, hosting your own matches, LAN games and VR. Free for Windows.", 13, UiKit.DIM)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desktop_text.add_child(why)
	var download := UiKit.outline_button("Download", func() -> void: OS.shell_open(UiKit.RELEASES_URL))
	download.name = "DownloadDesktop"
	download.tooltip_text = "Opens the latest release on GitHub in a new tab"
	download.custom_minimum_size = Vector2(150, 44)
	download.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	desktop_row.add_child(download)
	_ruleset_pick = OptionButton.new()  # unused in a browser, but read with the other choices
	_ruleset_pick.add_item("Standard")
	_ruleset_pick.set_item_metadata(0, "standard_match")
	_list = VBoxContainer.new()
	box.add_child(_list)


## In a web browser: the game server this page was loaded from, as "address:port", or "" outside
## a browser. The port is the one the server says browsers join on, unless the page's address
## says ?port=N.
static func page_server() -> String:
	if not OS.has_feature("web"):
		return ""
	var host := str(JavaScriptBridge.eval("window.location.hostname", true))
	if host == "":
		return ""
	if str(JavaScriptBridge.eval("window.location.protocol", true)) == "https:":
		# Behind an HTTPS reverse proxy (Caddy, nginx): the game is joined through the same address
		# as the page, at /ws, which the proxy passes on to the server's browser port.
		return "wss://%s/ws" % str(JavaScriptBridge.eval("window.location.host", true))
	if ":" in host:
		host = "[%s]" % host  # an IPv6 address
	var port := NetProtocol.DEFAULT_PORT
	var asked := str(JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('port') || ''", true))
	if asked.is_valid_int():
		port = int(asked)
	else:
		# Ask the server this page came from (a quick request to its own status).
		var said := str(JavaScriptBridge.eval("""(function () {
			try {
				var request = new XMLHttpRequest();
				request.open('GET', '/api/status', false);
				request.send();
				return request.status == 200 ? String(JSON.parse(request.responseText).browser_port || '') : '';
			} catch (e) { return ''; }
		})()""", true))
		if said.is_valid_int() and int(said) > 0:
			port = int(said)
	return "%s:%d" % [host, port]


class TargetGraphic:
	extends Control
	## The bull's-eye picture on the test range card.

	func _draw() -> void:
		var centre := size * 0.5
		var ring := Color(0.55, 0.6, 0.62, 0.55)
		draw_line(Vector2(centre.x - 110, centre.y), Vector2(centre.x + 110, centre.y), ring, 1.0)
		draw_line(Vector2(centre.x, 8), Vector2(centre.x, size.y - 8), ring, 1.0)
		for radius in [64.0, 38.0]:
			draw_arc(centre, minf(radius, size.y * 0.5 - 6.0), 0.0, TAU, 64, ring, 1.0, true)
		draw_arc(centre, 12.0, 0.0, TAU, 32, UiKit.LIME, 2.0, true)


func _read_choices() -> void:
	var cleaned := _name_edit.text.strip_edges()
	LaunchConfig.player_name = cleaned if cleaned != "" else "Pilot"
	LaunchConfig.loadout = LoadoutStore.active_loadout(LaunchConfig.mech_id)
	LaunchConfig.join_password = _password_edit.text.strip_edges() if _password_edit != null else ""


func _on_test_range() -> void:
	get_tree().change_scene_to_file("res://scenes/test_range.tscn")


## A practice match against computer pilots: you and `size - 1` of them against `size` of them.
func _on_practice(size: int) -> void:
	_read_choices()
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = size
	LaunchConfig.bot_level = str(_level_pick.get_item_metadata(_level_pick.selected))
	LaunchConfig.map = str(_map_pick.get_item_metadata(_map_pick.selected))
	_start_match()


## The host screen (HostMenu) sets the match up and starts it.
func _on_host() -> void:
	_read_choices()
	get_tree().change_scene_to_file("res://scenes/host_menu.tscn")


## A line about the last hosting settings, under Host.
func _host_summary() -> String:
	var last := HostSettings.last()
	var mode := "Teams, best of %d" % int(last["best_of"]) if last["mode"] == "teams" else "Free-for-all"
	var maps := HostSettings.rotation_maps(last)
	return "%s, %d players, %s%s." % [mode, int(last["max_players"]), "%d maps" % maps.size() if maps.size() > 1 else HostSettings.map_name(maps[0]), ", password" if str(last["password"]) != "" else ""]


func _on_join() -> void:
	_read_choices()
	var target := _address_edit.text.strip_edges()
	if target != "":
		GameSettings.save_last_join(target)
	LaunchConfig.port = NetProtocol.DEFAULT_PORT
	if "://" in target:
		pass  # a ws:// address, used whole
	elif target.begins_with("["):
		# [IPv6]:port
		var close := target.find("]")
		if target.substr(close + 1).begins_with(":"):
			LaunchConfig.port = int(target.substr(close + 2))
		target = target.substr(1, close - 1)
	elif target.count(":") == 1:
		LaunchConfig.port = int(target.get_slice(":", 1))
		target = target.get_slice(":", 0)
	LaunchConfig.address = target if target != "" else "127.0.0.1"
	LaunchConfig.mode = LaunchConfig.CLIENT
	_start_match()


func _on_scan() -> void:
	if _scanner == null:
		_scanner = LanDiscovery.Scanner.new()
		add_child(_scanner)
		_scanner.found.connect(_on_found)
	for child in _list.get_children():
		child.queue_free()
	_scanner.results.clear()
	_scanner.scan()
	_set_status("Scanning...")
	await get_tree().create_timer(1.5).timeout
	if is_instance_valid(_status) and _scanner.results.is_empty():
		_set_status("No servers found on this network")


func _on_found(info: Dictionary) -> void:
	_set_status("")
	var locked := bool(info.get("locked", false))
	var text := "%s%s  (%s, %s, %d/%d)" % ["[LOCKED]  " if locked else "", info.get("name", "?"), info.get("mode", "?"), info.get("map", "?"), int(info.get("players", 0)), int(info.get("max_players", 0))]
	var address := str(info["address"])
	var port := int(info.get("port", NetProtocol.DEFAULT_PORT))
	_list.add_child(UiKit.outline_button(text, func() -> void:
		_address_edit.text = "%s:%d" % [address, port]
		if locked and _password_edit.text.strip_edges() == "":
			_set_status("That game needs a password: type it, then pick the game again")
			_password_edit.grab_focus()
			return
		_on_join()))


func _start_match() -> void:
	get_tree().change_scene_to_file("res://scenes/match.tscn")
