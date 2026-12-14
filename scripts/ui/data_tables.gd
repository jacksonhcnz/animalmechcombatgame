class_name DataTables
extends Control
## The data tables, opened from the Manage mechs page: every weapon (damage, rate of fire, shot
## speed, accuracy, clip, reload, range), every piece of equipment and every perk, with a short
## description of each. Worked out from the game data, so it always matches the game.

## [title, width in pixels (0: takes the room left), right-aligned]
const WEAPON_COLUMNS := [
	["Weapon", 170, false], ["Slot", 175, false], ["Description", 0, false], ["Damage", 170, false],
	["Shots/s", 70, true], ["Shot speed", 100, true], ["Accuracy", 150, false], ["Spread", 70, true],
	["Clip", 60, true], ["Clips", 70, true], ["Reload", 70, true], ["Range", 70, true],
]
const SIMPLE_COLUMNS := [["Name", 220, false], ["Weight", 80, true], ["Description", 0, false]]
const UPGRADE_COLUMNS := [["Weapon", 190, false], ["Level", 60, true], ["XP", 80, true], ["Upgrade A", 0, false], ["Upgrade B", 0, false]]


## Opens the tables over `over` (the window, or a page); Close or Esc shuts them.
static func open(over: Node) -> DataTables:
	var tables := DataTables.new()
	over.add_child(tables)
	return tables


## The size the tables are laid out for; a smaller window shrinks them to fit.
const DESIGN_SIZE := Vector2(1560, 900)

var _frame: PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_frame = UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	add_child(_frame)
	var frame := _frame
	resized.connect(_fit)
	_fit.call_deferred()
	var column := UiKit.vbox(frame, 10)
	var top := UiKit.hbox(column, 10)
	var titles := UiKit.vbox(top, 2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.mono("Reference / v%s" % ProjectSettings.get_setting("application/config/version", "")))
	titles.add_child(UiKit.heading("Data tables", 26))
	var close := UiKit.outline_button("Close", queue_free)
	close.custom_minimum_size = Vector2(120, 40)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(close)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_override("font", UiKit.heading_font())
	tabs.add_theme_color_override("font_selected_color", UiKit.LIME)
	tabs.add_theme_color_override("font_unselected_color", UiKit.DIM)
	column.add_child(tabs)
	_add_tab(tabs, "Weapons", WEAPON_COLUMNS, weapon_rows())
	_add_tab(tabs, "Equipment", SIMPLE_COLUMNS, simple_rows("equipment"))
	_add_tab(tabs, "Perks", SIMPLE_COLUMNS, simple_rows("perks"))
	_add_tab(tabs, "Upgrades", UPGRADE_COLUMNS, upgrade_rows())
	column.add_child(UiKit.label("Shots/s: shots a second while firing. Clip: shots before a reload; Clips: full clips to start with (guns without a clip count each shot as one). Reload, in seconds. Shot speed and range in metres.", 12, UiKit.DIM))
	var xp := WeaponUpgrades.table()
	column.add_child(UiKit.label("Upgrades: a gun earns %d XP for a kill and %d for an assist (%d%% of the damage in the last %d s), half against computer pilots. At each level's XP you pick upgrade A or B in Manage mechs." % [int(xp.get("kill", 0)), int(xp.get("assist", 0)), roundi(float(xp.get("assist_share", 0.0)) * 100.0), roundi(float(xp.get("assist_window", 0.0)))], 12, UiKit.DIM))


## Scales the tables to fit the window, with a margin round them.
func _fit() -> void:
	var room := size - Vector2(48, 48)
	var factor := minf(1.0, minf(room.x / DESIGN_SIZE.x, room.y / DESIGN_SIZE.y))
	_frame.scale = Vector2(factor, factor)
	_frame.size = (room / factor).min(DESIGN_SIZE)
	_frame.position = (size - _frame.size * factor) * 0.5


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()


func _add_tab(tabs: TabContainer, title: String, columns: Array, rows: Array) -> void:
	var tree := Tree.new()
	tree.name = title
	tree.columns = columns.size()
	tree.column_titles_visible = true
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_ROW
	tree.add_theme_color_override("font_color", UiKit.TEXT)
	tree.add_theme_color_override("title_button_color", UiKit.LIME)
	tree.add_theme_stylebox_override("panel", UiKit.box(UiKit.INNER))
	tree.add_theme_font_size_override("font_size", 13)
	for i in columns.size():
		var spec: Array = columns[i]
		tree.set_column_title(i, spec[0])
		var width := int(spec[1])
		tree.set_column_expand(i, width == 0)
		tree.set_column_custom_minimum_width(i, width if width > 0 else 260)
		tree.set_column_clip_content(i, width != 0)
	var root := tree.create_item()
	for row: Array in rows:
		var item := tree.create_item(root)
		for i in columns.size():
			item.set_text(i, str(row[i]))
			if bool(columns[i][2]):
				item.set_text_alignment(i, HORIZONTAL_ALIGNMENT_RIGHT)
			if int(columns[i][1]) == 0:
				item.set_autowrap_mode(i, TextServer.AUTOWRAP_WORD_SMART)
		item.set_custom_color(0, UiKit.LIME)
	tabs.add_child(tree)


## The weapons table, one row per weapon (in the order the columns above give).
static func weapon_rows() -> Array:
	var rows: Array = []
	var order := ["primary", "secondary", "bomb", "equipment", "melee"]
	var ids := GameData.ids("weapons").filter(func(id: String) -> bool: return not bool(GameData.get_entry("weapons", id).get("frame", false)))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var wa := GameData.get_entry("weapons", a)
		var wb := GameData.get_entry("weapons", b)
		var sa := order.find(str(wa.get("slot", "")))
		var sb := order.find(str(wb.get("slot", "")))
		return sa < sb if sa != sb else str(wa["name"]) < str(wb["name"]))
	for id in ids:
		rows.append(weapon_row(GameData.get_entry("weapons", id)))
	return rows


static func weapon_row(w: Dictionary) -> Array:
	var melee := str(w.get("kind", "")) == "melee"
	var projectile: Dictionary = w.get("projectile", {})
	var slot := str(w.get("slot", ""))
	var slot_text: String = {"primary": "Primary", "secondary": "Secondary", "bomb": "Bomb", "melee": "Melee", "equipment": "Equipment"}.get(slot, slot.capitalize())
	if bool(w.get("two_slot", false)):
		slot_text = "Primary + Secondary"
	elif w.has("mechs"):
		slot_text += " (%s only)" % ", ".join((w["mechs"] as Array).map(func(m: String) -> String: return UiKit.mech_name(m)))
	var speed := "-"
	if w.has("beam"):
		speed = "Instant (beam)"
	elif bool(projectile.get("drop", false)):
		speed = "Falls"
	elif projectile.has("speed"):
		speed = "%d m/s" % roundi(float(projectile["speed"]))
	var ammo := int(w.get("ammo", 0))
	var magazine := int(w.get("magazine", 0))
	return [
		str(w["name"]),
		slot_text,
		str(w.get("description", "")),
		damage_text(w),
		"%.2f" % (1.0 / maxf(0.001, float(w.get("fire_interval", 1.0)))),
		speed,
		accuracy_text(w),
		"-" if melee else "%s°" % _short(float(w.get("spread_deg", 0.0))),
		"-" if melee else str(maxi(magazine, 1)),
		"Unlimited" if melee else str(ammo / magazine if magazine > 0 else ammo),
		"%s s" % _short(float(w["reload_time"])) if magazine > 0 else "-",
		"%d m" % roundi(float(w.get("range", 0.0))),
	]


static func damage_text(w: Dictionary) -> String:
	if bool(w.get("kill", false)):
		return "Destroys the mech"
	var projectile: Dictionary = w.get("projectile", {})
	var text := _short(float(w.get("damage", 0.0)))
	if int(w.get("pellets", 1)) > 1:
		text += " x%d" % int(w["pellets"])
	if float(projectile.get("splash_damage", 0.0)) > 0.0:
		text += " + %s splash (%s m)" % [_short(float(projectile["splash_damage"])), _short(float(projectile.get("splash_radius", 0.0)))]
	return text


static func accuracy_text(w: Dictionary) -> String:
	if str(w.get("kind", "")) == "melee":
		return "Melee"
	if w.has("guidance"):
		return "Guided (laser)" if str(w["guidance"].get("type", "")) == "laser" else "Guided (lock-on)"
	if bool(w.get("projectile", {}).get("drop", false)):
		return "Drops straight down"
	var spread := float(w.get("spread_deg", 0.0))
	if spread <= 0.0:
		return "Perfect"
	if spread <= 0.1:
		return "Pinpoint"
	if spread <= 0.5:
		return "Very high"
	if spread <= 1.0:
		return "High"
	if spread <= 2.5:
		return "Medium"
	return "Low"


## The upgrades table: one row per weapon level, with the XP it needs and its two options.
static func upgrade_rows() -> Array:
	var rows: Array = []
	var needs := WeaponUpgrades.thresholds()
	for id in WeaponUpgrades.weapon_ids():
		var levels := WeaponUpgrades.tree(id)
		for i in levels.size():
			var options: Array = levels[i]
			rows.append([
				str(GameData.get_entry("weapons", id)["name"]) if i == 0 else "",
				str(i + 1),
				str(needs[i]) if i < needs.size() else "",
				"%s: %s" % [options[0]["name"], WeaponUpgrades.describe(id, options[0])],
				"%s: %s" % [options[1]["name"], WeaponUpgrades.describe(id, options[1])],
			])
	return rows


## Equipment or perks: name, weight and description, with "none" last.
static func simple_rows(folder: String) -> Array:
	var rows: Array = []
	var ids := GameData.ids(folder)
	ids.sort_custom(func(a: String, b: String) -> bool:
		if a == "none" or b == "none":
			return b == "none" and a != "none"
		return str(GameData.get_entry(folder, a)["name"]) < str(GameData.get_entry(folder, b)["name"]))
	for id in ids:
		var entry := GameData.get_entry(folder, id)
		var weight := float(entry.get("weight", 0.0))
		rows.append([str(entry["name"]), _short(weight) if weight > 0.0 else "-", str(entry.get("description", ""))])
	return rows


static func _short(value: float) -> String:
	return str(int(value)) if is_equal_approx(value, roundf(value)) else str(snappedf(value, 0.01))
