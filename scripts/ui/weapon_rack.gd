class_name WeaponRack
extends Control
## The weapons readout drawn as pictures: for each weapon a black silhouette of it with the ammo left
## written large over the top, its name above, and a bar while a weapon charges. Everything has a thin
## white edge so it shows up against the scene.
## Flight readings (airspeed, altitude, boost) go in a line below. Used instead of the text list
## unless "HUD as plain text" is on (Options > Visuals).

const TEXT := Color(0.0, 0.0, 0.0)
const EDGE := Color(1.0, 1.0, 1.0, 0.95)
const OFFLINE := Color(0.75, 0.1, 0.08)
const CHARGE := Color(0.95, 0.55, 0.1)

## Extra lines under the cards (flight readings), set by the HUD.
var footer: String = ""

var _mech: Mech
var _rules: Ruleset
## One entry per weapon: [weapon, Silhouette or null, TextureRect or null].
var _cards: Array = []
## A layer above the pictures for the text.
var _overlay: Control


func bind(mech: Mech, rules: Ruleset) -> void:
	_clear()
	_mech = mech
	_rules = rules
	if mech == null:
		return
	for weapon in mech.weapons:
		var gun: Node3D = mech._guns.get(weapon.mount_id)
		var picture: Silhouette = null
		if gun != null:
			# Side on, barrel to the right, whatever angle it is mounted at on the mech.
			picture = Silhouette.new(gun, Vector2i(480, 160), Vector3(1.0, 0.18, 0.0), true)
		else:
			# A claw or a bite has no gun: show the part of the body it strikes with.
			var part := _strike_part(mech, weapon.mount_id)
			if part != null:
				picture = Silhouette.new(part, Vector2i(480, 160), Vector3(1.0, 0.18, 0.0), true)
		var image: TextureRect = null
		if picture != null:
			picture.attach(self)
			image = picture.make_rect()
			add_child(image)
		_cards.append([weapon, picture, image])
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay.bind(_overlay))
	add_child(_overlay)


## The body part a melee mount strikes with, or null.
func _strike_part(mech: Mech, mount_id: String) -> Node3D:
	for mount in mech.def.get("mounts", []):
		if str(mount["id"]) == mount_id and mech._part_meshes.has(mount.get("part", "")):
			return mech._part_meshes[mount["part"]]
	return null


func _clear() -> void:
	for card in _cards:
		if card[1] != null:
			card[1].viewport.queue_free()
		if card[2] != null:
			card[2].queue_free()
	_cards.clear()
	if _overlay != null:
		_overlay.queue_free()
	_overlay = null


func _process(_delta: float) -> void:
	if _mech == null or not is_instance_valid(_mech) or not is_visible_in_tree() or _overlay == null:
		return
	var rects := _card_rects()
	for i in _cards.size():
		var image: TextureRect = _cards[i][2]
		if image == null:
			continue
		var placed: Rect2 = _cards[i][1].fit(_picture_area(rects[i]))
		image.position = placed.position
		image.size = placed.size
		image.modulate.a = 1.0 if _mech.damage.mount_online(_cards[i][0].mount_id) else 0.4
	_overlay.queue_redraw()


func _small() -> int:
	return clampi(roundi(size.y / 18.0), 10, 16)


## Where each weapon goes: one column, or two when the space is wide and short (the cockpit console).
func _card_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var footer_lines := 0 if footer == "" else footer.count("\n") + 1
	var cards_height := size.y - footer_lines * (_small() + 3.0)
	var columns := 2 if size.x > cards_height * 1.6 and _cards.size() > 1 else 1
	var rows := maxi(ceili(float(_cards.size()) / columns), 1)
	var gap := 6.0
	var card_size := Vector2((size.x - gap * (columns - 1)) / columns, (cards_height - gap * (rows - 1)) / rows)
	for i in _cards.size():
		var cell := Vector2(i % columns, i / columns)
		rects.append(Rect2(cell * (card_size + Vector2(gap, gap)), card_size))
	return rects


func _caption(rect: Rect2) -> int:
	return clampi(roundi(rect.size.y / 6.0), 9, 15)


## The name goes along the top of a weapon's space and the picture fills the rest.
func _picture_area(rect: Rect2) -> Rect2:
	var caption := _caption(rect)
	return Rect2(rect.position + Vector2(6.0, caption + 6.0), rect.size - Vector2(12.0, caption + 9.0))


## Text in a colour with a thin white edge.
func _text(at: Vector2, text: String, font: Font, font_size: int, color: Color, edge: int = 3, width: float = -1.0) -> void:
	_overlay.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, edge, EDGE)
	_overlay.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)


func _draw_overlay(canvas: Control) -> void:
	if canvas != _overlay:
		return  # an old layer, on its way out
	if _mech == null or not is_instance_valid(_mech) or _cards.is_empty():
		return
	var font := get_theme_default_font()
	var rects := _card_rects()
	for i in _cards.size():
		_draw_card(rects[i], _cards[i][0], font)
	if footer != "":
		var small := _small()
		var y := rects[rects.size() - 1].end.y + small + 4.0
		for line in footer.split("\n"):
			_text(Vector2(4.0, y), line, font, small, TEXT)
			y += small + 3.0


func _draw_card(rect: Rect2, weapon: WeaponState, font: Font) -> void:
	var online := _mech.damage.mount_online(weapon.mount_id)
	var caption := _caption(rect)
	var ammo_size := clampi(roundi(rect.size.y / 2.4), 14, 44)
	var area := _picture_area(rect)
	_text(Vector2(rect.position.x + 6.0, rect.position.y + caption + 2.0), str(weapon.def["name"]) + _hint(weapon), font, caption, TEXT, 3, rect.size.x - 12.0)
	# The ammo left, large, over the middle of the picture (nothing for a melee weapon).
	var ammo := _ammo_text(weapon, font) if online else "OFFLINE"
	if ammo != "":
		var width := font.get_string_size(ammo, HORIZONTAL_ALIGNMENT_LEFT, -1, ammo_size).x
		var spot := Vector2(area.get_center().x - width * 0.5, area.get_center().y + ammo_size * 0.36)
		_text(spot, ammo, font, ammo_size, TEXT if online else OFFLINE, 5)
	if weapon.reloading():
		# Reloading: a bar filling up along the bottom of the card.
		var reload_bar := Rect2(rect.position.x + 4.0, rect.end.y - 4.0, (rect.size.x - 8.0) * weapon.reload_ratio(), 4.0)
		_overlay.draw_rect(reload_bar.grow(1.0), EDGE)
		_overlay.draw_rect(reload_bar, CHARGE)
	if weapon.is_charged() and weapon.charge_time > 0.0:
		var bar := Rect2(rect.position.x + 4.0, rect.end.y - 4.0, (rect.size.x - 8.0) * weapon.charge_ratio(), 4.0)
		_overlay.draw_rect(bar.grow(1.0), EDGE)
		_overlay.draw_rect(bar, CHARGE)


func _ammo_text(weapon: WeaponState, font: Font) -> String:
	if weapon.is_melee():
		return ""
	if weapon.magazine() > 0:
		# A weapon with a magazine: what is in it, and in all.
		var left := "∞" if font.has_char(0x221E) else "INF"
		if _rules.ammo_limits:
			left = str(weapon.ammo)
		return "%d / %s" % [0 if weapon.reloading() else weapon.loaded, left]
	if not _rules.ammo_limits:
		return "∞" if font.has_char(0x221E) else "INF"
	return str(weapon.ammo)


func _hint(weapon: WeaponState) -> String:
	if weapon.reloading():
		return "  reloading"
	if weapon.is_scoped():
		return "  (click fires, F leaves)" if _mech.sniping else "  (F to scope)"
	if weapon.is_charged() and weapon.queued_charge > 0.0:
		return "  firing in %.1f s" % weapon.cooldown
	if weapon.is_charged() and weapon.charge_time > 0.0:
		if weapon.needs_full_charge():
			if weapon.charge_ratio() < 1.0:
				return "  %.1f s" % weapon.charge_time
			return "  READY" if weapon.ready_to_fire() else "  cooling %.1f s" % weapon.cooldown
		return "  %d m" % roundi(weapon.burst_height(weapon.charge_time))
	return ""
