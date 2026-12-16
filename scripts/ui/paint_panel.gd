class_name PaintPanel
extends VBoxContainer
## Paints one mech: a row of swatches and a custom colour picker for each of its three colours
## (body, trim, detail; PaintScheme), and a way back to its factory colours. Saves to
## LoadoutStore as it changes, and says so with `changed`.

signal changed(scheme: String)

var mech_id: String = ""
var compact: bool = false


func _init(mech: String = "", small: bool = false) -> void:
	mech_id = mech
	compact = small
	add_theme_constant_override("separation", 6 if small else 10)


func _ready() -> void:
	rebuild()


func set_mech(mech: String) -> void:
	mech_id = mech
	rebuild()


func rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if mech_id == "":
		return
	var scheme := LoadoutStore.paint(mech_id)
	var shown := PaintScheme.shown(LoadoutStore.kind_of(mech_id), scheme)
	for tone in PaintScheme.TONES:
		add_child(UiKit.mono(str(PaintScheme.NAMES[tone]), UiKit.DIM, UiKit.CAPTION_SIZE))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 5)
		row.add_theme_constant_override("v_separation", 5)
		add_child(row)
		var size := Vector2(26, 26) if compact else Vector2(34, 34)
		for hex in LoadoutStore.PAINT_CHOICES:
			var swatch := Button.new()
			swatch.name = "Swatch_%s_%s" % [tone, hex.trim_prefix("#")]
			swatch.custom_minimum_size = size
			swatch.tooltip_text = hex
			var chosen := Color.html(hex).to_html(false) == Color.html(str(shown[tone])).to_html(false)
			for state in ["normal", "hover", "pressed", "focus"]:
				var box := StyleBoxFlat.new()
				box.bg_color = Color.html(hex).lightened(0.12) if state == "hover" else Color.html(hex)
				box.set_corner_radius_all(4)
				box.set_border_width_all(3 if chosen else 1)
				box.border_color = UiKit.LIME if chosen else UiKit.BORDER
				swatch.add_theme_stylebox_override(state, box)
			swatch.pressed.connect(func() -> void: _pick.call_deferred(tone, hex))
			row.add_child(swatch)
		var picker := ColorPickerButton.new()
		picker.name = "Custom_%s" % tone
		picker.custom_minimum_size = size
		picker.edit_alpha = false
		picker.color = Color.html(str(shown[tone]))
		picker.tooltip_text = "Any colour"
		# The picker's popup is still closing when this fires, so the picker itself is kept (freeing
		# it then crashes the game): the paint changes, and the panel is redrawn next time.
		picker.popup_closed.connect(func() -> void: _pick.call_deferred(tone, "#" + picker.color.to_html(false), false))
		row.add_child(picker)
	var reset := UiKit.link_button("Factory colours", UiKit.DIM, func() -> void:
		LoadoutStore.set_paint(mech_id, "")
		rebuild.call_deferred()
		changed.emit.call_deferred(""), true)
	reset.name = "FactoryColours"
	add_child(reset)


func _pick(tone: String, hex: String, redraw: bool = true) -> void:
	var colours := PaintScheme.parse(LoadoutStore.paint(mech_id))
	# Painting one colour fixes the other two where they are, so they don't jump.
	var shown := PaintScheme.shown(LoadoutStore.kind_of(mech_id), LoadoutStore.paint(mech_id))
	for other in PaintScheme.TONES:
		if colours[other] == "":
			colours[other] = shown[other]
	colours[tone] = hex
	if PaintScheme.make(colours) == LoadoutStore.paint(mech_id):
		return
	LoadoutStore.set_paint(mech_id, PaintScheme.make(colours))
	if redraw:
		rebuild()
	changed.emit(LoadoutStore.paint(mech_id))
