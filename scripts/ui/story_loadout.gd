class_name StoryLoadout
extends VBoxContainer
## Story mode's loadout page: your mech with its four slots on top, and everything you own below as
## a carousel of cards. Drag a card onto a slot to fit it (the slots it can go in light up), drag
## one slot's gun onto the other to swap them, and drag equipment or a perk back down to take it
## off. Double-clicking a card, or Enter on it, fits it in the first slot it can go in.
##
## A card stands for an item: {"kind": "weapon"|"equipment"|"perk", "id": data id,
## "gun": generated gun record or {}}. Dragging carries {"item", "from": slot or ""}.
##
## With `online_key` set (a hangar key, LoadoutStore), the same page edits that mech's online
## loadout instead: every standard item is there to fit, with the guns, equipment and perks found
## online, and each change is saved at once.

signal closed
## Online: the loadout was changed and saved.
signal changed

## Tall enough for any card's picture and text, so fitted and spare cards share one height.
const CARD_SIZE := Vector2(204, 270)
const KINDS := {"primary": "weapon", "secondary": "weapon", "equipment": "equipment", "perk": "perk"}
const FILTERS := {"all": "All", "weapon": "Guns", "equipment": "Equipment", "perk": "Perks"}

## What happened to the last thing tried (fitted, swapped...).
var notice: String = ""
## The hangar mech being set up for online play, or "" for story mode.
var online_key: String = ""
## The mechs the last change took a found item from.
var _moved_from: Array[String] = []
## Online: the found item whose Scrap button was pressed once (a second press scraps it).
var scrap_sure: String = ""
var _filter: String = "all"
var _notice_label: Label
var _preview: MechPreview
var _slots: Dictionary = {}
var _tabs: HBoxContainer
var _count: Label
var _scroll: ScrollContainer
var _row: HBoxContainer
var _stage: HBoxContainer
var _tray: Control
## A spare card's least size: as wide as a card on the mech (the height grows with the page).
var card_size: Vector2 = CARD_SIZE
## A picture of each weapon's model, drawn once: {weapon id: Texture2D}.
var _pictures: Dictionary = {}


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	_build_top()
	_build_stage()
	_build_inventory()
	refresh()
	resized.connect(func() -> void: _fit_cards.call_deferred())


func _build_top() -> void:
	var top := UiKit.hbox(self, 14)
	if online_key == "":
		var back := UiKit.outline_button("Back to the garage", func() -> void: closed.emit())
		back.name = "CloseLoadout"
		top.add_child(back)
	_notice_label = UiKit.label("", UiKit.BODY_SIZE, UiKit.LIME)
	_notice_label.name = "Notice"
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_notice_label)
	if online_key == "" and Career.can_name_mech():
		var field := LineEdit.new()
		field.name = "MechName"
		field.placeholder_text = "Name your mech"
		field.text = Career.mech_name()
		field.max_length = 24
		UiKit.style_input(field)
		field.custom_minimum_size = Vector2(190, 44)
		top.add_child(field)
		var save := UiKit.outline_button("Name", func() -> void:
			Career.set_mech_name(field.text)
			notice = "Name saved."
			refresh())
		save.name = "SaveMechName"
		top.add_child(save)


func _build_stage() -> void:
	var stage := UiKit.hbox(self, 12)
	_stage = stage
	# The slots and the inventory share the height between them (see _fit_cards).
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.resized.connect(func() -> void: _fit_cards.call_deferred())
	for slot: String in ["primary", "secondary"]:
		_add_slot(stage, slot)
	# Online, the mech is already shown on the card beside the page.
	if online_key == "":
		var stand := UiKit.panel(UiKit.INNER, UiKit.BORDER, 4)
		stand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stage.add_child(stand)
		_preview = MechPreview.new()
		_preview.name = "MechPreview"
		_preview.custom_minimum_size = Vector2(200, 200)
		stand.add_child(_preview)
	for slot: String in ["equipment", "perk"]:
		_add_slot(stage, slot)


func _add_slot(parent: Control, slot: String) -> void:
	var socket := Slot.new(self, slot)
	socket.name = "Slot_" + slot
	if online_key != "":
		socket.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(socket)
	_slots[slot] = socket
	if slot == "primary":
		# Spare cards follow this slot's width: look again whenever its inside changes size.
		socket.inner_resized().connect(func() -> void: _fit_cards.call_deferred())


func _build_inventory() -> void:
	var tray := Tray.new(self)
	tray.name = "Inventory"
	tray.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tray)
	_tray = tray
	var box := UiKit.vbox(tray, 10)
	_tabs = UiKit.hbox(box, 8)
	var title := UiKit.heading("Inventory", UiKit.CARD_TITLE_SIZE)
	title.custom_minimum_size = Vector2(130, 0)
	_tabs.add_child(title)
	for id: String in FILTERS:
		var tab := UiKit.outline_button(FILTERS[id], func() -> void:
			_filter = id
			_scroll.scroll_horizontal = 0
			refresh())
		tab.name = "Filter_" + id
		_tabs.add_child(tab)
	_count = UiKit.label("", UiKit.SMALL_SIZE, UiKit.DIM)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tabs.add_child(_count)
	if online_key != "":
		# In Manage mechs the notice sits in this bar, so it never pushes the cards about.
		var top := _notice_label.get_parent()
		top.remove_child(_notice_label)
		_notice_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_notice_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_notice_label.custom_minimum_size = Vector2(120, 0)
		_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_tabs.add_child(_notice_label)
		_tabs.move_child(_notice_label, _count.get_index())
		(top as Control).visible = false
	var belt := UiKit.hbox(box, 10)
	belt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	belt.add_child(_arrow("<", -1))
	_scroll = ScrollContainer.new()
	_scroll.name = "Carousel"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_scroll.follow_focus = true
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	belt.add_child(_scroll)
	_row = UiKit.hbox(_scroll, 12)
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL  # spare cards reach down to the scroll bar
	_row.custom_minimum_size = Vector2(0, CARD_SIZE.y)  # as tall with no cards, so filters don't move things
	_row.mouse_filter = Control.MOUSE_FILTER_PASS
	belt.add_child(_arrow(">", 1))


func _arrow(text: String, way: int) -> Button:
	var b := UiKit.outline_button(text, func() -> void:
		var to := _scroll.scroll_horizontal + way * int(CARD_SIZE.x + 12.0) * 3
		create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_property(_scroll, "scroll_horizontal", maxi(to, 0), 0.3))
	b.name = "Next" if way > 0 else "Previous"
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(44, 0)
	b.add_theme_font_size_override("font_size", 24)
	return b


## The mech on the page and what it carries: the career's, or the hangar mech's online.
func mech_id() -> String:
	return LoadoutStore.kind_of(online_key) if online_key != "" else str(Career.current()["mech"])


func loadout() -> Dictionary:
	return LoadoutStore.online_loadout(online_key) if online_key != "" else Career.current()["loadout"]


## Online: the found pieces fitted, {slot: record}.
func _fitted() -> Dictionary:
	return LockerProgress.fitted(loadout())


## Draws everything again from the saved career (or hangar).
func refresh() -> void:
	var mech_id := mech_id()
	var mech := GameData.get_entry("mechs", mech_id)
	var loadout := loadout()
	_notice_label.text = notice
	if online_key == "":
		_preview.show_mech(mech_id, loadout, LoadoutStore.paint(mech_id), Career.mech_upgrades())
	for slot: String in _slots:
		(_slots[slot] as Slot).fill()
	for id: String in FILTERS:
		var tab := _tabs.get_node("Filter_" + id) as Button
		tab.add_theme_color_override("font_color", UiKit.LIME if id == _filter else UiKit.TEXT)
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()
	var items := inventory(_filter)
	for item in items:
		var card := Card.new(self, item, "", false, online_key != "")
		card.custom_minimum_size = card_size
		_row.add_child(card)
	if items.is_empty():
		_row.add_child(UiKit.label("Nothing spare here. You find more after online matches." if online_key != "" else "Nothing spare here. The shop sells more, and you find guns after matches.", UiKit.BODY_SIZE, UiKit.DIM))
	_count.text = "Drag a card onto a slot   /   %d card%s" % [items.size(), "" if items.size() == 1 else "s"]
	_fit_cards.call_deferred()


## Keeps every card one size. Spare cards are given the width of a card on the mech, and the
## slots and the inventory share the height so the cards in both come out equally tall. Only
## stretch ratios and widths change here, never a least height, so the page's own size stays put.
func _fit_cards() -> void:
	if not is_inside_tree() or _slots.is_empty():
		return
	var first := _slots["primary"] as Slot
	var in_slot := first.shown()
	if in_slot == null:
		return
	var wide := floorf(first.inner_width())
	if wide >= 1.0 and absf(wide - card_size.x) >= 1.0:
		card_size.x = wide
		for child in _row.get_children():
			if child is Card:
				(child as Control).custom_minimum_size = card_size
	# What sits around the cards in each part: the slot captions above, the tabs and scroll bar below.
	var around_stage := _stage.get_combined_minimum_size().y - in_slot.get_combined_minimum_size().y
	var around_tray := _tray.get_combined_minimum_size().y - _row.get_combined_minimum_size().y
	var both := _stage.size.y + _tray.size.y
	var stage_tall := (both + around_stage - around_tray) / 2.0
	if stage_tall <= 0.0 or both - stage_tall <= 0.0:
		return
	_stage.size_flags_stretch_ratio = stage_tall
	_tray.size_flags_stretch_ratio = both - stage_tall


## The cards in the carousel: what you own that isn't on your mech, best guns first.
func inventory(kind: String = "all") -> Array[Dictionary]:
	if online_key != "":
		return _online_inventory(kind)
	var data := Career.current()
	var loadout: Dictionary = data["loadout"]
	var items: Array[Dictionary] = []
	if kind in ["all", "weapon"]:
		var guns := Career.guns().filter(func(g: Dictionary) -> bool: return not Gear.is_gear(g) and not Career.gun_equipped(str(g["uid"])))
		guns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var rank_a := Guns.rarity_rank(str(a["rarity"]))
			var rank_b := Guns.rarity_rank(str(b["rarity"]))
			if rank_a != rank_b:
				return rank_a > rank_b
			return int(a["level"]) > int(b["level"]) if int(a["level"]) != int(b["level"]) else str(a["uid"]) < str(b["uid"]))
		for g: Dictionary in guns:
			items.append({"kind": "weapon", "id": Guns.carrier_of(g), "gun": g})
	# Equipment and perks you found, the rarest first.
	for each: String in Gear.SLOTS:
		if kind != "all" and kind != each:
			continue
		var found := Career.guns().filter(func(g: Dictionary) -> bool: return Gear.is_gear(g) and g["type"] == each and not Career.gun_equipped(str(g["uid"])) and Career.usable(each, str(g["base"])))
		found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Guns.rarity_rank(str(a["rarity"])) > Guns.rarity_rank(str(b["rarity"])))
		for g: Dictionary in found:
			items.append({"kind": each, "id": str(g["base"]), "gun": g})
	for each: String in ["weapon", "equipment", "perk"]:
		if kind != "all" and kind != each:
			continue
		for id: String in data["owned"].get(each, []):
			if id == "none" or not Career.usable(each, id):
				continue
			if each != "weapon" and loadout[each] == id:
				continue
			if each == "weapon" and (Guns.is_factory(id) or Career.equipped("weapon", id)):
				continue
			items.append({"kind": each, "id": id, "gun": {}})
	return items


## Online: what the pilot has found that this mech can carry (rarest first), less what is on it.
## Standard items aren't offered: a slot without a found item has the default.
func _online_inventory(kind: String) -> Array[Dictionary]:
	var mech := mech_id()
	var load := loadout()
	var fitted := _fitted()
	var on_mech := {}
	for slot: String in fitted:
		on_mech[str(fitted[slot]["uid"])] = true
	var found: Array[Dictionary] = []
	var seen := {}
	for g: Dictionary in LockerProgress.state()["guns"]:
		var uid := str(g["uid"])
		# What's on your other mechs stays with them, out of sight.
		if seen.has(uid) or on_mech.has(uid) or LoadoutStore.holder_of(uid, LoadoutStore.resolve(online_key)) != "":
			continue
		seen[uid] = true
		var each := str(g["type"]) if Gear.is_gear(g) else "weapon"
		if kind != "all" and kind != each:
			continue
		if each != "weapon" and not Loadout.options(each, mech).has(str(g["base"])):
			continue
		found.append({"kind": each, "id": str(g["base"]) if each != "weapon" else Guns.online_carrier(g), "gun": g})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Guns.rarity_rank(str(a["gun"]["rarity"])) > Guns.rarity_rank(str(b["gun"]["rarity"])))
	var items: Array[Dictionary] = found
	return items


## What is in a slot, or {} for an empty one.
func item_in(slot: String) -> Dictionary:
	if online_key != "":
		var load := loadout()
		if str(load[slot]) == "none":
			return {}
		return {"kind": KINDS[slot], "id": str(load[slot]), "gun": _fitted().get(slot, {})}
	var id := str(Career.current()["loadout"][slot])
	if id == "none":
		return {}
	return {"kind": KINDS[slot], "id": id, "gun": Career.gun_in(slot)}


func accepts(slot: String, data: Variant) -> bool:
	return data is Dictionary and data.has("item") and data["item"]["kind"] == KINDS[slot] and data["from"] != slot


## Fits an item in a slot; from the other gun slot, the two swap.
func fit(item: Dictionary, slot: String, from: String = "") -> void:
	if online_key != "":
		_online_fit(item, slot, from)
		return
	var problem := ""
	if from != "":
		problem = Career.swap_guns()
	elif not (item["gun"] as Dictionary).is_empty():
		problem = Career.fit_gun(str(item["gun"]["uid"]), slot)
	else:
		var id := str(item["id"])
		var choice: Dictionary = (Career.current()["loadout"] as Dictionary).duplicate()
		choice[slot] = id
		problem = Career.set_loadout(choice, {slot: ""})  # the standard one, not a found one
	if problem != "":
		notice = problem
	else:
		notice = "Swapped your guns." if from != "" else "Fitted the %s." % item_name(item)
	refresh.call_deferred()


## Online: changes the hangar mech's loadout and saves it.
func _online_fit(item: Dictionary, slot: String, from: String) -> void:
	var choice := loadout().duplicate(true)
	var uids: Dictionary = (choice.get("guns", {}) as Dictionary).duplicate()
	if from != "":
		var other := "secondary" if slot == "primary" else "primary"
		var kept: Variant = choice[slot]
		choice[slot] = choice[other]
		choice[other] = kept
		var was: Dictionary = uids.duplicate()
		uids.erase(slot)
		uids.erase(other)
		if was.has(other):
			uids[slot] = was[other]
		if was.has(slot):
			uids[other] = was[slot]
	else:
		var id := str(item["id"])
		var before := str(choice[slot])
		choice[slot] = id
		uids.erase(slot)
		if not (item["gun"] as Dictionary).is_empty():
			uids[slot] = str(item["gun"]["uid"])
		# A two-slot gun (the ion cannon) fills both gun slots, and taking one out frees the other.
		if KINDS[slot] == "weapon":
			var other := "secondary" if slot == "primary" else "primary"
			if Loadout.is_two_slot(id):
				choice[other] = id
				uids.erase(other)
			elif Loadout.is_two_slot(before) and str(choice[other]) == before:
				choice[other] = Loadout.DEFAULT[other]
				uids.erase(other)
	choice.erase("guns")
	if not uids.is_empty():
		choice["guns"] = uids
	var problem := _save_online(choice)
	notice = problem if problem != "" else ("Swapped your guns." if from != "" else "Fitted the %s." % item_name(item))
	refresh.call_deferred()


func _save_online(choice: Dictionary) -> String:
	LoadoutStore.save_slot(online_key, 0, "Loadout", choice)
	# A found item is on one mech at a time: it comes off any other.
	_moved_from = LoadoutStore.take_from_others(LoadoutStore.resolve(online_key))
	changed.emit.call_deferred()
	return ""


## Online: scraps a found item in the carousel for scrap, on the second press.
func scrap(uid: String) -> void:
	if scrap_sure != uid:
		scrap_sure = uid
		refresh.call_deferred()
		return
	scrap_sure = ""
	var g := LockerProgress.gun(uid)
	if g.is_empty():
		return
	if bool(g.get("fav", false)):
		LockerProgress.act("favourite", uid)  # favourites can't be scrapped; there's no list to unmark them in now
	var done := LockerProgress.act("scrap", uid)
	notice = str(done.get("text", ""))
	changed.emit.call_deferred()
	refresh.call_deferred()


## Takes something off your mech. A gun slot always holds a gun.
func take_off(slot: String) -> void:
	if online_key != "" and KINDS[slot] == "weapon":
		if (item_in(slot).get("gun", {}) as Dictionary).is_empty():
			notice = "That's the standard gun. Drop a gun you've found on it instead."
			refresh.call_deferred()
			return
		var gun_off := item_name(item_in(slot))
		var back := loadout().duplicate(true)
		back[slot] = Loadout.DEFAULT[slot]
		if Loadout.is_two_slot(str(back["primary"] if slot == "secondary" else back["secondary"])):
			var other := "primary" if slot == "secondary" else "secondary"
			back[other] = Loadout.DEFAULT[other]
			(back.get("guns", {}) as Dictionary).erase(other)
		if back.get("guns") is Dictionary:
			(back["guns"] as Dictionary).erase(slot)
		var trouble := _save_online(back)
		notice = trouble if trouble != "" else "Took off the %s: the standard gun is back." % gun_off
		refresh.call_deferred()
		return
	if online_key != "" and KINDS[slot] != "weapon":
		var taken := item_name(item_in(slot))
		var choice := loadout().duplicate(true)
		choice[slot] = "none"
		if choice.get("guns") is Dictionary:
			(choice["guns"] as Dictionary).erase(slot)
		var problem := _save_online(choice)
		notice = problem if problem != "" else "Took off the %s." % taken
		refresh.call_deferred()
		return
	if KINDS[slot] == "weapon":
		notice = "A gun slot can't be empty: drop another gun on it instead."
	else:
		var taken := item_name(item_in(slot))
		var choice: Dictionary = (Career.current()["loadout"] as Dictionary).duplicate()
		choice[slot] = "none"
		var problem := Career.set_loadout(choice)
		notice = problem if problem != "" else "Took off the %s." % taken
	refresh.call_deferred()


static func item_name(item: Dictionary) -> String:
	if not (item["gun"] as Dictionary).is_empty():
		return Guns.gun_name(item["gun"])
	return str(entry_of(item).get("name", str(item["id"]).capitalize()))


static func entry_of(item: Dictionary) -> Dictionary:
	return GameData.get_entry({"weapon": "weapons", "equipment": "equipment", "perk": "perks"}[item["kind"]], str(item["id"]))


## A picture of a weapon's 3D model, side on with the barrel to the right. Null if it has none.
func picture(weapon_id: String) -> Texture2D:
	if _pictures.has(weapon_id):
		return _pictures[weapon_id]
	var made: Texture2D = null
	var visual: Array = GameData.get_entry("weapons", weapon_id).get("visual", [])
	if not visual.is_empty():
		var builder := Mech.new()
		var model := Node3D.new()
		builder._build_visual("", model, visual, {"primary": "#8f9a9e", "accent": "#c3cf72", "dark": "#4a5458"})
		var shot := Silhouette.new(model, Vector2i(360, 130), Vector3(1.0, 0.25, 0.25), true)
		# In its own colours and lit, not the HUD's flat black.
		var paint := StandardMaterial3D.new()
		paint.vertex_color_use_as_albedo = true
		paint.vertex_color_is_srgb = true
		for mesh in shot._meshes(shot.model):
			mesh.material_override = paint
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-50, 60, 0)
		light.light_energy = 1.3
		shot.viewport.add_child(light)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.8, 0.84, 0.86)
		env.ambient_light_energy = 0.6
		var world := WorldEnvironment.new()
		world.environment = env
		shot.viewport.add_child(world)
		shot.attach(self)
		made = shot.viewport.get_texture()
		model.free()
		builder.free()
	_pictures[weapon_id] = made
	return made


## One item. In the carousel `slot` is "", on the mech it is the slot that holds it.
class Card:
	extends PanelContainer

	var item: Dictionary
	var slot: String
	var _page: StoryLoadout
	## A Scrap button along the bottom (online found items in the carousel).
	var _scrappable: bool = false


	func _init(page: StoryLoadout, what: Dictionary, in_slot: String, floating: bool = false, scrappable: bool = false) -> void:
		_page = page
		item = what
		slot = in_slot
		_scrappable = scrappable and not floating and not (what["gun"] as Dictionary).is_empty()
		custom_minimum_size = CARD_SIZE
		mouse_filter = Control.MOUSE_FILTER_IGNORE if floating else Control.MOUSE_FILTER_PASS
		if not floating:
			mouse_default_cursor_shape = Control.CURSOR_DRAG
			focus_mode = Control.FOCUS_ALL
			mouse_entered.connect(_style.bind(true))
			mouse_exited.connect(func() -> void: _style(has_focus()))
			focus_entered.connect(_style.bind(true))
			focus_exited.connect(_style.bind(false))
		_style(floating)
		_fill()


	func _colour() -> Color:
		var gun: Dictionary = item["gun"]
		if not gun.is_empty():
			return Guns.rarity_color(gun)
		return {"weapon": Color("b9c4c7"), "equipment": Color("7fc4d6"), "perk": Color("d9a5e0")}[item["kind"]]


	func _style(lit: bool) -> void:
		var colour := _colour()
		add_theme_stylebox_override("panel", UiKit.raised(UiKit.PANEL.lightened(0.1 if lit else 0.04), colour if lit else colour.darkened(0.45), 12, 7))


	func _fill() -> void:
		var gun: Dictionary = item["gun"]
		var entry := StoryLoadout.entry_of(item)
		var box := UiKit.vbox(self, 3)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var caption := str(item["kind"]).capitalize() if item["kind"] != "weapon" else "Close combat"
		if not gun.is_empty():
			caption = "Lv %d %s %s" % [int(gun["level"]), Guns.rarity(str(gun["rarity"]))["name"], Guns.type(str(gun["type"]))["name"]]
		var top := UiKit.mono(caption, _colour(), UiKit.CAPTION_SIZE)
		top.clip_text = true
		box.add_child(top)
		var weapon_id := str(item["id"]) if item["kind"] == "weapon" else Loadout.equipment_weapon(str(item["id"]))
		var image: Texture2D = _page.picture(weapon_id) if weapon_id != "" else null
		if image != null:
			var rect := TextureRect.new()
			rect.texture = image
			rect.custom_minimum_size = Vector2(0, 58)
			rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(rect)
		var title := UiKit.heading(StoryLoadout.item_name(item), UiKit.CARD_TITLE_SIZE)
		title.name = "CardName"
		box.add_child(title)
		var lines: Array[String] = []
		var tip := str(entry.get("description", ""))
		if not gun.is_empty():
			var about := Guns.details(gun)
			lines.assign([about[0], about[1].get_slice("   Ammo", 0)])
			lines.append(str(Guns.maker(str(gun["maker"]))["name"]))
			tip = Guns.summary(gun) + "\n" + "\n".join(about) + "\n" + Guns.parts_text(gun)
		elif item["kind"] == "weapon" and str(entry.get("kind", "ranged")) != "melee" and entry.has("magazine") and float(entry.get("fire_interval", 0.0)) > 0.0:
			var pellets := int(entry.get("pellets", 1))
			lines.append("Damage %s%s   Shots/s %s" % [Guns._short(float(entry["damage"])), " x%d" % pellets if pellets > 1 else "", Guns._short(1.0 / float(entry["fire_interval"]))])
			lines.append("Clip %d   Reload %s s" % [int(entry["magazine"]), Guns._short(float(entry.get("reload_time", 0.0)))])
		else:
			lines.append(tip if image == null else CareerHub._first_sentence(tip))
		for line in lines:
			var text := UiKit.label(line, UiKit.SMALL_SIZE, UiKit.DIM)
			text.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
			if lines.size() == 1:
				text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				text.custom_minimum_size = Vector2(CARD_SIZE.x - 24.0, 0)
				text.max_lines_visible = 3 if image != null else 7
			box.add_child(text)
		UiKit.spacer(box).mouse_filter = Control.MOUSE_FILTER_IGNORE
		var foot: Array[String] = []
		if not gun.is_empty() and str(gun["element"]) != "":
			foot.append(str(Guns.element(str(gun["element"]))["name"]))
		elif item["kind"] == "weapon" and Loadout.is_two_slot(str(item["id"])):
			foot.append("Both slots")
		if not foot.is_empty():
			box.add_child(UiKit.mono("  /  ".join(foot), UiKit.TEXT, UiKit.CAPTION_SIZE))
		if _scrappable:
			var uid := str(gun["uid"])
			var sure := _page.scrap_sure == uid
			# A button in the card's bottom-right corner; the first press asks, the second scraps.
			var label := "Sure? Click again" if sure else "Scrap for %d" % LockerStore.scrap_value(gun)
			var press := func() -> void: _page.scrap(uid)
			var scrap := UiKit.primary_button(label, press) if sure else UiKit.outline_button(label, press)
			scrap.name = "Scrap"
			scrap.add_theme_font_size_override("font_size", UiKit.SMALL_SIZE)
			scrap.custom_minimum_size = Vector2(0, 34)
			scrap.size_flags_horizontal = Control.SIZE_SHRINK_END
			box.add_child(scrap)
		tooltip_text = tip


	func _get_drag_data(at: Vector2) -> Variant:
		var holder := Control.new()
		holder.z_index = 100
		var ghost := Card.new(_page, item, "", true)
		ghost.size = size  # the card in hand matches the one picked up
		ghost.pivot_offset = at
		ghost.position = -at
		ghost.rotation_degrees = 3.0
		# Pages are drawn smaller in small windows: the card in hand matches.
		holder.scale = get_global_transform().get_scale()
		holder.add_child(ghost)
		set_drag_preview(holder)
		modulate.a = 0.35
		return {"item": item, "from": slot}


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END:
			modulate.a = 1.0


	func _gui_input(event: InputEvent) -> void:
		var double: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.double_click
		if slot == "" and (double or event.is_action_pressed("ui_accept")):
			accept_event()
			_page.fit(item, "primary" if item["kind"] == "weapon" else str(item["kind"]))


## A socket on the mech that takes cards of its kind.
class Slot:
	extends PanelContainer

	var slot: String
	var _page: StoryLoadout
	var _box: VBoxContainer


	func _init(page: StoryLoadout, id: String) -> void:
		_page = page
		slot = id
		custom_minimum_size = Vector2(CARD_SIZE.x + 20.0, 0)
		_mark(false)
		_box = UiKit.vbox(self, 8)
		_box.mouse_filter = Control.MOUSE_FILTER_IGNORE


	## Lit while a card that fits here is being dragged.
	func _mark(lit: bool) -> void:
		add_theme_stylebox_override("panel", UiKit.sunken(UiKit.LIME_SOFT if lit else UiKit.INNER, UiKit.LIME if lit else UiKit.BORDER, 10, 2 if lit else 1))


	func fill() -> void:
		for child in _box.get_children():
			_box.remove_child(child)
			child.queue_free()
		_box.add_child(UiKit.mono({"primary": "Primary gun", "secondary": "Secondary gun"}.get(slot, slot), UiKit.DIM, UiKit.CAPTION_SIZE))
		var item := _page.item_in(slot)
		if item.is_empty():
			var empty := UiKit.label("Empty\nDrop %s here" % ("a perk" if slot == "perk" else "equipment"), UiKit.BODY_SIZE, UiKit.DIM)
			empty.custom_minimum_size = Vector2(0, CARD_SIZE.y)
			empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
			empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_box.add_child(empty)
		else:
			var card := Card.new(_page, item, slot)
			card.custom_minimum_size = Vector2(0, CARD_SIZE.y)
			card.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_box.add_child(card)


	## The card or empty note in the slot.
	func shown() -> Control:
		return _box.get_child(1) as Control if _box.get_child_count() > 1 else null


	func inner_resized() -> Signal:
		return _box.resized


	## How wide a card in the slot is.
	func inner_width() -> float:
		return _box.size.x



	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return _page.accepts(slot, data)


	func _drop_data(_at: Vector2, data: Variant) -> void:
		_page.fit(data["item"], slot, str(data["from"]))


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_BEGIN:
			var fits := _page.accepts(slot, get_viewport().gui_get_drag_data())
			_mark(fits)
			modulate.a = 1.0 if fits else 0.5
		elif what == NOTIFICATION_DRAG_END:
			_mark(false)
			modulate.a = 1.0


## The inventory: dropping something from the mech here takes it off.
class Tray:
	extends PanelContainer

	var _page: StoryLoadout


	func _init(page: StoryLoadout) -> void:
		_page = page
		add_theme_stylebox_override("panel", UiKit.raised(UiKit.PANEL, UiKit.BORDER, 16))


	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return data is Dictionary and str(data.get("from", "")) != ""


	func _drop_data(_at: Vector2, data: Variant) -> void:
		_page.take_off(str(data["from"]))
