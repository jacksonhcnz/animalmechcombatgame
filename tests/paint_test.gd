extends SceneTree
## Paint: a mech's three colours (PaintScheme), saved per mech, worn everywhere; teams aren't
## painted, teammates are marked on the HUD instead.

var _failed := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	_go()


func _go() -> void:
	# Schemes.
	_check(PaintScheme.parse("#3fae6a,#f2f2ee,#2b2f33") == {"primary": "#3fae6a", "accent": "#f2f2ee", "dark": "#2b2f33"}, "a scheme is body, trim and detail")
	var old := PaintScheme.parse("#3fae6a")
	_check(old["primary"] == "#3fae6a" and old["accent"] == "" and Color.html(old["dark"]).v < Color.html("#3fae6a").v, "an old single colour paints the body, with a darker detail")
	_check(PaintScheme.make({"accent": "#ff0000"}) == ",#ff0000," and PaintScheme.parse(",#ff0000,")["primary"] == "", "a colour can be left as the mech's own")
	_check(PaintScheme.clean("junk") == "" and PaintScheme.clean("#zzzzzz,#12,") == "" and PaintScheme.clean("#3FAE6A,,") == "#3fae6a,,", "junk is dropped, colours are tidied")
	_check(PaintScheme.clean("#3fae6a,#f2f2ee,#2b2f33").left(7) == "#3fae6a", "the body colour comes first, for older games")
	var shown := PaintScheme.shown("lion", ",#ff0000,")
	_check(shown["primary"] == GameData.get_entry("mechs", "lion")["palette"]["primary"] and shown["accent"] == "#ff0000", "what a scheme shows on a mech")

	# On a mech.
	var rules := Ruleset.load_id("standard")
	var plain := Mech.create("lion", rules)
	var green := Mech.create("lion", rules, {}, "#3fae6a,#f2f2ee,#2b2f33")
	var junk := Mech.create("lion", rules, {}, "not a colour")
	_check(plain.def["palette"]["primary"] == GameData.get_entry("mechs", "lion")["palette"]["primary"], "no paint keeps the mech's own colours")
	_check(green.def["palette"] == {"primary": "#3fae6a", "accent": "#f2f2ee", "dark": "#2b2f33"}, "the scheme paints all three tones")
	_check(junk.def["palette"]["primary"] == plain.def["palette"]["primary"], "an invalid scheme is ignored")
	_check(GameData.get_entry("mechs", "lion")["palette"]["primary"] == "#c99a3a", "shared mech data is not changed")
	plain.free()
	green.free()
	junk.free()

	# In a match: the pilot's own scheme for the mech they fly, in team matches too.
	var session := NetSession.new()
	root.add_child(session)
	session.rules = Ruleset.load_id("practice_match")
	var slot := NetSession.Slot.new()
	slot.team = 1
	slot.mech_id = "lion"
	slot.paint = "#3fae6a"
	_check(session._paint_for(slot) == "#3fae6a,,#2c7a4a" or session._paint_for(slot).begins_with("#3fae6a"), "a team match keeps the pilot's colour (no red and blue)")
	slot.paints = session._clean_paints({"lion": "#e0c43a,#2b2f33,#7a4a26", "velociraptor": "#8e5bd6,,", "dragon": "#ffffff,,", "pterodactyl": "junk"})
	_check(slot.paints.keys().size() == 2, "a joining pilot's schemes: known mechs, valid schemes")
	_check(session._paint_for(slot) == "#e0c43a,#2b2f33,#7a4a26", "the scheme for the mech they fly")
	slot.mech_id = "velociraptor"
	_check(session._paint_for(slot) == "#8e5bd6,,", "and another when they change mech")
	slot.mech_id = "pterodactyl"
	slot.paint = "junk"
	_check(session._paint_for(slot) == "", "no scheme: the mech's own colours")
	session.free()

	# Saved per mech; the old single colour carries over.
	LoadoutStore.paint_path = "user://paint_test.json"
	LoadoutStore.old_paint_path = "user://paint_test_old.txt"
	for file in [LoadoutStore.paint_path, LoadoutStore.old_paint_path]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)
	var f := FileAccess.open(LoadoutStore.old_paint_path, FileAccess.WRITE)
	f.store_string("#8e5bd6")
	f.close()
	LoadoutStore.reset()
	_check(LoadoutStore.paint("lion").begins_with("#8e5bd6") and LoadoutStore.paint("pterodactyl").begins_with("#8e5bd6"), "an old single colour paints every mech")
	LoadoutStore.set_paint("lion", "#3fae6a,#f2f2ee,#2b2f33")
	LoadoutStore.reset()
	_check(LoadoutStore.paint("lion") == "#3fae6a,#f2f2ee,#2b2f33" and LoadoutStore.paint("pterodactyl").begins_with("#8e5bd6"), "each mech's scheme is saved")
	LoadoutStore.set_paint("lion", "")
	_check(LoadoutStore.paint("lion") == "" and not LoadoutStore.paints().has("lion"), "factory colours clear it")

	# The paint panel.
	var panel := PaintPanel.new("velociraptor")
	root.add_child(panel)
	await process_frame
	(panel.find_child("Swatch_accent_d8443a", true, false) as Button).pressed.emit()
	await process_frame
	var scheme := PaintScheme.parse(LoadoutStore.paint("velociraptor"))
	_check(scheme["accent"] == "#d8443a" and scheme["primary"] != "", "picking a trim swatch paints the trim and fixes the others")
	(panel.find_child("FactoryColours", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(LoadoutStore.paint("velociraptor") == "", "and factory colours puts it back")
	# The custom colour picker: closing its popup used to free the picker mid-close and crash.
	for round in 2:
		var picker := panel.find_child("Custom_dark", true, false) as ColorPickerButton
		picker.get_popup().popup_centered()
		await process_frame
		picker.color = Color(0.1, 0.4 + 0.3 * round, 0.2)
		picker.get_popup().hide()
		for i in 3:
			await process_frame
	_check(PaintScheme.parse(LoadoutStore.paint("velociraptor"))["dark"] == "#" + Color(0.1, 0.7, 0.2).to_html(false), "a custom colour from the picker, twice over, without a crash")
	panel.free()
	for file in [LoadoutStore.paint_path, LoadoutStore.old_paint_path]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)

	# Teammates are marked, enemies aren't.
	var me := Mech.create("lion", rules)
	var mate := Mech.create("velociraptor", rules)
	var enemy := Mech.create("lion", rules)
	me.team = 1
	mate.team = 1
	mate.pilot_name = "Rook"
	enemy.team = 2
	for m in [me, mate, enemy]:
		root.add_child(m)
	var marked := AllyMarkers.teammates_of(me)
	_check(marked.size() == 1 and marked[0] == mate, "only teammates get a marker")
	_check(AllyMarkers.marker_point(mate).y > mate.global_position.y + 7.0, "it sits above the mech's body")
	var markers := AllyMarkers.new()
	root.add_child(markers)
	var camera := Camera3D.new()
	root.add_child(camera)
	mate.global_position = Vector3(0, 0, -30)
	camera.global_position = Vector3(0, 6, 10)
	camera.look_at(Vector3(0, 6, -30))
	markers.refresh(me, camera, func(p: Vector2) -> Vector2: return p)
	_check(markers.marks().size() == 1 and markers.marks()[0]["name"] == "Rook", "with the pilot's name")
	for n in [me, mate, enemy, markers, camera]:
		n.free()
	print("paint_test: %d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)
