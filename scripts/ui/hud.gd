class_name Hud
extends CanvasLayer
## On-screen display for the local player. The ruleset decides what is shown:
## `hud` controls the status panels and `crosshair` the crosshair. A hardcore ruleset
## turns both off. Cockpit instruments that replace the HUD come in a later milestone.
##
## F3 toggles a developer overlay. It is a debugging tool and not part of the game rules.

var debug_visible: bool = false

var _mech: Mech
var _rules: Ruleset
var _panels: Control
var _crosshair: Control
var _scope: ScopeOverlay
var _parts_label: Label
var _weapons_label: Label
## The picture versions of the two readouts (shown unless "HUD as plain text" is on).
var _diagram: MechDiagram
var _rack: WeaponRack
var _info_label: Label
var _timer_label: Label
var _score_label: Label
var _message_label: Label
var _debug_label: Label
var _bomb_sight: Label
var _leads: LeadMarkers
var _allies: AllyMarkers
var _lock: LockIndicator
var _minimap: Minimap
## Weapon XP: "+100 XP  Autocannon" lines that rise and fade, and the level-up banner.
var _xp_list: VBoxContainer
## Story mode's team radio (orders and teammates' answers).
var radio: RadioLog
## The voice menu, opened by the match scene.
var wheel: VoiceWheel
var _level_label: Label
var _xp_sound: AudioStreamPlayer
var _level_sound: AudioStreamPlayer
var _timer_value: float = -1.0
var _debug_extra: String = ""
## Which layout the parts and weapons readouts are in: "" (not yet), "corners" or "console".
var _layout: String = ""


## Scales the whole HUD about the middle of the screen (the HUD size option).
func _apply_scale() -> void:
	var factor := Settings.hud_scale()
	var centre := Vector2(get_viewport().get_visible_rect().size) * 0.5
	transform = Transform2D(Vector2(factor, 0.0), Vector2(0.0, factor), centre * (1.0 - factor))


func _ready() -> void:
	get_viewport().size_changed.connect(_apply_scale)
	_apply_scale()
	_panels = Control.new()
	_panels.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panels)

	_info_label = _make_label(_panels, Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_timer_label = _make_label(_panels, Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_timer_label.add_theme_font_size_override("font_size", 28)
	_score_label = _make_label(_panels, Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_score_label.offset_top = 56.0
	_parts_label = _make_label(_panels, Control.PRESET_BOTTOM_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_weapons_label = _make_label(_panels, Control.PRESET_BOTTOM_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_diagram = MechDiagram.new()
	_diagram.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panels.add_child(_diagram)
	_rack = WeaponRack.new()
	_rack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panels.add_child(_rack)
	_minimap = Minimap.new()
	var map_size := Minimap.RADIUS * 2.0 + 8.0
	_minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_minimap.offset_left = -map_size - 16.0
	_minimap.offset_right = -16.0
	_minimap.offset_top = 16.0
	_minimap.offset_bottom = 16.0 + map_size
	_panels.add_child(_minimap)

	# Teammates are marked over their mechs (teams aren't painted).
	_allies = AllyMarkers.new()
	_allies.name = "AllyMarkers"
	add_child(_allies)
	# The Targeting Computer's lead markers, under the crosshair.
	_leads = LeadMarkers.new()
	add_child(_leads)
	# The lock-on rockets' brackets and beeps.
	_lock = LockIndicator.new()
	add_child(_lock)

	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)
	_add_bar(_crosshair, Vector2(-9, -1), Vector2(18, 2))
	_add_bar(_crosshair, Vector2(-1, -9), Vector2(2, 18))

	_scope = ScopeOverlay.new()
	add_child(_scope)

	# Where a bomb dropped now would land (flying mechs that carry one).
	_bomb_sight = _make_label(self, Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_CENTER)
	_bomb_sight.add_theme_color_override("font_color", Color("#ffb347"))
	_bomb_sight.visible = false

	# Messages stay visible in every ruleset: they are state, not HUD.
	_message_label = _make_label(self, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER)
	_message_label.add_theme_font_size_override("font_size", 32)

	_xp_list = VBoxContainer.new()
	_xp_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_xp_list.set_anchors_preset(Control.PRESET_CENTER)
	_xp_list.position = Vector2(60, 40)
	_xp_list.alignment = BoxContainer.ALIGNMENT_BEGIN
	_xp_list.name = "XpPopups"
	_xp_list.anchor_left = 0.5
	_xp_list.anchor_right = 0.5
	_xp_list.anchor_top = 0.5
	_xp_list.anchor_bottom = 0.5
	_xp_list.offset_left = 70.0
	_xp_list.offset_top = 30.0
	add_child(_xp_list)
	radio = RadioLog.new()
	add_child(radio)
	wheel = VoiceWheel.new()
	add_child(wheel)
	_level_label = _make_label(self, Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_level_label.name = "LevelUp"
	_level_label.offset_top = 150.0
	_level_label.add_theme_font_size_override("font_size", 22)
	_level_label.add_theme_color_override("font_color", Color("#c8f560"))
	_xp_sound = AudioStreamPlayer.new()
	_xp_sound.bus = "Effects"
	_xp_sound.stream = Sfx.stream("xp_gain")
	_xp_sound.volume_db = -6.0
	add_child(_xp_sound)
	_level_sound = AudioStreamPlayer.new()
	_level_sound.bus = "Effects"
	_level_sound.stream = Sfx.stream("level_up")
	add_child(_level_sound)

	_debug_label = _make_label(self, Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_debug_label.offset_top = 200.0
	_debug_label.visible = false
	_apply_rules()


## Shows information for this mech under this ruleset.
func bind(mech: Mech, rules: Ruleset) -> void:
	_mech = mech
	_minimap.mech = mech
	_rules = rules
	_timer_value = -1.0
	_message_label.text = ""
	_diagram.bind(mech, rules != null and rules.location_damage)
	_rack.bind(mech, rules)
	_layout = ""
	_apply_rules()


## Shows a short message that clears itself, unless something else replaced it meanwhile.
func flash(text: String, seconds: float = 1.5) -> void:
	_message_label.text = text
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(_message_label) and _message_label.text == text:
		_message_label.text = ""


## Marks an enemy a teammate reported over the radio on the radar.
func report(at: Vector3) -> void:
	_minimap.report(at)


## A line of weapon XP beside the crosshair, such as "+100 XP  Autocannon", that fades away.
func xp_popup(text: String) -> void:
	var line := Label.new()
	line.text = text
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_color_override("font_color", Color("#c8f560"))
	line.add_theme_color_override("font_outline_color", Color("#101010"))
	line.add_theme_constant_override("outline_size", 5)
	line.add_theme_font_size_override("font_size", 18)
	_xp_list.add_child(line)
	while _xp_list.get_child_count() > 4:
		_xp_list.get_child(0).free()
	if _xp_sound.stream != null and is_inside_tree():
		_xp_sound.play()
	var fade := line.create_tween()
	fade.tween_interval(1.6)
	fade.tween_property(line, "modulate:a", 0.0, 0.9)
	fade.tween_callback(line.queue_free)


## The banner when a weapon reaches a new level.
func level_up(text: String) -> void:
	_level_label.text = text
	_level_label.modulate.a = 1.0
	if _level_sound.stream != null and is_inside_tree():
		_level_sound.play()
	var fade := _level_label.create_tween()
	fade.tween_interval(4.0)
	fade.tween_property(_level_label, "modulate:a", 0.0, 1.0)


func xp_lines() -> Array[String]:
	var out: Array[String] = []
	for child in _xp_list.get_children():
		if child is Label and not child.is_queued_for_deletion():
			out.append((child as Label).text)
	return out


func level_text() -> String:
	return _level_label.text


func set_timer(seconds_left: float) -> void:
	_timer_value = seconds_left


## One line of match score under the timer, such as "Pilot 2   Rival 1".
func set_scoreline(text: String) -> void:
	_score_label.text = text


func show_message(text: String, warning: bool = false) -> void:
	_message_label.text = text
	_message_label.add_theme_color_override("font_color", Color("#ff5a4a") if warning else Color("#f4f4f4"))


func set_debug_extra(text: String) -> void:
	_debug_extra = text


func panels_visible() -> bool:
	return _panels.visible


func crosshair_visible() -> bool:
	return _crosshair.visible


func toggle_debug() -> void:
	debug_visible = not debug_visible
	_debug_label.visible = debug_visible
	# The GPU's time per frame is only measured while the overlay is up.
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), debug_visible)


func _process(delta: float) -> void:
	if _mech == null or not is_instance_valid(_mech):
		return
	_update_layout()
	_update_crosshair()
	_update_bomb_sight()
	_leads.visible = _rules.crosshair
	if _leads.visible:
		_leads.refresh(_mech, get_viewport().get_camera_3d(), _to_hud)
	_lock.refresh(_mech, get_viewport().get_camera_3d(), _to_hud, delta)
	_allies.visible = true
	_allies.refresh(_mech, get_viewport().get_camera_3d(), _to_hud)
	if Vr.in_cockpit(_mech):
		# The HUD floats in front of the pilot in VR, so marks placed over the flat view would be in
		# the wrong places; the headset draws its own aiming ring in the world instead.
		_crosshair.visible = false
		_leads.visible = false
		_lock.visible = false
		_allies.visible = false
		_bomb_sight.visible = false
	var scoped := _mech.sniping and _mech.is_player
	var rounds := ""
	for weapon in _mech.weapons:
		if weapon.is_scoped():
			rounds = "%s rounds" % (str(weapon.ammo) if _rules.ammo_limits else "unlimited")
	_scope.show_scope(scoped, _mech.scope_zoom, _mech.sniper_aligned(), rounds)
	_panels.modulate.a = 0.0 if scoped else 1.0
	_minimap.visible = bool(Settings.get_value("show_minimap"))
	if _panels.visible:
		_info_label.text = "%s  |  %s  |  %s view" % [
			_mech.def["name"],
			_rules.display_name,
			"third-person" if _mech.view_third_person else "cockpit",
		]
		_timer_label.text = _format_time(_timer_value) if _timer_value >= 0.0 else ""
		var plain: bool = Settings.get_value("hud_plain_text")
		_parts_label.visible = plain
		_weapons_label.visible = plain
		_diagram.visible = not plain
		_rack.visible = not plain
		if plain:
			_parts_label.text = _parts_text()
			_weapons_label.text = _weapons_text()
		else:
			_rack.footer = _flight_text()
			var gear := _countermeasure_text()
			if gear != "":
				_rack.footer = (_rack.footer + "\n" + gear).strip_edges()
	if debug_visible:
		_debug_label.text = "DEBUG (developer overlay)\nFPS %d\n%s\nBalance version %d\nTeam %d\n%s" % [
			Engine.get_frames_per_second(),
			_perf_text(),
			GameData.balance_version(),
			_mech.team,
			_debug_extra,
		]


## Where each frame's time goes, for tracking down slowdowns: game logic, physics, drawing on
## the processor and the graphics card, and how much is being drawn and played.
func _perf_text() -> String:
	var rid := get_viewport().get_viewport_rid()
	var tree := get_tree()
	var flyers := 0
	for node in tree.get_nodes_in_group("mechs"):
		var mech := node as Mech
		if mech != null and mech.is_flying() and not mech.landed and not mech.is_dead():
			flyers += 1
	var shots := tree.get_nodes_in_group("guided_shots").size()
	var all_shots := 0
	var sounds := 0
	var arena := _mech.get_parent()
	if arena != null:
		for child in arena.get_children():
			if child is Projectile:
				all_shots += 1
			elif child is AudioStreamPlayer3D and (child as AudioStreamPlayer3D).playing:
				sounds += 1
	return "Logic %.1f ms  Physics %.1f ms\nDraw CPU %.1f ms  GPU %.1f ms\nDraws %d  Objects %d  Tris %dk\nShots %d (guided %d)  Sounds %d  Flyers up %d\nNodes %d  %s" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(rid),
		RenderingServer.viewport_get_measured_render_time_gpu(rid),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0),
		all_shots, shots, sounds, flyers,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		RenderingServer.get_video_adapter_name(),
	]


## Turns a point on the screen into the HUD's own coordinates (the HUD may be scaled about the middle).
func _to_hud(screen: Vector2) -> Vector2:
	return transform.affine_inverse() * screen


## In the cockpit the crosshair sits in the middle of the screen, on the line the shots travel. The
## third-person camera sits above and behind the cockpit, so there the crosshair moves to the spot the
## shots will actually hit.
func _update_crosshair() -> void:
	var screen := Vector2(get_viewport().get_visible_rect().size) * 0.5
	var camera := get_viewport().get_camera_3d()
	var on_screen := true
	if (_mech.view_third_person or _mech.looking_around()) and not _mech.is_dead() and camera != null:
		# The crosshair marks where the shots go: off the middle in third person, and wherever the
		# aim is while looking around (gone when the aim is behind the view).
		var spot := _mech.aim_point()
		if not camera.is_position_behind(spot):
			screen = camera.unproject_position(spot)
		elif _mech.looking_around():
			on_screen = false
	_crosshair.position = _to_hud(screen)
	_crosshair.modulate.a = 1.0 if on_screen else 0.0


## An orange marker on the ground where the bomb would land, with its distance.
func _update_bomb_sight() -> void:
	_bomb_sight.visible = false
	if not _rules.crosshair or _mech.is_dead() or not _mech.is_flying():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	for weapon in _mech.weapons:
		if not weapon.is_bomb() or not _mech.damage.mount_online(weapon.mount_id):
			continue
		var spot: Variant = _mech.predict_drop(weapon)
		if spot == null or camera.is_position_behind(spot):
			return
		var screen := camera.unproject_position(spot)
		_bomb_sight.text = "(+)  %d m" % roundi(_mech.global_position.distance_to(spot))
		_bomb_sight.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_bomb_sight.position = _to_hud(screen) - Vector2(40.0, 14.0)
		_bomb_sight.visible = true
		return


## In the cockpit view the damage and weapon readouts sit on the console at the bottom of the
## screen, in its two bays. In third-person view they go back to the screen corners.
func _update_layout() -> void:
	var wanted := "corners" if _mech.view_third_person else "console"
	var height := get_viewport().get_visible_rect().size.y
	var key := "%s %d" % [wanted, int(height)]
	if key == _layout:
		return
	_layout = key
	_place_pictures(wanted, height)
	if wanted == "corners":
		for label in [_parts_label, _weapons_label]:
			label.clip_text = false
			label.remove_theme_font_size_override("font_size")
		_parts_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
		_parts_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_weapons_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
		_weapons_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_weapons_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		return
	var top := CockpitInterior.console_top(_mech.def["cockpit_frame"])
	var size := clampi(roundi(height * 0.0155), 10, 20)
	for label in [_parts_label, _weapons_label]:
		label.add_theme_font_size_override("font_size", size)
		label.clip_text = true
		label.grow_horizontal = Control.GROW_DIRECTION_END
		label.grow_vertical = Control.GROW_DIRECTION_END
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		label.anchor_top = top + 0.03
		label.anchor_bottom = 0.96
		label.offset_top = 0.0
		label.offset_bottom = 0.0
	_parts_label.anchor_left = CockpitInterior.READOUTS_LEFT.x
	_parts_label.anchor_right = CockpitInterior.READOUTS_LEFT.y
	_weapons_label.anchor_left = CockpitInterior.READOUTS_RIGHT.x
	_weapons_label.anchor_right = CockpitInterior.READOUTS_RIGHT.y
	for label in [_parts_label, _weapons_label]:
		label.offset_left = 0.0
		label.offset_right = 0.0


## Puts the health picture bottom left and the weapon cards bottom right, or in the cockpit
## either side of the centre console.
func _place_pictures(wanted: String, height: float) -> void:
	if wanted == "corners":
		var tall := clampf(height * 0.3, 190.0, 330.0)
		_diagram.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_diagram.offset_left = 16.0
		_diagram.offset_right = 16.0 + tall * 1.45
		_diagram.offset_top = -16.0 - tall
		_diagram.offset_bottom = -16.0
		_rack.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_rack.offset_left = -16.0 - tall * 0.95
		_rack.offset_right = -16.0
		_rack.offset_top = -16.0 - tall
		_rack.offset_bottom = -16.0
		return
	var top := CockpitInterior.console_top(_mech.def["cockpit_frame"])
	for picture: Control in [_diagram, _rack]:
		picture.anchor_top = top + 0.03
		picture.anchor_bottom = 0.96
		picture.offset_left = 0.0
		picture.offset_right = 0.0
		picture.offset_top = 0.0
		picture.offset_bottom = 0.0
	_diagram.anchor_left = CockpitInterior.READOUTS_LEFT.x
	_diagram.anchor_right = CockpitInterior.READOUTS_LEFT.y
	_rack.anchor_left = CockpitInterior.READOUTS_RIGHT.x
	_rack.anchor_right = CockpitInterior.READOUTS_RIGHT.y


func _apply_rules() -> void:
	if _panels == null:
		return
	_panels.visible = _rules != null and _rules.hud
	_crosshair.visible = _rules != null and _rules.crosshair


func _parts_text() -> String:
	var lines: Array[String] = ["HEALTH %d%%" % roundi(_mech.damage.total_ratio() * 100.0)]
	if _rules.location_damage:
		for part in _mech.def["parts"]:
			var id: String = part["id"]
			if _mech.damage.is_cosmetic(id):
				continue
			var status := "OFFLINE" if _mech.damage.is_part_disabled(id) else "%d%%" % roundi(_mech.damage.part_ratio(id) * 100.0)
			var crippled := " (crippled)" if _mech.damage.is_crippled(id) and not _mech.damage.is_part_disabled(id) else ""
			lines.append("%s  %s%s" % [part["name"], status, crippled])
	if _layout.begins_with("console"):
		# Two columns, so the whole list fits in the console's bay.
		var rows: Array[String] = [lines[0]]
		for i in range(1, lines.size(), 2):
			var left: String = lines[i]
			rows.append(left if i + 1 >= lines.size() else "%s   %s" % [left, lines[i + 1]])
		return "\n".join(rows)
	return "\n".join(lines)


func _weapons_text() -> String:
	var lines: Array[String] = []
	for weapon in _mech.weapons:
		var ammo_text := "-"
		if not weapon.is_melee():
			ammo_text = str(weapon.ammo) if _rules.ammo_limits else "unlimited"
		var online := _mech.damage.mount_online(weapon.mount_id)
		var cocked := ""
		if weapon.is_charged() and weapon.queued_charge > 0.0:
			cocked = "  [========] firing in %.1f s" % weapon.cooldown
		elif weapon.is_charged() and weapon.charge_time > 0.0:
			var notches := roundi(weapon.charge_ratio() * 8.0)
			if weapon.needs_full_charge():
				cocked = "  [%s%s] %s" % ["=".repeat(notches), " ".repeat(8 - notches), _charge_state(weapon)]
			else:
				cocked = "  [%s%s] %dm" % ["=".repeat(notches), " ".repeat(8 - notches), roundi(weapon.burst_height(weapon.charge_time))]
		if weapon.is_scoped():
			cocked = "  [wheel zooms, click to fire, F or move to leave]" if _mech.sniping else "  [F to scope]"
		if weapon.def.has("shield"):
			cocked = "  UP %.1f s" % _mech.shield_left if _mech.shield_up() else ("  recharging %.0f s" % ceilf(_mech.shield_recharge) if _mech.shield_recharge > 0.0 else "  ready")
		elif weapon.def.has("blades"):
			cocked = "  OUT" if _mech.blades_out else "  folded"
		lines.append("%s  %s%s%s" % [weapon.def["name"], ammo_text, cocked, "" if online else "  OFFLINE"])
	var flight := _flight_text()
	if flight != "":
		lines.append(flight)
	return "\n".join(lines)


## How far a weapon that must be fully charged has got: charging, cooling down, or ready.
static func _charge_state(weapon: WeaponState) -> String:
	if weapon.charge_ratio() < 1.0:
		return "charging %.1f / %.0f s" % [weapon.charge_time, weapon.charge_max()]
	if not weapon.ready_to_fire():
		return "cooling %.1f s" % weapon.cooldown
	return "READY"


## Airspeed, altitude and boost, for a flying mech (empty otherwise).
## Flares, smoke or the Thruster: how many are left, and whether the next is ready (F to use).
## Also the switched weapons: the Energy Shield (up and for how long, recharging, or ready) and
## the Side Blades (out or folded).
func _countermeasure_text() -> String:
	var switched := _switched_text()
	var what := Countermeasures.kind(_mech)
	if what == "":
		return switched
	return (switched + "\n" + _equipment_text(what)).strip_edges()


func _switched_text() -> String:
	var lines: Array[String] = []
	for weapon in _mech.weapons:
		var button := "LMB" if weapon.slot() == "primary" else "RMB"
		if weapon.def.has("shield"):
			if _mech.shield_up():
				lines.append("Shield UP %.1fs  [%s] to drop" % [_mech.shield_left, button])
			elif _mech.shield_recharge > 0.0:
				lines.append("Shield recharging %.0fs" % ceilf(_mech.shield_recharge))
			else:
				lines.append("Shield ready [%s]" % button)
		elif weapon.def.has("blades"):
			lines.append("Blades %s  [hold %s]" % ["OUT" if _mech.blades_out else "folded", button])
	return "\n".join(lines)


func _equipment_text(what: String) -> String:
	var name: String = {"flares": "Flares", "smoke": "Smoke", "thrust": "Thruster"}.get(what, what.capitalize())
	var key := "F"
	if InputMap.has_action("use_equipment"):
		for event in InputMap.action_get_events("use_equipment"):
			if event is InputEventKey:
				key = OS.get_keycode_string((event as InputEventKey).physical_keycode if (event as InputEventKey).keycode == KEY_NONE else (event as InputEventKey).keycode)
				break
	if _mech.countermeasure_charges <= 0:
		return "%s: none left" % name
	var state := "ready [%s]" % key if _mech.countermeasure_cooldown <= 0.0 else "%.0fs" % ceilf(_mech.countermeasure_cooldown)
	return "%s x%d  %s" % [name, _mech.countermeasure_charges, state]


func _flight_text() -> String:
	var lines: Array[String] = []
	if _mech.is_flying():
		var warning := "   STALL" if _mech.stalled else ("   HOVER" if _mech.vtol_hover else "")
		lines.append("Airspeed %d   Altitude %d m%s" % [roundi(maxf(_mech.air_speed, 0.0)), roundi(_mech.global_position.y), warning])
	if _mech.is_flying() and _rules.sprinting:
		var notches := roundi(_mech.boost_ratio() * 10.0)
		var bar := "[%s%s]" % ["=".repeat(notches), " ".repeat(10 - notches)]
		if _mech.boost_locked:
			lines.append("Boost recharging %s" % bar)
		else:
			lines.append("Boost %s %.1fs" % [bar, _mech.boost_left])
	return "\n".join(lines)


func _format_time(seconds: float) -> String:
	var total := int(ceil(seconds))
	return "%d:%02d" % [total / 60, total % 60]


## Creates a label pinned to a screen corner or edge. Anchored layouts keep it in place
## when the window is resized, and it grows away from the edge it is pinned to.
func _make_label(parent: Node, preset: Control.LayoutPreset, align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", Color("#f4f4f4"))
	label.add_theme_color_override("font_outline_color", Color("#101010"))
	label.add_theme_constant_override("outline_size", 6)
	parent.add_child(label)
	label.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 16)
	match preset:
		Control.PRESET_BOTTOM_LEFT:
			label.grow_vertical = Control.GROW_DIRECTION_BEGIN
		Control.PRESET_BOTTOM_RIGHT:
			label.grow_vertical = Control.GROW_DIRECTION_BEGIN
			label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		Control.PRESET_TOP_RIGHT:
			label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		Control.PRESET_CENTER_TOP:
			label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		Control.PRESET_CENTER:
			label.grow_horizontal = Control.GROW_DIRECTION_BOTH
			label.grow_vertical = Control.GROW_DIRECTION_BOTH
	return label


func _add_bar(parent: Control, pos: Vector2, size: Vector2) -> void:
	var bar := ColorRect.new()
	bar.color = Color("#f4f4f4")
	bar.position = pos
	bar.size = size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
