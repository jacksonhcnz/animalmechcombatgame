extends SceneTree
## The map editor and the maps it makes: placing, turning, layering, mirroring, erasing and undoing
## blocks; saving and opening a map; the world built from it (collision, the computer pilots' map,
## spawn pads); a practice match on it; and a client being sent the map by a server that has it.
## Run with:
##   godot --headless --path . --script tests/map_editor_test.gd

const PORT := 17791
const NAME := "Editor Test Arena"

var _checks := 0
var _failures := 0
var _pids: Array[int] = []


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	create_timer(200.0).timeout.connect(func() -> void:
		printerr("FAIL: map editor test timed out")
		_finish())
	_run()


func _finish() -> void:
	for pid in _pids:
		OS.kill(pid)
	MapStore.delete(MapStore.id_for(NAME))
	print("map_editor_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _run() -> void:
	InputSetup.ensure_actions()
	_check(BlockMap.validate_catalog().is_empty(), "the block catalog is valid: %s" % [BlockMap.validate_catalog()])
	_floors_and_ruins()
	_out_from_posts()
	_down_from_blocks()
	await _walks_off_a_bush()
	await process_frame
	var id: String = await _editing()
	await process_frame
	_world(id)
	await _match(id)
	await _sent_to_client(id)
	_finish()


## A map may give its own floor colours; the ruin and plant blocks are in the catalog.
func _floors_and_ruins() -> void:
	var map := BlockMap.new_map("floor_test", "Floor Test", 16)
	_check(BlockMap.floor_tones(map)[0] == Color(BlockMap.FLOOR_TONES[0]), "a map without floor colours has the grey floor")
	map["floor"] = ["#7d8a6a", "#84916f"]
	_check(BlockMap.floor_tones(map)[1] == Color("#84916f"), "a map's own floor colours are used")
	_check(BlockMap.validate(map, "map").is_empty(), "two floor colours are valid")
	map["floor"] = ["#7d8a6a"]
	_check(not BlockMap.validate(map, "map").is_empty(), "a floor needs two colours")
	_check(BlockMap.floor_tones(map)[0] == Color(BlockMap.FLOOR_TONES[0]), "bad floor colours fall back to grey")
	for kind in ["ruin_block", "ruin_wall", "window_wall", "window_wall_vines", "mossy_floor", "rubble", "dead_lamp", "crane", "fern", "bush", "tree", "big_tree", "vines", "grass"]:
		_check(not BlockMap.block_def(kind).is_empty(), "the catalog has the %s block" % kind)
	# A window wall lets shots through its window but not a walker through the wall.
	var wall := ["window_wall", 8, 0, 8, 0]
	var boxes := BlockMap.part_boxes(map, wall)
	var gap := false
	for y in [1.6, 2.2, 2.8]:
		var hit := false
		for box in boxes:
			if box.has_point(BlockMap.block_transform(map, wall).origin + Vector3(0, y, 0)):
				hit = true
		gap = gap or not hit
	_check(gap, "a window wall has an open window in its middle")
	# Ferns are only drawn: computer pilots walk through them; a bush is solid and they go round it.
	map["floor"] = ["#7d8a6a", "#84916f"]
	map["blocks"] = [["fern", 4, 0, 4, 0], ["bush", 10, 0, 10, 0]]
	var grid := BlockMap.rasterize(map)
	var fern := BlockMap.cell_centre(map, 4, 4)
	var bush := BlockMap.cell_centre(map, 10, 10)
	_check(not grid.blocked_at(fern.x, fern.z), "ferns don't block computer pilots")
	_check(grid.blocked_at(bush.x, bush.z), "a bush blocks computer pilots")
	var drawn := BlockMap.Geometry.new()
	BlockMap.add_block(drawn, map, ["fern", 4, 0, 4, 0])
	_check(not drawn.positions.is_empty() and drawn.faces.is_empty(), "ferns are drawn but have nothing to bump into")


## A mech pushed up against a post gets a route that leads away from it, whichever side it is on:
## the cell a post stands in joins none of its neighbours.
func _out_from_posts() -> void:
	for kind in ["dead_lamp", "light_pylon", "tree", "support"]:
		var map := BlockMap.new_map("post_test", "Post Test", 16)
		map["blocks"] = [[kind, 8, 0, 8, 0]]
		var nav := LevelNav.build(map)
		var post := BlockMap.cell_centre(map, 8, 8)
		var goal := BlockMap.cell_centre(map, 8, 2)
		for side: Vector3 in [Vector3(3, 0, 0), Vector3(-3, 0, 0), Vector3(0, 0, 3), Vector3(0, 0, -3)]:
			var from := post + side
			var route := nav.plan(from, goal)
			var off := not route.is_empty() and (route[0] - from).dot(side) >= 0.0 and Vector2(route[0].x - post.x, route[0].z - post.z).length() > 4.0
			_check(off, "a mech beside a %s (%s) is routed away from it: %s" % [kind, side, route.slice(0, 2)])
			_check(not route.is_empty() and route[-1].distance_to(goal) < 1.0, "and on to where it was going (%s, %s)" % [kind, side])
	# Shut in against a wall, it leaves by the open side.
	var walled := BlockMap.new_map("post_test", "Post Test", 16)
	walled["blocks"] = [["dead_lamp", 8, 0, 8, 0], ["tall_block", 9, 0, 7, 0], ["tall_block", 9, 0, 8, 0], ["tall_block", 9, 0, 9, 0]]
	var plan := LevelNav.build(walled).plan(BlockMap.cell_centre(walled, 8, 8) + Vector3(2.5, 0, 1), BlockMap.cell_centre(walled, 12, 2))
	_check(not plan.is_empty() and plan[0].distance_to(BlockMap.cell_centre(walled, 8, 9)) < 1.0, "between a lamp and a wall, the way out is along the wall: %s" % [plan.slice(0, 2)])


## A mech up on something with no ramp gets a route that steps down off it, on a side that is open.
func _down_from_blocks() -> void:
	var up := {"bush": 3.4, "half_wall": 3.4, "cube": 4.0}
	for kind: String in up:
		var map := BlockMap.new_map("drop_test", "Drop Test", 16)
		map["blocks"] = [[kind, 8, 0, 8, 0]]
		var nav := LevelNav.build(map)
		var start := BlockMap.cell_centre(map, 8, 8) + Vector3.UP * float(up[kind])
		var goal := BlockMap.cell_centre(map, 8, 2)
		if nav.spot_y[nav.locate(start)] < 1.0:
			continue  # too thin to stand on: no spot of its own
		var route := nav.plan(start, goal)
		_check(not route.is_empty() and route[0].y < 0.5 and route[-1].distance_to(goal) < 1.0, "a mech on a %s is routed down off it and on: %s" % [kind, route.slice(0, 2)])
		_check(nav.plan(goal, start).all(func(p: Vector3) -> bool: return p.y < 0.5), "but nothing is routed up onto a %s" % kind)
	# Walled in on three sides, it goes down the fourth, not through a wall.
	var walled := BlockMap.new_map("drop_test", "Drop Test", 16)
	walled["blocks"] = [["bush", 8, 0, 8, 0], ["tall_block", 8, 0, 7, 0], ["tall_block", 7, 0, 8, 0], ["tall_block", 9, 0, 8, 0]]
	var out := LevelNav.build(walled).plan(BlockMap.cell_centre(walled, 8, 8) + Vector3.UP * 3.4, BlockMap.cell_centre(walled, 8, 2))
	_check(not out.is_empty() and out[0].distance_to(BlockMap.cell_centre(walled, 8, 9)) < 1.0, "it steps down on the open side: %s" % [out.slice(0, 2)])
	# From the middle of a raised block it crosses the top first, and two steps down are two drops.
	var stacked := BlockMap.new_map("drop_test", "Drop Test", 16)
	var blocks := []
	for i in range(6, 11):
		for k in range(6, 11):
			blocks.append(["cube", i, 0, k, 0])
	blocks.append(["cube", 8, 1, 8, 0])
	stacked["blocks"] = blocks
	var down := LevelNav.build(stacked).plan(BlockMap.cell_centre(stacked, 8, 8) + Vector3.UP * 8.0, BlockMap.cell_centre(stacked, 8, 2))
	_check(down.size() > 3 and absf(down[0].y - 4.0) < 0.1 and down[-1].distance_to(BlockMap.cell_centre(stacked, 8, 2)) < 1.0, "down two levels, one at a time: %s" % [down])
	# Where there is a ramp, it is used: no jumping off a deck that can be walked off.
	blocks.append(["ramp", 8, 0, 11, 0])
	var ramped := LevelNav.build(stacked).plan(BlockMap.cell_centre(stacked, 8, 7) + Vector3.UP * 4.0, BlockMap.cell_centre(stacked, 8, 2))
	_check(ramped.any(func(p: Vector3) -> bool: return p.y > 0.5 and p.y < 3.5), "a raised block with a ramp is left by the ramp")


## The same for real: a computer pilot's raptor standing on a bush gets down and crosses the map.
func _walks_off_a_bush() -> void:
	await process_frame
	var map := BlockMap.new_map("drop_test", "Drop Test", 24)
	map["blocks"] = [["bush", 12, 0, 16, 0]]
	for side in 4:
		var world := Node3D.new()
		root.add_child(world)
		var grid := BlockMap.build(world, map)
		var bot := Mech.create("velociraptor", Ruleset.load_id("standard"))
		var enemy := Mech.create("lion", Ruleset.load_id("standard"))
		world.add_child(bot)
		world.add_child(enemy)
		bot.position = BlockMap.cell_centre(map, 12, 16) + Vector3.UP * 4.5
		bot.rotation.y = side * PI * 0.5
		enemy.position = BlockMap.cell_centre(map, 12, 2) + Vector3.UP * 3.0
		var pilot := AiPilot.new("hard")
		pilot.grid = grid
		var enemies: Array[Mech] = [enemy]
		var took := INF
		for i in 60 * 12:
			pilot.think(bot, enemies, 1.0 / 60.0)
			await physics_frame
			if bot.is_on_floor() and bot.global_position.y < 1.0:
				took = i / 60.0
				break
		_check(took < 8.0, "a raptor on a bush, facing %d degrees, gets down by itself (%.1f s, at %s)" % [side * 90, took, bot.global_position])
		world.queue_free()
		await process_frame


## Builds a small map in the editor and saves it. Returns its id.
func _editing() -> String:
	var editor: MapEditor = load("res://scenes/map_editor.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.new_map(NAME, 32, "square")
	var map := editor.map_def
	_check(BlockMap.grid_size(map) == Vector2i(32, 32), "a new map is 32 × 32 cells")

	# Mirror on: a block placed at one end is placed again at the other, turned to match.
	editor.mirror = true
	_check(editor.place(["spawn_north", 14, 0, 1, 0]), "a north spawn pad goes down")
	_check(_has(map, ["spawn_south", 14, 0, 28, 2]), "mirror puts the south spawn pad at the other end: %s" % [map["blocks"]])
	_check(editor.place(["ramp", 4, 0, 6, 0]) and _has(map, ["ramp", 4, 0, 24, 2]), "a ramp is mirrored, facing the other way")
	_check(editor.place(["container", 8, 0, 10, 1]) and _has(map, ["container", 8, 0, 20, 1]), "a turned container is mirrored")
	_check(BlockMap.footprint("container", 1) == Vector3i(1, 1, 2), "turning a container swaps its footprint")
	# Blocks cannot overlap, go off the map or have a mirror that lands on themselves.
	_check(not editor.place(["cube", 8, 0, 11, 0]), "a block cannot go where another stands")
	_check(not editor.place(["container", 31, 0, 5, 0]), "a block hanging off the map is refused")
	_check(not editor.place(["gate", 26, 0, 14, 1]), "a block whose mirror would overlap it is refused")
	editor.mirror = false
	_check(editor.place(["gate", 26, 0, 14, 1]), "with mirror off, the same block goes down once")
	editor.mirror = true
	_check(editor.place(["pillbox", 2, 0, 15, 0]) and _count(map, "pillbox") == 1, "a block that is its own mirror, across the middle, goes down once")
	editor.mirror = true
	# Layers: a support and a deck on top of it, stacked.
	_check(editor.place(["support", 20, 0, 12, 0]) and editor.place(["deck", 20, 1, 12, 0]), "a deck can stand on a support, a layer up")
	editor.place(["deck", 24, 1, 12, 0])
	_check(not editor.place(["spawn_north", 2, 1, 2, 0]), "a spawn pad must stand on the floor")
	editor.place(["half_wall", 16, 0, 8, 0])
	var count: int = map["blocks"].size()
	# Erasing takes the mirror too; undo puts both back; redo takes them again.
	editor.erase(["half_wall", 16, 0, 8, 0])
	_check(map["blocks"].size() == count - 2, "erasing with mirror on takes both halves")
	editor.undo()
	_check(map["blocks"].size() == count and _has(map, ["half_wall", 16, 0, 8, 0]), "undo brings them back")
	editor.redo()
	_check(map["blocks"].size() == count - 2, "redo erases them again")
	editor.undo()
	# Picking the cell under the mouse centres a 2 × 2 block on it.
	editor.select("pillbox")
	editor.turn = 0
	var at := editor.block_at(BlockMap.cell_centre(map, 6, 14))
	_check(at[1] == 6 and at[3] == 14, "the ghost sits on the cell under the mouse (%s)" % [at])

	_check(BlockMap.play_problems(map.duplicate(true)).is_empty(), "the map is ready to play: %s" % [BlockMap.play_problems(map.duplicate(true))])
	editor._name_edit.text = NAME
	_check(editor.save(), "the map saves")
	var id := MapStore.id_for(NAME)
	_check(id == "custom_editor_test_arena", "its id comes from its name (%s)" % id)
	_check(MapStore.ids().has(id), "it is listed with the saved maps")
	var saved := GameData.read_json(MapStore.path_for(id))
	_check(saved.get("blocks", []).size() == map["blocks"].size(), "every block is in the file")
	_check(saved["spawns"]["north"]["points"].size() == 4 and saved["spawns"]["south"]["points"].size() == 4, "the spawn pads give four spawn points each")
	editor.new_map("Scratch", 48, "round")
	editor.open_map(id)
	_check(editor.map_def["blocks"].size() == map["blocks"].size() and editor.map_def["name"] == NAME, "opening the map brings it all back")
	editor.queue_free()
	return id


func _has(map: Dictionary, block: Array) -> bool:
	return map["blocks"].has(block)


func _count(map: Dictionary, kind: String) -> int:
	var n := 0
	for block: Array in map["blocks"]:
		n += int(block[0] == kind)
	return n


## The world built from the saved map, as the game builds it.
func _world(id: String) -> void:
	_check(Canyon.validate(id).is_empty(), "the game accepts the map: %s" % [Canyon.validate(id)])
	var def := GameData.get_entry("maps", id)
	var grid := Canyon.grid_for(def)
	var box := BlockMap.block_transform(def, ["container", 8, 0, 10, 1]).origin
	_check(grid.blocked_at(box.x, box.z), "computer pilots go round a container")
	var deck := BlockMap.block_transform(def, ["deck", 24, 1, 12, 0]).origin
	_check(not grid.blocked_at(deck.x, deck.z), "and walk under a deck a layer up")
	var pad := BlockMap.block_transform(def, ["spawn_north", 14, 0, 1, 0]).origin
	_check(not grid.blocked_at(pad.x, pad.z), "a spawn pad is open floor")
	var holder := Node3D.new()
	root.add_child(holder)
	Arena.build_canyon(holder, id)
	_check(holder.find_child("Blocks", true, false) is StaticBody3D, "the blocks are built, solid")
	_check(def.get("altitude_limit", 0) == Arena.MATCH_ALTITUDE_LIMIT, "a square map keeps the usual flight ceiling")
	var round := BlockMap.new_map("custom_round_check", "Round", 48, "round")
	_check(BlockMap.dome_height(round) > 90.0 and float(round["altitude_limit"]) < BlockMap.dome_height(round), "a round map's flyers stay under its dome")
	_check(not BlockMap.fits(round, ["cube", 0, 0, 0, 0]) and BlockMap.fits(round, ["cube", 24, 0, 24, 0]), "a round map has no floor in its corners")
	holder.queue_free()
	# The biggest size is as big as Crater Town, and builds.
	var biggest: int = MapEditor.SIZES[-1]
	var huge := BlockMap.new_map("custom_huge_check", "Huge", biggest, "square")
	_check(absf(biggest * BlockMap.cell() - float(GameData.get_entry("maps", "crater_town")["size"][0])) < 2.0 * BlockMap.cell(), "the largest editor map is Crater Town's size (%d m)" % int(biggest * BlockMap.cell()))
	var middle := biggest / 2
	huge["blocks"] = [["spawn_north", middle, 0, 1, 0], ["spawn_south", middle, 0, biggest - 4, 0], ["container", middle - 20, 0, middle, 1]]
	BlockMap.finish(huge)
	_check(BlockMap.validate(huge, "huge").is_empty(), "and it passes the game's checks: %s" % [BlockMap.validate(huge, "huge")])
	var started := Time.get_ticks_msec()
	var big_holder := Node3D.new()
	root.add_child(big_holder)
	BlockMap.build(big_holder, huge)
	var took := Time.get_ticks_msec() - started
	_check(took < 5000, "and builds in good time (%d ms)" % took)
	big_holder.queue_free()
	_levels()


## Computer pilots find their way up ramps onto raised blocks, and never up a ramp's side.
func _levels() -> void:
	var def := BlockMap.new_map("custom_levels_check", "Levels", 32, "square")
	var blocks := []
	for i in range(10, 13):
		for k in range(10, 13):
			blocks.append(["cube", i, 0, k, 0])
	blocks.append(["ramp", 11, 0, 13, 0])  # two cells along z, its high end against the blocks
	blocks.append(["gate", 20, 0, 16, 0])  # its opening is 6.2 m high
	def["blocks"] = blocks
	var nav := LevelNav.build(def)
	var floor_at := nav.centre(20 * 32 + 11, 0.0)
	var top_at := nav.centre(11 * 32 + 11, 4.0)
	var route := nav.plan(floor_at, top_at)
	_check(not route.is_empty() and absf(route[-1].y - 4.0) < 0.1, "a route climbs onto the raised blocks (%d points)" % route.size())
	var by_ramp := false
	for p in route:
		if p.y > 0.5 and p.y < 3.5:
			by_ramp = true
	_check(by_ramp, "by way of the ramp")
	var ramp_low := nav.spot_near(14 * 32 + 11, 1.0, 0.5)
	var beside := nav.spot_near(14 * 32 + 10, 0.0, 0.5)
	_check(ramp_low >= 0 and beside >= 0 and not nav.links[beside].has(ramp_low), "but not up the side of the ramp")
	var below_gate := nav.spot_near(15 * 32 + 21, 0.0, 0.5)
	var past_gate := nav.spot_near(17 * 32 + 21, 0.0, 0.5)
	var through := nav.plan(nav.spot_position(below_gate), nav.spot_position(past_gate))
	_check(through.size() <= 3, "a lion walks through a gate (%d points)" % through.size())
	var tall := nav.for_height(7.2)
	var round_gate := tall.plan(tall.spot_position(tall.spot_near(15 * 32 + 21, 0.0, 0.5)), tall.spot_position(tall.spot_near(17 * 32 + 21, 0.0, 0.5)))
	_check(round_gate.size() > 3, "but a raptor, too tall for it, goes round (%d points)" % round_gate.size())


## A practice match on the map: the teams start on their pads, a mech can stand on a deck, and
## the computer pilot comes to fight.
func _match(id: String) -> void:
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.ruleset_id = "practice_match"
	LaunchConfig.team_size = 1
	LaunchConfig.bot_level = "hard"
	LaunchConfig.map = id
	LaunchConfig.mech_id = "lion"
	LaunchConfig.loadout = {}
	var scene := MatchScene.new()
	root.add_child(scene)
	for i in 30:
		await process_frame
	var session: NetSession = scene.session
	_check(session.rules.map == id, "a practice match runs on the map")
	_check(scene.find_child("Blocks", true, false) != null, "the match builds the blocks")
	session.press_ready()
	for i in 60 * 8:
		await physics_frame
		if session.phase == NetSession.Phase.ACTIVE:
			break
	_check(session.phase == NetSession.Phase.ACTIVE, "the round begins")
	var me: NetSession.Slot = session._slots[1]
	var bot: NetSession.Slot
	for slot: NetSession.Slot in session._slots.values():
		if slot.pilot != null:
			bot = slot
	if bot == null or me.mech == null or bot.mech == null:
		_check(false, "both pilots are in")
		scene.queue_free()
		return
	var def := GameData.get_entry("maps", id)
	var north := BlockMap.block_transform(def, ["spawn_north", 14, 0, 1, 0]).origin
	var south := BlockMap.block_transform(def, ["spawn_south", 14, 0, 28, 2]).origin
	var mine := me.mech.global_position
	var theirs := bot.mech.global_position
	var on_pads := (Vector2(mine.x, mine.z).distance_to(Vector2(north.x, north.z)) < 14.0 and Vector2(theirs.x, theirs.z).distance_to(Vector2(south.x, south.z)) < 14.0) \
			or (Vector2(mine.x, mine.z).distance_to(Vector2(south.x, south.z)) < 14.0 and Vector2(theirs.x, theirs.z).distance_to(Vector2(north.x, north.z)) < 14.0)
	_check(on_pads, "the teams start on their spawn pads (%s, %s)" % [mine, theirs])
	# Put the player on top of the deck: it holds them up.
	var deck := BlockMap.block_transform(def, ["deck", 20, 1, 12, 0]).origin
	me.mech.global_position = Vector3(deck.x, 9.0, deck.z)
	me.mech.velocity = Vector3.ZERO
	for i in 90:
		await physics_frame
	_check(absf(me.mech.global_position.y - 8.0) < 1.0, "a mech stands on a deck (at %.1f m)" % me.mech.global_position.y)
	# The computer pilot leaves its pad and comes across the map to fight.
	var bot_start := theirs
	var furthest := 0.0
	for i in 60 * 20:
		await physics_frame
		if bot.mech != null and is_instance_valid(bot.mech):
			furthest = maxf(furthest, Vector2(bot.mech.global_position.x - bot_start.x, bot.mech.global_position.z - bot_start.z).length())
		if furthest > 40.0:
			break
	_check(furthest > 40.0, "the computer pilot comes off its pad to fight (%.0f m)" % furthest)
	session.stop()
	scene.queue_free()
	await process_frame


## A server with the map sends it to a client that does not have it.
func _sent_to_client(id: String) -> void:
	_pids.append(OS.create_process(OS.get_executable_path(), PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--", "--server", "--port=%d" % PORT, "--ruleset=standard", "--map=%s" % id, "--server-name=Editor test"])))
	await create_timer(3.5).timeout
	# The client's own copy is gone: it must come from the server.
	var saved := FileAccess.get_file_as_string(MapStore.path_for(id))
	MapStore.delete(id)
	_check(GameData.get_entry("maps", id).is_empty(), "this side no longer has the map")
	var scene := Node3D.new()
	scene.name = "MatchScene"
	root.add_child(scene)
	var mechs := Node3D.new()
	scene.add_child(mechs)
	var hud := Hud.new()
	scene.add_child(hud)
	var session := NetSession.new()
	session.name = "NetSession"
	session.mechs_root = mechs
	session.hud = hud
	session.controller = PlayerController.new()
	scene.add_child(session)
	var built := [false]
	session.world_ready.connect(func(rules: Ruleset) -> void:
		Arena.build_canyon(scene, rules.map)
		built[0] = scene.find_child("Blocks", true, false) != null)
	var joined := [false]
	session.joined.connect(func() -> void: joined[0] = true)
	session.start_client("127.0.0.1", PORT, "Tester", "lion")
	var waited := 0.0
	while not joined[0] and waited < 8.0:
		await create_timer(0.1).timeout
		waited += 0.1
	_check(joined[0], "a client joins the server running the custom map")
	_check(session.rules != null and session.rules.map == id, "the client is told the map")
	_check(built[0], "the client builds the map the server sent")
	_check(GameData.get_entry("maps", id).get("blocks", []).size() > 10, "the client has the server's blocks")
	session.stop()
	_check(GameData.get_entry("maps", id).is_empty(), "the sent map is forgotten after the match")
	scene.queue_free()
	session.controller.free()
	# Put the file back for _finish to delete, as if nothing happened.
	DirAccess.make_dir_recursive_absolute(MapStore.DIR)
	var file := FileAccess.open(MapStore.path_for(id), FileAccess.WRITE)
	file.store_string(saved)
	file.close()
	await process_frame
