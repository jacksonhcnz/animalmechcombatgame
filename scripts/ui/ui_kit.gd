class_name UiKit
extends RefCounted
## The look shared by the menus: a dark console with lime accents, condensed headings and small
## monospaced labels. Fonts come from the player's system (Barlow Condensed if installed, else a
## condensed face the system has), so no font files ship with the game.

const BG := Color("0a0e10")
const PANEL := Color("1a2326")
const INNER := Color("0d1315")
const BORDER := Color("303c40")
const LIME := Color("dcf26b")
const LIME_SOFT := Color("232c13")
const TEXT := Color("f2f2e8")
const DIM := Color("8c979a")

static var _heading_font: SystemFont
static var _mono_font: SystemFont


static func heading_font() -> Font:
	if _heading_font == null:
		_heading_font = SystemFont.new()
		_heading_font.font_names = PackedStringArray(["Barlow Condensed", "Bahnschrift SemiCondensed", "Bahnschrift", "Arial Narrow", "Roboto Condensed", "Oswald", "DejaVu Sans Condensed", "sans-serif"])
		_heading_font.font_weight = 600
	return _heading_font


static func mono_font() -> Font:
	if _mono_font == null:
		_mono_font = SystemFont.new()
		_mono_font.font_names = PackedStringArray(["JetBrains Mono", "IBM Plex Mono", "Consolas", "Menlo", "DejaVu Sans Mono", "monospace"])
	return _mono_font


## Plain body text.
static func label(text: String, size: int = BODY_SIZE, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## The menus' text sizes: seven in all, so every screen matches (docs: "menu text styles").
## Titles, in the condensed heading font: a page's, a panel's and a card's.
const TITLE_SIZE := 48
const PANEL_TITLE_SIZE := 32
const CARD_TITLE_SIZE := 24
## Body text: a row's name, ordinary text (and buttons), and descriptions and notes.
const SUBHEADING_SIZE := 18
const BODY_SIZE := 15
const SMALL_SIZE := 13
## The small upper-case monospaced captions.
const CAPTION_SIZE := 11
## The line under a page's title.
const SUBTITLE_SIZE := BODY_SIZE
## The height of buttons, drop-downs and text boxes.
const CONTROL_HEIGHT := 44.0
## The edge gap of pages that use the whole width (story mode, Options, Manage mechs).
const WIDE_SIDE := 16
## The height of the title area in the top bar: a crumb, a title and one line under it.
const BAR_TITLE_TALL := 91.0


## A page's title block, the same on every menu: a caption ("Operations / Shop"), the title and a
## line under it. Returns the row, so a screen can add things at its right; the title and line are
## named PageTitle and PageSubtitle.
## in_bar: the title takes the game name's place in the top bar, beside the buttons (call header first).
static func page_title(page_column: Control, crumb: String, title: String, subtitle: String = "", in_bar: bool = false) -> HBoxContainer:
	var column := page_top(page_column)
	var bar: Variant = column.get_meta("bar", null)
	var version: Node = null
	if in_bar and bar is VBoxContainer:
		version = (bar as Node).find_child("Version", true, false)
		if version != null:
			version.get_parent().remove_child(version)
		for child in (bar as Node).get_children():
			child.free()
		column = bar
		# Every page's title area is this tall, so the line under the top bar sits at one height.
		(bar as Control).custom_minimum_size.y = BAR_TITLE_TALL
	if version != null:
		var crumb_row := hbox(column, 12)
		crumb_row.add_child(mono(crumb))
		crumb_row.add_child(version)
	else:
		column.add_child(mono(crumb))
	var row := hbox(column, 12)
	var titles := vbox(row, 4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var big := heading(title, TITLE_SIZE)
	big.name = "PageTitle"
	titles.add_child(big)
	var line := label(subtitle, SUBTITLE_SIZE, DIM)
	line.name = "PageSubtitle"
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# In the top bar it shares the row with the buttons, so it may wrap narrower.
	line.custom_minimum_size = Vector2(200 if column == bar else 300, 0)
	titles.add_child(line)
	return row


## A small upper-case monospaced caption.
static func mono(text: String, color: Color = LIME, size: int = CAPTION_SIZE) -> Label:
	var l := label(text.to_upper(), size, color)
	l.add_theme_font_override("font", mono_font())
	return l


## A big condensed upper-case title.
static func heading(text: String, size: int = PANEL_TITLE_SIZE, color: Color = TEXT) -> Label:
	var l := FitLabel.new()
	l.text = text.to_upper()
	l.base_size = size
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", heading_font())
	l.clip_text = true  # never pushes the layout wider than the window; the font shrinks to fit
	return l


static func box(fill: Color, border: Color = BORDER, pad: int = 0, radius: int = 4, border_width: int = 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(border_width)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


static func panel(fill: Color = PANEL, border: Color = BORDER, pad: int = 22) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sunken(fill, border, pad) if fill == INNER else raised(fill, border, pad))
	return p


## A plate that stands up from the page: lit along its top, with a thick lower edge and a shadow.
## `height` is how thick that edge is.
static func raised(fill: Color, border: Color = BORDER, pad: int = 0, height: int = 7) -> DeepBox:
	var s := DeepBox.new()
	s.fill = fill
	s.border = border
	s.height = height
	s.set_content_margin_all(pad)
	s.content_margin_bottom = pad + height
	return s


## A well cut into the page: shaded along its top, with light catching its lower edge.
static func sunken(fill: Color = INNER, border: Color = BORDER, pad: int = 0, border_width: int = 1) -> DeepBox:
	var s := DeepBox.new()
	s.fill = fill
	s.border = border
	s.border_width = border_width
	s.inset = true
	s.set_content_margin_all(pad)
	return s


## Panels and buttons with height (UiKit.raised) or depth (UiKit.sunken).
class DeepBox:
	extends StyleBox

	@export var fill: Color = Color.BLACK
	@export var border: Color = Color.WHITE
	@export var border_width: int = 1
	## How far it stands up, in pixels of lower edge.
	@export var height: int = 4
	## How far it is pushed down, for a pressed button.
	@export var sink: int = 0
	@export var inset: bool = false
	@export var radius: int = 5


	func _draw(canvas: RID, rect: Rect2) -> void:
		var flat := StyleBoxFlat.new()
		flat.set_corner_radius_all(radius)
		if inset:
			flat.bg_color = fill
			flat.border_color = border
			flat.set_border_width_all(border_width)
			flat.draw(canvas, rect)
			_shade(canvas, rect.grow(-border_width), Color(0, 0, 0, 0.5), 9.0)
			RenderingServer.canvas_item_add_line(canvas, Vector2(rect.position.x + radius, rect.end.y + 0.5), Vector2(rect.end.x - radius, rect.end.y + 0.5), Color(1, 1, 1, 0.09), 1.0)
			return
		# The edge, with the shadow it casts, then the face on top of it.
		flat.bg_color = Color(fill.darkened(0.42), fill.a)
		flat.shadow_color = Color(0, 0, 0, 0.5)
		flat.shadow_size = 3 + height * 2
		flat.shadow_offset = Vector2(0, height)
		var body := Rect2(rect.position + Vector2(0, sink), rect.size - Vector2(0, sink))
		flat.draw(canvas, body)
		var face := Rect2(body.position, body.size - Vector2(0, height))
		flat.shadow_size = 0
		flat.bg_color = fill
		flat.border_color = border
		flat.set_border_width_all(border_width)
		flat.draw(canvas, face)
		var inside := face.grow(-border_width)
		_shade(canvas, inside, Color(1, 1, 1, 0.075), minf(inside.size.y, 90.0))
		RenderingServer.canvas_item_add_line(canvas, inside.position + Vector2(radius, 0.5), Vector2(inside.end.x - radius, inside.position.y + 0.5), Color(1, 1, 1, 0.22), 1.0)


	## A band across the top that fades out downwards.
	func _shade(canvas: RID, rect: Rect2, colour: Color, deep: float) -> void:
		if rect.size.x <= 2.0 or rect.size.y <= 2.0:
			return
		var low := rect.position.y + minf(deep, rect.size.y)
		var none := Color(colour, 0.0)
		var corners := PackedVector2Array([rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), Vector2(rect.end.x - 1, low), Vector2(rect.position.x + 1, low)])
		RenderingServer.canvas_item_add_polygon(canvas, corners, PackedColorArray([colour, colour, none, none]))


static func vbox(parent: Node, gap: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	parent.add_child(v)
	return v


static func hbox(parent: Node, gap: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	parent.add_child(h)
	return h


static func spacer(parent: Node, height: int = 0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	if height == 0:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(c)
	return c


static func rule(parent: Node) -> HSeparator:
	var h := HSeparator.new()
	var line := StyleBoxLine.new()
	line.color = BORDER
	line.thickness = 1
	h.add_theme_stylebox_override("separator", line)
	parent.add_child(h)
	return h


static func _button_styles(b: Button, fill: Color, hover: Color, border: Color, text_color: Color) -> void:
	b.add_theme_stylebox_override("normal", raised(fill, border, 11, 4))
	b.add_theme_stylebox_override("hover", raised(hover, border.lightened(0.15), 11, 4))
	# Pressing it pushes it down, and its text with it.
	var pressed := raised(fill.darkened(0.08), border, 11, 1)
	pressed.sink = 3
	pressed.content_margin_top = 14
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", raised(fill, LIME if fill != LIME else TEXT, 11, 4))
	b.add_theme_stylebox_override("disabled", sunken(fill.darkened(0.3) if fill != LIME else PANEL, BORDER, 12))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, text_color)
	b.add_theme_color_override("font_disabled_color", DIM)
	b.add_theme_font_size_override("font_size", BODY_SIZE)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, CONTROL_HEIGHT)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


## The bright lime call to action.
static func primary_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	_button_styles(b, LIME, LIME.lightened(0.18), LIME, Color("10150a"))
	b.pressed.connect(action)
	return b


## The quieter outlined button.
static func outline_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	_button_styles(b, INNER, PANEL.lightened(0.08), BORDER.lightened(0.25), TEXT)
	b.pressed.connect(action)
	return b


## A flat text button (Edit, back links).
static func link_button(text: String, color: Color, action: Callable, mono_style: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.add_theme_color_override("font_color", color)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", TEXT)
	b.add_theme_font_size_override("font_size", CAPTION_SIZE if mono_style else BODY_SIZE)
	if mono_style:
		b.add_theme_font_override("font", mono_font())
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(action)
	return b


## Dark fields: text boxes and drop-downs.
static func style_input(c: Control) -> void:
	for key in ["normal", "hover", "pressed", "focus", "read_only"]:
		if c is LineEdit and key == "pressed":
			continue
		c.add_theme_stylebox_override(key, sunken(INNER, LIME if key == "focus" else BORDER.lightened(0.15), 12))
	c.add_theme_color_override("font_color", TEXT)
	c.custom_minimum_size = Vector2(0, 44)
	if c is OptionButton:
		(c as OptionButton).alignment = HORIZONTAL_ALIGNMENT_LEFT
		c.add_theme_color_override("font_hover_color", TEXT)
		c.add_theme_color_override("font_pressed_color", TEXT)
		c.add_theme_color_override("font_focus_color", TEXT)
		c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


static func progress(value: float, maximum: float) -> ProgressBar:
	var p := ProgressBar.new()
	p.min_value = 0.0
	p.max_value = maxf(maximum, 1.0)
	p.value = minf(value, maximum)
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0, 6)
	p.add_theme_stylebox_override("background", box(Color("232c2f"), Color("232c2f"), 0, 3, 0))
	p.add_theme_stylebox_override("fill", box(LIME if value <= maximum else Color("ff7a5c"), LIME, 0, 3, 0))
	return p


static func background(parent: Control) -> void:
	var back := ColorRect.new()
	back.color = BG
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(back)


## Full-screen page: dark background and a scrolling column with the shared margins. Returns the
## column to add content to.
const PAGE_SIZE := Vector2(1280, 820)


## side: the gap at the page's left and right edges, before scaling (wide pages use less).
static func page(parent: Control, side: int = 72) -> VBoxContainer:
	background(parent)
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.clip_contents = true
	parent.add_child(holder)
	# The top bar and the page's title sit in their own part, always drawn at the same size, so every
	# screen's top matches. The rest of the page sits below and shrinks on its own if it's too tall.
	var top_margin := MarginContainer.new()
	for edge in ["left", "right"]:
		top_margin.add_theme_constant_override("margin_" + edge, side)
	top_margin.add_theme_constant_override("margin_top", 18)
	holder.add_child(top_margin)
	var top := VBoxContainer.new()
	top.name = "PageTop"
	top.add_theme_constant_override("separation", 10)
	top_margin.add_child(top)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 16)
	holder.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The bar's room is kept even when it isn't shown, so showing it doesn't re-wrap the text.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.clip_contents = false  # so panels at the edges keep their shadows
	margin.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	column.set_meta("top", top)
	scroll.add_child(column)
	# The layout is drawn for a window of at least PAGE_SIZE: smaller windows shrink it all by the
	# same amount, top and body. A body too tall for the room left under the top shrinks further, on
	# its own, so it fits without scrolling. Very short windows still scroll.
	#
	# A new scale changes the body's width, so text can wrap onto more or fewer lines and change the
	# height it was worked out from. Left alone that can flip back and forth for ever (it crashed the
	# garage), so the height only comes down for a clear difference, and never twice in a frame.
	var kept := {"tall": 0.0, "frame": -1}
	var fit := func() -> void:
		if not is_instance_valid(column) or not is_instance_valid(holder) or not holder.is_inside_tree():
			return  # the page was closed before a look again next frame
		var base := minf(1.0, minf(holder.size.x / PAGE_SIZE.x, holder.size.y / PAGE_SIZE.y))
		base = maxf(base, 0.55)
		top_margin.scale = Vector2(base, base)
		top_margin.size = Vector2(holder.size.x / base, 0)
		top_margin.position = Vector2.ZERO
		var top_tall := top_margin.get_combined_minimum_size().y * base
		# Wrapped text in the top only knows its height once laid out: if the top's height moved,
		# look again next frame so the body never sits over it.
		if absf(top_tall - float(kept.get("top", -1.0))) > 0.5:
			kept["top"] = top_tall
			var again_top: Callable = kept["fit"]
			if not holder.get_tree().process_frame.is_connected(again_top):
				holder.get_tree().process_frame.connect(again_top, CONNECT_ONE_SHOT)
		var room := maxf(holder.size.y - top_tall, 1.0)
		var tall := column.get_combined_minimum_size().y + 26.0
		var frame := Engine.get_process_frames()
		if tall < kept["tall"] and (frame == kept["frame"] or kept["tall"] - tall < 60.0):
			if frame == kept["frame"] and kept["tall"] - tall >= 60.0 and holder.is_inside_tree():
				# Held only because it already changed this frame: look again next frame, or a
				# moment's extra height (old rows not yet freed) would keep the page small.
				var again: Callable = kept["fit"]
				if not holder.get_tree().process_frame.is_connected(again):
					holder.get_tree().process_frame.connect(again, CONNECT_ONE_SHOT)
			tall = kept["tall"]
		elif tall != kept["tall"]:
			kept["tall"] = tall
			kept["frame"] = frame
		var factor := minf(base, room / tall)
		factor = maxf(factor, 0.55)
		# The same side margins as the top, on screen, whatever the body's scale.
		for edge in ["left", "right"]:
			margin.add_theme_constant_override("margin_" + edge, int(round(float(side) * base / factor)))
		margin.scale = Vector2(factor, factor)
		margin.position = Vector2(0, top_tall)
		margin.size = Vector2(holder.size.x, room) / factor
	kept["fit"] = fit
	holder.resized.connect(fit)
	column.minimum_size_changed.connect(func() -> void: fit.call_deferred())
	top.minimum_size_changed.connect(func() -> void: fit.call_deferred())
	fit.call_deferred()
	return column


## Where a page's top bar and title go: the page's own top part, or the column itself for a column
## that isn't a page's.
static func page_top(column: Control) -> Control:
	var top: Variant = column.get_meta("top", null)
	return top if top is Control else column


const FEEDBACK_URL := "https://forms.gle/j2zw3XkkHdHyG4zv8"
## The newest desktop release on GitHub (the browser game links to it).
const RELEASES_URL := "https://github.com/jacksonhcnz/animalmechcombatgame/releases/latest"


## The top bar: game name at the left, the pilot's name at the right, and the screen's own
## buttons (`buttons`, such as Main menu) just left of Feedback. `show_version` puts the game's
## version after the name. Returns the name field.
## show_pilot: the pilot name box, kept to the main menu.
static func header(page_column: VBoxContainer, buttons: Array = [], show_version: bool = false, show_pilot: bool = false) -> LineEdit:
	var column := page_top(page_column)
	var top := hbox(column, 0)
	var title := vbox(top, 4)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.set_meta("bar", title)  # page_title(..., true) puts the page's title here instead
	title.add_child(mono("A M C   /   Combat Systems"))
	var name_row := hbox(title, 12)
	var game_name := heading("Animal Mech Combat", CARD_TITLE_SIZE)
	# It shrinks to fit its width, so it needs room of its own beside the version.
	game_name.custom_minimum_size = Vector2(heading_font().get_string_size(game_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, CARD_TITLE_SIZE).x + 8.0, 0)
	name_row.add_child(game_name)
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	if show_version and version != "":
		var shown := mono("v" + version, DIM, CAPTION_SIZE)
		shown.name = "Version"
		shown.size_flags_vertical = Control.SIZE_SHRINK_END
		name_row.add_child(shown)
	for each: Variant in buttons:
		var b := each as Control
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# Every top-bar button is at least as wide as Feedback, so they line up as a set.
		b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, 140.0), maxf(b.custom_minimum_size.y, CONTROL_HEIGHT))
		top.add_child(b)
		var b_gap := Control.new()
		b_gap.custom_minimum_size = Vector2(12, 0)
		top.add_child(b_gap)
	var feedback := outline_button("Feedback", func() -> void: OS.shell_open(FEEDBACK_URL))
	feedback.custom_minimum_size = Vector2(140, 0)
	feedback.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(feedback)
	if not show_pilot:
		rule(column)
		return null
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(12, 0)
	top.add_child(gap)
	var pilot := panel(PANEL, BORDER, 12)
	pilot.custom_minimum_size = Vector2(200, 0)
	top.add_child(pilot)
	var inner := vbox(pilot, 2)
	inner.add_child(mono("Pilot name", DIM, CAPTION_SIZE))
	var row := hbox(inner, 4)
	GameSettings.load_settings()
	var edit := LineEdit.new()
	edit.text = LaunchConfig.player_name
	edit.max_length = 20
	edit.flat = true
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_color_override("font_color", TEXT)
	edit.add_theme_color_override("caret_color", LIME)
	edit.add_theme_font_size_override("font_size", BODY_SIZE)
	edit.text_changed.connect(func(t: String) -> void:
		LaunchConfig.player_name = t.strip_edges() if t.strip_edges() != "" else "Pilot"
		GameSettings.save_settings())
	row.add_child(edit)
	row.add_child(link_button("Edit", LIME, func() -> void:
		edit.grab_focus()
		edit.select_all()))
	rule(column)
	return edit


## A mech id as the name shown to the player.
static func mech_name(id: String) -> String:
	return id.capitalize()


## A title whose font shrinks until the text fits the width it is given.
class FitLabel:
	extends Label

	var base_size: int = 34


	func _init() -> void:
		resized.connect(_fit)


	func _fit() -> void:
		var font := get_theme_font("font")
		var fitted := base_size
		while fitted > 14 and size.x > 1.0 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fitted).x > size.x:
			fitted -= 2
		if get_theme_font_size("font_size") != fitted:
			add_theme_font_size_override("font_size", fitted)


## An on/off switch: a pill with a knob, and "On" / "Off" beside it.
class Toggle:
	extends HBoxContainer

	signal toggled(on: bool)
	var on: bool = false
	var _caption: Label
	var _pill: Control


	func _init(start_on: bool = false) -> void:
		on = start_on
		add_theme_constant_override("separation", 12)
		_caption = UiKit.mono("", UiKit.DIM, CAPTION_SIZE)
		_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(_caption)
		_pill = Control.new()
		_pill.custom_minimum_size = Vector2(48, 26)
		_pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_pill.draw.connect(_draw_pill)
		_pill.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				set_on(not on, true))
		add_child(_pill)
		_refresh()


	func set_on(value: bool, emit: bool = false) -> void:
		on = value
		_refresh()
		if emit:
			toggled.emit(on)


	func _refresh() -> void:
		_caption.text = "ON" if on else "OFF"
		_pill.queue_redraw()


	func _draw_pill() -> void:
		var h := _pill.size.y
		var track := StyleBoxFlat.new()
		track.bg_color = UiKit.LIME if on else Color("39454a")
		track.set_corner_radius_all(int(h / 2.0))
		_pill.draw_style_box(track, Rect2(Vector2.ZERO, _pill.size))
		var radius := (h - 6.0) / 2.0
		var centre_x := _pill.size.x - h / 2.0 if on else h / 2.0
		_pill.draw_circle(Vector2(centre_x, h / 2.0), radius, Color("10150a") if on else Color("c9d1d3"))


## A slider with the lime fill from the left and a small bar for a handle, plus a value label.
static func slider(value: float, low: float, high: float, step: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(240, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.add_theme_stylebox_override("slider", box(Color("2b3639"), Color("2b3639"), 0, 2, 0))
	s.add_theme_stylebox_override("grabber_area", box(LIME, LIME, 0, 2, 0))
	s.add_theme_stylebox_override("grabber_area_highlight", box(LIME, LIME, 0, 2, 0))
	var image := Image.create(8, 20, false, Image.FORMAT_RGBA8)
	image.fill(LIME)
	var texture := ImageTexture.create_from_image(image)
	s.add_theme_icon_override("grabber", texture)
	s.add_theme_icon_override("grabber_highlight", texture)
	s.add_theme_icon_override("grabber_disabled", texture)
	return s
