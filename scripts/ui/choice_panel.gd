class_name ChoicePanel
extends CanvasLayer
## Shown in the break between rounds: pick a mech for the next round (each has one loadout, made in
## Manage mechs), then press Ready. The choice is sent when a mech is picked and with Ready; the
## server has the last word.

signal chosen(mech_id: String, loadout: Dictionary)
signal ready_pressed

## The match, for picking a team when the host lets pilots choose (NetSession.team_choice).
var session: NetSession

var _root: Control
var _body: VBoxContainer
var _mech: String = ""
var _slot: int = 0
var _ready_sent: bool = false
var _ready_button: Button
var _locker: LockerView


func _ready() -> void:
	layer = 15
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.visible = false
	add_child(_root)
	var anchor := CenterContainer.new()
	anchor.set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.offset_top = 230.0
	_root.add_child(anchor)
	var panel := UiKit.panel(Color(UiKit.PANEL, 0.94), UiKit.BORDER, 18)
	panel.custom_minimum_size = Vector2(760, 0)
	anchor.add_child(panel)
	_body = UiKit.vbox(panel, 10)


func is_open() -> bool:
	return _root != null and _root.visible


## Shows the panel with `mech_id` selected (the mech the pilot is flying now). (Every mech has one
## loadout, so there's nothing else to pick: `_keep_loadout` is still taken for older callers.)
func open(mech_id: String, _keep_loadout: bool = true) -> void:
	if is_open():
		return
	_mech = LoadoutStore.selected(mech_id)
	_slot = 0
	_ready_sent = false
	_build()
	_root.visible = true
	if session != null and not session.match_changed.is_connected(_on_match_changed):
		session.match_changed.connect(_on_match_changed)
		session.locker_changed.connect(func() -> void:
			if is_open():
				_build())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	if not is_open():
		return
	_root.visible = false
	if is_instance_valid(_locker):
		_locker.queue_free()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_match_changed() -> void:
	if is_open() and session != null and session.team_choice:
		_build()


## The team buttons, when the host lets pilots choose: each shows who is on it.
func _build_teams() -> void:
	_body.add_child(UiKit.mono("Team", UiKit.DIM, 10))
	var row := UiKit.hbox(_body, 8)
	var mine := int(session.teams.get(session.my_id, 0))
	for team in [1, 2]:
		var names: Array[String] = []
		for entry: Variant in session.scores:
			if entry is Array and int(session.teams.get(entry[0], 0)) == team:
				names.append(str(entry[1]))
		var text := "Team %d  (%d)\n%s" % [team, names.size(), ", ".join(names) if not names.is_empty() else "nobody yet"]
		var pick := func() -> void: session.choose_team(team)
		var button := UiKit.primary_button(text, pick) if team == mine else UiKit.outline_button(text, pick)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


## What the pilot found at the end of the match, in its rarity's colours.
func _build_loot() -> void:
	var found := session.loot_found
	if found.is_empty():
		return
	var guns: Array = found.get("guns", [])
	var melted: Array = found.get("melted", [])
	var row := UiKit.hbox(_body, 20)
	row.name = "Loot"
	row.add_child(UiKit.mono("Match loot  /  +%d scrap%s" % [int(found.get("scrap", 0)), "" if melted.is_empty() else "  /  inventory full: %d scrapped" % melted.size()], UiKit.LIME, 11))
	for g: Dictionary in guns:
		var text := UiKit.label("%s  (%s %s)" % [Guns.gun_name(g), Guns.rarity(str(g["rarity"]))["name"], Guns.type(str(g["type"]))["name"]], 14, Guns.rarity_color(g))
		text.tooltip_text = "\n".join(Guns.details(g))
		text.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(text)


func open_locker() -> void:
	if is_instance_valid(_locker):
		return
	_locker = LockerView.open(get_tree().root, session)
	_locker.mech_id = LoadoutStore.kind_of(_mech)
	_locker.render()
	_locker.closed.connect(func() -> void:
		if is_open():
			_build())


func _build() -> void:
	for child in _body.get_children():
		child.queue_free()
	if session != null and session.loot:
		_build_loot()
	if session == null or session.loot_found.is_empty():
		_body.add_child(UiKit.mono("Next round", UiKit.LIME, 11))
	var title_row := UiKit.hbox(_body, 12)
	var title := UiKit.label("Choose your mech and loadout", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	if session != null and session.loot:
		var locker := UiKit.outline_button("Inventory (%d)" % (LockerProgress.state(session.locker_source())["guns"] as Array).size(), open_locker)
		locker.name = "OpenLocker"
		title_row.add_child(locker)
	if session != null and session.team_choice:
		_build_teams()
	_body.add_child(UiKit.mono("Mech", UiKit.DIM, 10))
	# Every mech in the hangar, three to a row (more than three when some were bought).
	var mech_row := GridContainer.new()
	mech_row.columns = 3
	mech_row.add_theme_constant_override("h_separation", 8)
	mech_row.add_theme_constant_override("v_separation", 8)
	_body.add_child(mech_row)
	for id in LoadoutStore.owned():
		var load := LoadoutStore.active_loadout(id)
		var summary := "%s  /  %s" % [_gun_name(load, "primary"), _gun_name(load, "secondary")]
		if load["primary"] == load["secondary"] and Loadout.is_two_slot(load["primary"]):
			summary = _weapon_name(load["primary"])
		var gear := "%s  /  %s" % [_gear_name(load, "equipment"), _gear_name(load, "perk")]
		var mech_title := LoadoutStore.name_of(id)
		if LoadoutStore.named(id):
			mech_title += "  (%s)" % UiKit.mech_name(LoadoutStore.kind_of(id))
		var text := "%s\n%s\n%s" % [mech_title, summary, gear]
		var button := UiKit.primary_button(text, _pick_mech.bind(id)) if id == _mech else UiKit.outline_button(text, _pick_mech.bind(id))
		button.name = "Mech_" + id.replace("#", "_")
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mech_row.add_child(button)
	if session == null or not session.loot:
		_body.add_child(UiKit.label("Each mech's loadout is made in Manage mechs on the main menu.", 12, UiKit.DIM))
	var label := "Waiting for the others" if _ready_sent else "Ready"
	_ready_button = UiKit.primary_button(label, _on_ready) if _slot >= 0 else UiKit.outline_button(label, _on_ready)
	_ready_button.disabled = _ready_sent or _slot < 0
	_body.add_child(_ready_button)


## The equipment or perk a loadout would bring: one from the locker here, or the standard one.
func _gear_name(load: Dictionary, slot: String) -> String:
	if session != null and session.loot and LockerProgress.fitted(load, session.locker_source()).has(slot):
		return LockerProgress.gun_label(load, slot, session.locker_source())
	return str(Loadout.item(slot, str(load[slot])).get("name", str(load[slot]).capitalize()))


## The gun a loadout would bring to this match: one from the locker here, or the standard one.
func _gun_name(load: Dictionary, slot: String) -> String:
	if session != null and session.loot and LockerProgress.fitted(load, session.locker_source()).has(slot):
		return LockerProgress.gun_label(load, slot, session.locker_source())
	return _weapon_name(load[slot])


func _weapon_name(id: String) -> String:
	return str(GameData.get_entry("weapons", id).get("display_name", id.capitalize()))


func _pick_mech(id: String) -> void:
	if id == _mech:
		return
	_mech = id
	LoadoutStore.select(id)
	if is_instance_valid(_locker):
		_locker.mech_id = LoadoutStore.kind_of(id)
	_send()
	_build()


func _send() -> void:
	chosen.emit(LoadoutStore.kind_of(_mech), LoadoutStore.choice_for(_mech))


## The loadout picked, or -1 if none is yet.
func picked_slot() -> int:
	return _slot


## Whether Ready can be pressed (a loadout is picked and Ready not already sent).
func can_ready() -> bool:
	return _ready_button != null and not _ready_button.disabled


func _on_ready() -> void:
	if _slot < 0:
		return
	_ready_sent = true
	_send()
	ready_pressed.emit()
	_build()
