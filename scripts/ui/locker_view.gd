class_name LockerView
extends CanvasLayer
## The online gun locker, over whatever is on screen: the guns you've found on a server (or in games
## hosted here), how each compares with what you carry, and what your scrap buys (a swapped part, or a
## gun from the day's shop). A joined server's locker can only be changed while you're on it, so from
## the menus its guns can be looked at and fitted but not scrapped. The Mechs tab buys more mechs
## for the hangar (LoadoutStore), each with its own name, loadout and paint.

signal closed

const COLUMNS := 4
## [label, stat, whether less is better] for the comparison.
const STATS := [["Damage", "damage", false], ["Shots a second", "rate", false], ["Clip", "magazine", false], ["Reload (s)", "reload_time", true], ["Ammo", "ammo", false], ["Spread (°)", "spread_deg", true], ["Range (m)", "range", false]]

## The match being played, or null from the menus.
var session: NetSession
var mech_id: String = ""
var source: String = ""
var selected: String = ""
var shop_open: bool = false
## The Mechs tab: more mechs for the hangar, bought with scrap.
var mechs_open: bool = false
## The Mech upgrades tab: armour, speed and so on for the mech picked, bought with scrap.
var upgrades_open: bool = false

var _type: String = ""
var _note_text: String = ""
var _sub: Label
var _note: Label
var _tabs: HBoxContainer
var _grid: GridContainer
var _detail: VBoxContainer
var _sure: String = ""


static func open(parent: Node, in_match: NetSession = null, on_mechs: bool = false, on_upgrades: bool = false) -> LockerView:
	var view := LockerView.new()
	view.session = in_match
	view.mechs_open = on_mechs
	view.upgrades_open = on_upgrades
	parent.add_child(view)
	return view


func _ready() -> void:
	name = "LockerView"
	layer = 30
	mech_id = session.chosen_mech() if session != null else LaunchConfig.mech_id
	source = session.locker_source() if session != null else LockerProgress.best_source()
	var back := ColorRect.new()
	back.color = UiKit.BG
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	# A menu page, at the menus' own scale.
	var page := UiKit.page(back)
	var top := UiKit.hbox(page, 12)
	var titles := UiKit.vbox(top, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UiKit.mono("Online loot"))
	titles.add_child(UiKit.heading("Inventory", 36))
	_sub = UiKit.label("", 14, UiKit.DIM)
	_sub.name = "LockerLine"
	titles.add_child(_sub)
	var close := UiKit.outline_button("Close", close_view)
	close.name = "CloseLocker"
	close.custom_minimum_size = Vector2(150, 0)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(close)
	_tabs = UiKit.hbox(page, 10)
	var columns := UiKit.hbox(page, 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	columns.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	var side_panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	side_panel.custom_minimum_size = Vector2(390, 0)
	columns.add_child(side_panel)
	var side_scroll := ScrollContainer.new()
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	side_panel.add_child(side_scroll)
	_detail = UiKit.vbox(side_scroll, 8)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session != null:
		session.locker_changed.connect(_on_changed)
	render()


func close_view() -> void:
	closed.emit()
	queue_free()


func _on_changed() -> void:
	_note_text = session.locker_note
	render()


## Whether this locker can be changed from here: the server being played on, or this device's own.
func can_change() -> bool:
	return session != null or source == LockerProgress.THIS_DEVICE


func shown() -> Array:
	var list: Array = (LockerProgress.state(source)["shop" if shop_open else "guns"] as Array).filter(func(g: Dictionary) -> bool: return _type == "" or g["type"] == _type)
	# The rarest first, and the newest first among equals.
	var order := {}
	for i in list.size():
		order[str(list[i]["uid"])] = Guns.rarity_rank(str(list[i]["rarity"])) * 1000 + i
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(order[str(a["uid"])]) > int(order[str(b["uid"])]))
	return list


func render() -> void:
	var state := LockerProgress.state(source)
	_sub.text = "%d of %d  /  %d scrap.  Guns, equipment and perks. Rarer guns have better parts and stranger tricks, but no extra damage." % [(state["guns"] as Array).size(), int(LockerStore.table()["locker"]), int(state["scrap"])]
	_render_tabs()
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	if mechs_open:
		_render_mechs(state)
		return
	if upgrades_open:
		_render_upgrades(state)
		return
	var list := shown()
	if not list.any(func(g: Dictionary) -> bool: return str(g["uid"]) == selected):
		selected = str(list[0]["uid"]) if not list.is_empty() else ""
	for g: Dictionary in list:
		_grid.add_child(_card(g))
	_render_detail()


func _render_tabs() -> void:
	for child in _tabs.get_children():
		_tabs.remove_child(child)
		child.queue_free()
	for tab: Array in [["Your guns", false], ["Today's shop", true]]:
		var go := func() -> void:
			shop_open = tab[1]
			mechs_open = false
			upgrades_open = false
			_note_text = ""
			render.call_deferred()
		var button := UiKit.primary_button(tab[0], go) if shop_open == bool(tab[1]) and not mechs_open and not upgrades_open else UiKit.outline_button(tab[0], go)
		button.name = "ShopTab" if tab[1] else "GunsTab"
		button.custom_minimum_size = Vector2(150, 0)
		_tabs.add_child(button)
	var open_mechs := func() -> void:
		mechs_open = true
		upgrades_open = false
		_note_text = ""
		render.call_deferred()
	var mechs_tab := UiKit.primary_button("Mechs", open_mechs) if mechs_open else UiKit.outline_button("Mechs", open_mechs)
	mechs_tab.name = "MechsTab"
	mechs_tab.custom_minimum_size = Vector2(150, 0)
	_tabs.add_child(mechs_tab)
	var open_upgrades := func() -> void:
		upgrades_open = true
		mechs_open = false
		_note_text = ""
		render.call_deferred()
	var upgrades_tab := UiKit.primary_button("Mech upgrades", open_upgrades) if upgrades_open else UiKit.outline_button("Mech upgrades", open_upgrades)
	upgrades_tab.name = "UpgradesTab"
	upgrades_tab.custom_minimum_size = Vector2(170, 0)
	_tabs.add_child(upgrades_tab)
	var kind := OptionButton.new()
	UiKit.style_input(kind)
	kind.custom_minimum_size = Vector2(190, 40)
	kind.add_item("Every type")
	kind.set_item_metadata(0, "")
	for entry: Dictionary in (Guns.table()["types"] as Array) + [Guns.type("equipment"), Guns.type("perk")]:
		kind.add_item(str(entry["name"]))
		kind.set_item_metadata(kind.item_count - 1, entry["id"])
		if entry["id"] == _type:
			kind.select(kind.item_count - 1)
	kind.item_selected.connect(func(i: int) -> void:
		_type = str(kind.get_item_metadata(i))
		render.call_deferred())
	kind.visible = not mechs_open and not upgrades_open
	_tabs.add_child(kind)
	if session == null:
		var from := OptionButton.new()
		from.name = "LockerSource"
		UiKit.style_input(from)
		from.custom_minimum_size = Vector2(230, 40)
		from.tooltip_text = "Each server keeps its own inventory."
		for server in LockerProgress.sources():
			from.add_item("Games you host" if server == LockerProgress.THIS_DEVICE else server)
			from.set_item_metadata(from.item_count - 1, server)
			if server == source:
				from.select(from.item_count - 1)
		from.item_selected.connect(func(i: int) -> void:
			source = str(from.get_item_metadata(i))
			_note_text = ""
			render.call_deferred())
		_tabs.add_child(from)
	_note = UiKit.label(_note_text, 14, UiKit.LIME)
	_note.name = "LockerNote"
	_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tabs.add_child(_note)


func _fitted_slot(uid: String) -> String:
	var fitted := LockerProgress.fitted(LoadoutStore.active_loadout(mech_id))
	for slot: String in fitted:
		if str(fitted[slot]["uid"]) == uid:
			return slot
	return ""


## A gun in short: rarity and type, name, maker, element.
static func fill_card(box: VBoxContainer, g: Dictionary) -> void:
	var colour := Guns.rarity_color(g)
	box.add_child(UiKit.mono("%s %s" % [Guns.rarity(str(g["rarity"]))["name"], Guns.type(str(g["type"]))["name"]], colour, 10))
	var title := UiKit.heading(Guns.gun_name(g), 18, colour)
	title.name = "GunName"
	title.clip_text = true
	title.tooltip_text = Guns.gun_name(g)
	box.add_child(title)
	var element := Guns.element(str(g["element"]))
	var extra := "" if element.is_empty() else "  /  %s" % element["name"]
	if Gear.is_gear(g):
		extra = "  /  %s" % Gear.item(str(g["base"])).get("name", "")
	var line := UiKit.label(str(Guns.maker(str(g["maker"]))["name"]) + extra, 12, UiKit.DIM)
	line.clip_text = true
	box.add_child(line)


func _card(g: Dictionary) -> Control:
	var uid := str(g["uid"])
	var on := uid == selected
	var colour := Guns.rarity_color(g)
	var panel := UiKit.panel(UiKit.PANEL.lightened(0.07) if on else UiKit.PANEL, UiKit.LIME if on else colour.darkened(0.45), 12)
	panel.name = "Gun_" + uid
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(170, 0)
	var box := UiKit.vbox(panel, 3)
	fill_card(box, g)
	var marks: Array[String] = []
	if shop_open:
		marks.append("%d scrap" % LockerStore.shop_price(g))
	else:
		if _fitted_slot(uid) != "":
			marks.append("On your mech")
		if bool(g.get("fav", false)):
			marks.append("Favourite")
	box.add_child(UiKit.mono("  /  ".join(marks) if not marks.is_empty() else " ", UiKit.LIME, 10))
	var pick := Button.new()
	pick.name = "Pick"
	pick.flat = true
	for state in ["normal", "hover", "pressed"]:
		pick.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	pick.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pick.pressed.connect(func() -> void:
		selected = uid
		_sure = ""
		render.call_deferred())
	panel.add_child(pick)
	return panel


func _wrapped(text: String, colour: Color = UiKit.DIM, size: int = 13) -> Label:
	var label := UiKit.label(text, size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(320, 0)
	return label


func _render_detail() -> void:
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	var g := {}
	for other: Dictionary in LockerProgress.state(source)["shop" if shop_open else "guns"]:
		if str(other["uid"]) == selected:
			g = other
	if g.is_empty():
		_detail.add_child(_wrapped("Sold out for today. New guns come in tomorrow." if shop_open and _type == "" else "Nothing here yet. Play online matches with loot guns turned on: everyone who sees a match through finds guns, and winners find more."))
		_odds()
		return
	var colour := Guns.rarity_color(g)
	_detail.add_child(UiKit.mono(Guns.summary(g), colour, 11))
	var title := UiKit.heading(Guns.gun_name(g), 28, colour)
	title.name = "DetailName"
	_detail.add_child(title)
	var about := Guns.details(g)
	for i in range(0 if Gear.is_gear(g) else 3, about.size()):
		_detail.add_child(_wrapped(about[i], UiKit.TEXT))
	if Gear.is_gear(g):
		UiKit.rule(_detail)
		var loadout := LoadoutStore.active_loadout(mech_id)
		_detail.add_child(UiKit.mono("Your %s has: %s" % [UiKit.mech_name(mech_id), LockerProgress.gun_label(loadout, str(g["type"]))], UiKit.DIM, 10))
	else:
		_detail.add_child(_wrapped(Guns.parts_text(g)))
		_compare(g)
	if shop_open:
		_buy_row(g)
	else:
		_own_rows(g)


## The gun's numbers beside those of the gun it would replace.
func _compare(g: Dictionary) -> void:
	var loadout := LoadoutStore.active_loadout(mech_id)
	var slot := "secondary" if Guns.type_of(str(loadout["secondary"])) == str(g["type"]) and Guns.type_of(str(loadout["primary"])) != str(g["type"]) else "primary"
	var mine: Dictionary = LockerProgress.fitted(loadout).get(slot, {})
	var now := Guns.online_def(mine, str(loadout[slot])) if not mine.is_empty() else GameData.get_entry("weapons", str(loadout[slot]))
	var new := Guns.online_def(g, Guns.online_carrier(g))
	var same := str(mine.get("uid", "")) == str(g["uid"])
	var melee := float(now.get("fire_interval", 0.0)) <= 0.0 or str(now.get("kind", "ranged")) == "melee"
	UiKit.rule(_detail)
	_detail.add_child(UiKit.mono("On your mech now" if same else "Compared with your %s: %s" % [slot, LockerProgress.gun_label(loadout, slot)], UiKit.DIM, 10))
	var grid := GridContainer.new()
	grid.name = "Compare"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 2)
	_detail.add_child(grid)
	for row: Array in STATS:
		var a := _stat(new, row[1])
		grid.add_child(UiKit.label(row[0], 13, UiKit.DIM))
		var text := _number(a)
		if row[1] == "damage" and int(new.get("pellets", 1)) > 1:
			text += " x%d" % int(new["pellets"])
		grid.add_child(UiKit.label(text, 13))
		var b := _stat(now, row[1])
		if same or melee or is_equal_approx(a, b):
			grid.add_child(UiKit.label("", 13))
			continue
		var better := (a < b) == bool(row[2])
		grid.add_child(UiKit.label("%s %s" % ["▲" if a > b else "▼", _number(absf(a - b))], 13, UiKit.LIME if better else Color("ff7a5c")))


static func _number(value: float) -> String:
	return ("%.2f" % value if value < 1.0 else "%.1f" % value).rstrip("0").trim_suffix(".")


static func _stat(def: Dictionary, stat: String) -> float:
	match stat:
		"rate":
			return 1.0 / maxf(0.01, float(def.get("fire_interval", 1.0)))
		_:
			return float(def.get(stat, 0.0))


func _buy_row(g: Dictionary) -> void:
	var price := LockerStore.shop_price(g)
	var have := int(LockerProgress.state(source)["scrap"])
	var buy := UiKit.primary_button("Buy for %d scrap" % price, _act.bind("buy", str(g["uid"])))
	buy.name = "BuyGun"
	if have < price:
		buy.text = "%d scrap  /  you need %d more" % [price, price - have]
		buy.disabled = true
	_detail.add_child(buy)
	_need_server(buy)
	_detail.add_child(_wrapped("New guns every day, for you alone. The day turns over at midnight, UTC."))


func _own_rows(g: Dictionary) -> void:
	var uid := str(g["uid"])
	var on := _fitted_slot(uid)
	var fit := UiKit.hbox(_detail, 8)
	for slot: String in ([str(g["type"])] if Gear.is_gear(g) else ["primary", "secondary"]):
		var button := UiKit.outline_button("In your %s slot" % slot, func() -> void: pass) if on == slot else UiKit.primary_button(("Fit it" if Gear.is_gear(g) else "Fit as %s" % slot), _fit.bind(g, slot))
		button.name = "Fit_" + slot
		button.disabled = on == slot
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fit.add_child(button)
	_detail.add_child(_wrapped("Goes on your %s's loadout." % UiKit.mech_name(mech_id)))
	UiKit.rule(_detail)
	var row := UiKit.hbox(_detail, 8)
	var fav := bool(g.get("fav", false))
	var star := UiKit.outline_button("Unfavourite" if fav else "Favourite", _act.bind("favourite", uid))
	star.name = "Favourite"
	star.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(star)
	# Scrapping asks for a second press.
	var sure := _sure == uid
	var scrap := UiKit.outline_button("Sure? Press again" if sure else "Scrap for %d" % LockerStore.scrap_value(g), func() -> void:
		if _sure == uid:
			_sure = ""
			_act("scrap", uid)
		else:
			_sure = uid
			render.call_deferred())
	scrap.name = "Scrap"
	scrap.disabled = fav
	scrap.tooltip_text = "Favourites can't be scrapped" if fav else ""
	scrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(scrap)
	_need_server(star)
	_need_server(scrap)
	var price := LockerStore.reroll_price(g)
	if price < 0:
		_detail.add_child(_wrapped("Equipment and perks have no parts to swap." if Gear.is_gear(g) else "A named gun: its parts can't be swapped."))
	else:
		_detail.add_child(UiKit.mono("Swap a part at random  /  %d scrap" % price, UiKit.DIM, 10))
		var parts := GridContainer.new()
		parts.columns = 2
		parts.add_theme_constant_override("h_separation", 8)
		parts.add_theme_constant_override("v_separation", 8)
		_detail.add_child(parts)
		for kind in Guns.PARTS:
			if not LockerStore.can_reroll(g, kind):
				continue
			var swap := UiKit.outline_button(str(Guns.part(g, kind)["name"]), _act.bind("reroll", uid, kind))
			swap.name = "Reroll_" + kind
			swap.custom_minimum_size = Vector2(160, 0)
			swap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			swap.disabled = int(LockerProgress.state(source)["scrap"]) < price
			swap.tooltip_text = "Swap the %s for another one, picked at random" % kind
			parts.add_child(swap)
			_need_server(swap)
	if not can_change():
		_detail.add_child(_wrapped("Join %s to scrap or change this gun: the server keeps your inventory." % source, UiKit.LIME))


## A joined server's locker is only changed while playing there.
func _need_server(button: Button) -> void:
	if not can_change():
		button.disabled = true
		button.tooltip_text = "Join %s first: the server keeps your inventory" % source


## How likely each rarity is.
func _odds() -> void:
	UiKit.rule(_detail)
	_detail.add_child(UiKit.mono("What you find", UiKit.DIM, 10))
	var odds: Dictionary = LockerStore.table()["rarity"]
	for id: String in odds:
		_detail.add_child(UiKit.label("%s  %s%%" % [Guns.rarity(id)["name"], Guns._short(float(odds[id]))], 14, Color.html(str(Guns.rarity(id)["color"]))))


## The Mechs tab: a card for each kind of mech, how many you have, and a Buy button.
func _render_mechs(state: Dictionary) -> void:
	var price := LockerStore.mech_price()
	var most := int(LockerStore.table()["mechs"]["most"])
	var bought: Dictionary = state.get("mechs", {})
	var full := LockerStore.mech_count(bought) >= most
	for kind in GameData.ids("mechs"):
		var card := UiKit.panel(UiKit.INNER, UiKit.BORDER, 14)
		card.name = "BuyMech_" + kind
		card.custom_minimum_size = Vector2(200, 0)
		var box := UiKit.vbox(card, 6)
		box.add_child(UiKit.label(UiKit.mech_name(kind), 18))
		var have := 1 + LockerProgress.extra_mechs(kind)
		box.add_child(UiKit.label("In your hangar: %d" % have, 13, UiKit.DIM))
		box.add_child(UiKit.label("%s scrap" % LockerStore.thousands(price), 14, UiKit.LIME))
		var buy := UiKit.primary_button("Buy another", _act.bind("mech", "", kind))
		buy.name = "Buy_" + kind
		buy.disabled = not can_change() or full or int(state["scrap"]) < price
		box.add_child(buy)
		_grid.add_child(card)
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	_detail.add_child(UiKit.mono("More mechs", UiKit.DIM, 10))
	var lines := [
		"You start with one of each mech. Buy more with scrap and each one gets its own name, loadout and paint: two Lions set up for different jobs, say.",
		"A mech costs %s scrap, and you can own up to %d extra. Find new ones in Manage mechs on the main menu." % [LockerStore.thousands(price), most],
	]
	if not can_change():
		lines.append("This server's scrap can only be spent while you're playing there. Pick \"Games you host\" to spend the scrap from games you host.")
	for line: String in lines:
		var label := UiKit.label(line, 14, UiKit.DIM)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size = Vector2(300, 0)
		_detail.add_child(label)
	_note = UiKit.label(_note_text, 14, UiKit.LIME)
	_note.name = "LockerNote"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(300, 0)
	_detail.add_child(_note)


## The Mech upgrades tab: each upgrade for the mech picked (its own, for a second of a kind), with
## its level here and a Buy button for the next.
func _render_upgrades(state: Dictionary) -> void:
	var key := LoadoutStore.selected(mech_id)
	var levels := LockerProgress.upgrade_levels(source, key)
	var strength := float(LockerStore.table()["mech_upgrades"]["strength"])
	for entry: Dictionary in PartUpgrades.tracks():
		var id := str(entry["id"])
		var level := int(levels.get(id, 0))
		var top := PartUpgrades.max_level(id)
		var price := LockerStore.upgrade_price(level)
		var card := UiKit.panel(UiKit.INNER, UiKit.BORDER, 14)
		card.name = "Upgrade_" + id
		card.custom_minimum_size = Vector2(200, 0)
		var box := UiKit.vbox(card, 6)
		box.add_child(UiKit.label(str(entry["name"]), 18))
		box.add_child(UiKit.mono("Level %d of %d" % [level, top], UiKit.LIME if level > 0 else UiKit.DIM, 11))
		var about := UiKit.label(str(entry.get("description", "")), 12, UiKit.DIM)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		about.custom_minimum_size = Vector2(170, 0)
		box.add_child(about)
		box.add_child(UiKit.label("Now: %s" % PartUpgrades.describe(id, level, strength), 13))
		if level < top and price >= 0:
			box.add_child(UiKit.label("Next: %s" % PartUpgrades.describe(id, level + 1, strength), 13, UiKit.DIM))
			var buy := UiKit.primary_button("Buy for %s scrap" % LockerStore.thousands(price), _act.bind("upgrade", key, id))
			buy.name = "BuyUpgrade_" + id
			buy.disabled = not can_change() or int(state["scrap"]) < price
			box.add_child(buy)
		else:
			box.add_child(UiKit.label("Fully upgraded", 13, UiKit.LIME))
		_grid.add_child(card)
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	_detail.add_child(UiKit.mono("Mech upgrades", UiKit.DIM, 10))
	_detail.add_child(UiKit.heading(LoadoutStore.name_of(key), 24))
	var lines := [
		"Upgrades for this mech only: a second Lion has its own. Online they're half as strong as in story mode, and a server can turn them off.",
		"Each server keeps its own upgrades, like your scrap. They count from your next spawn.",
	]
	if not can_change():
		lines.append("This server's scrap can only be spent while you're playing there. Pick \"Games you host\" to spend the scrap from games you host.")
	for line: String in lines:
		var label := UiKit.label(line, 14, UiKit.DIM)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size = Vector2(300, 0)
		_detail.add_child(label)
	_note = UiKit.label(_note_text, 14, UiKit.LIME)
	_note.name = "LockerNote"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(300, 0)
	_detail.add_child(_note)


func _act(action: String, uid: String, extra: String = "") -> void:
	if not can_change():
		return
	if session != null:
		session.locker_action(action, uid, extra)
		return
	var store := LockerStore.shared()
	var result := store.act(PlayerKey.my_hash(), action, uid, extra)
	if result["ok"] and not store.save():
		result["text"] = "Could not save your inventory on this device."
	_note_text = str(result["text"])
	render.call_deferred()


func _fit(g: Dictionary, slot: String) -> void:
	var problem := LockerProgress.fit(mech_id, g, slot)
	_note_text = problem if problem != "" else ("The %s is on your mech." % Guns.gun_name(g) if Gear.is_gear(g) else "The %s is your %s gun." % [Guns.gun_name(g), slot])
	if problem == "" and session != null:
		if session.can_choose():
			session.choose(mech_id, LoadoutStore.choice_for(mech_id))
		else:
			_note_text += " You'll have it next round."
	render.call_deferred()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_view()
