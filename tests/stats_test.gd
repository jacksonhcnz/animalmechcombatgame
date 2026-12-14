extends SceneTree
## Player stats: your own stats kept on your PC (counts, games by format, wins, saving, bad files,
## reset), ranking with minimums, what a match server counts and sends to each pilot's game without
## keeping anything itself (kills on enemies, deaths, one shot per trigger pull, one hit per shot,
## games and wins at the end, no computer pilots), stats going with you when you join and shown to
## everyone on the server, no stats on the server's web page, and the two screens. Run with:
##   godot --headless --path . --script tests/stats_test.gd

var _checks := 0
var _failures := 0
var _file := "user://stats_test/stats.json"


func _initialize() -> void:
	OldWeapons.use()
	create_timer(90.0).timeout.connect(func() -> void:
		printerr("FAIL: stats test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _fresh() -> void:
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)
	StatsStore.reset()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_file.get_base_dir())
	StatsStore.path = _file
	_fresh()
	_mine()
	_ranking()
	_fresh()
	await _match()
	_web()
	await _screens()
	_fresh()
	print("stats_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _mine() -> void:
	_check(StatsStore.mine() == StatsStore.blank(), "no stats to start with")
	StatsStore.add("kills", 3)
	StatsStore.add("deaths")
	StatsStore.add("shots", 10)
	StatsStore.add("hits", 4)
	StatsStore.add_game("1v1", true)
	StatsStore.add_game("2v2", false)
	StatsStore.apply({"games": {"ffa": 1}, "wins": {"ffa": 1}, "kills": 1})
	var me := StatsStore.mine()
	_check(me["kills"] == 4 and me["deaths"] == 1 and me["shots"] == 10 and me["hits"] == 4, "kills, deaths, shots and hits add up")
	_check(StatsStore.kd(me) == 4.0 and is_equal_approx(StatsStore.accuracy(me), 0.4), "K/D 4.00, accuracy 40%")
	_check(StatsStore.games_in(me, "1v1") == 1 and StatsStore.games_in(me, "2v2") == 1 and StatsStore.games_in(me, "other") == 1 and StatsStore.total_games(me) == 3, "games by format, free-for-all under Other")
	_check(StatsStore.games_in(me, "1v1", "wins") == 1 and StatsStore.total_wins(me) == 2, "wins by format")
	_check(StatsStore.save() and FileAccess.file_exists(_file), "saved on this PC")
	StatsStore.reset()
	_check(StatsStore.mine() == me, "and read back")
	var file := FileAccess.open(_file, FileAccess.WRITE)
	file.store_string('{"kills": "lots", "deaths": -4, "shots": 12.0, "games": {"1v1": 2, "2v2": "x", "3v3": -1}, "wins": [], "cheat": 99}')
	file.close()
	StatsStore.reset()
	me = StatsStore.mine()
	_check(me["kills"] == 0 and me["deaths"] == 0 and me["shots"] == 12 and me["games"] == {"1v1": 2} and me["wins"] == {} and not me.has("cheat"), "a broken or edited file is made safe (%s)" % me)
	var odd := StatsStore.clean_record({"shots": 5, "hits": 50, "games": {"1v1": 2}, "wins": {"1v1": 9, "3v3": 4}})
	_check(odd["hits"] == 5 and odd["wins"] == {"1v1": 2}, "no more hits than shots, or wins than games (%s)" % odd)
	StatsStore.wipe()
	_check(StatsStore.mine() == StatsStore.blank(), "reset clears them")


func _ranking() -> void:
	var rows := [
		{"name": "Ace", "kills": 30, "deaths": 10, "shots": 200, "hits": 80, "games": {"1v1": 5}, "wins": {"1v1": 4}},
		{"name": "Bo", "kills": 50, "deaths": 25, "shots": 300, "hits": 60, "games": {"2v2": 6}, "wins": {}},
		{"name": "Cal", "kills": 9, "deaths": 1, "shots": 10, "hits": 9, "games": {"1v1": 1}, "wins": {"1v1": 1}},
		{"name": "Di", "kills": 20, "deaths": 10, "shots": 100, "hits": 50, "games": {"3v3": 3}, "wins": {"3v3": 3}},
	]
	var by_kd := StatsStore.ranked(rows, "kd")
	_check(by_kd[0][1]["name"] == "Ace" and by_kd[0][0] == 1, "Ace tops K/D at 3.00")
	_check(by_kd[1][0] == 2 and by_kd[2][0] == 2 and by_kd[1][1]["name"] == "Bo", "Bo and Di share second at 2.00, more games first")
	_check(by_kd[3][0] == 0 and by_kd[3][1]["name"] == "Cal", "one game isn't enough to be ranked by K/D")
	_check(StatsStore.ranked(rows, "kills")[0][1]["name"] == "Bo", "kills rank everyone")
	var by_accuracy := StatsStore.ranked(rows, "accuracy")
	_check(by_accuracy[0][1]["name"] == "Di" and by_accuracy[3][0] == 0, "accuracy: Di 50%, Cal unranked")
	_check(StatsStore.ranked(rows, "win_rate")[0][1]["name"] == "Di", "win rate: Di 100%")


func _match() -> void:
	var world := Node3D.new()
	root.add_child(world)
	Arena.build_canyon(world, "mesa_basin")
	var mechs := Node3D.new()
	world.add_child(mechs)
	var session := NetSession.new()
	session.mechs_root = mechs
	session.hud = Hud.new()
	world.add_child(session.hud)
	session.controller = PlayerController.new()
	world.add_child(session.controller)
	world.add_child(session)
	await process_frame
	StatsStore.apply({"kills": 7, "games": {"2v2": 2}})
	StatsStore.save()
	_check(session.start_server(17998, "standard_match", "Sydney 1", 8, {"name": "Host", "mech": "lion", "loadout": {}}, "mesa_basin") == OK, "a listen server starts, with this PC's pilot")
	var host: NetSession.Slot = session._slots[1]
	_check(host.is_local and host.stats["kills"] == 7, "the host's own stats go on the board")
	var b := session._add_slot(2, "Bob", "velociraptor")
	var c := session._add_slot(3, "Cy", "lion")
	var d := session._add_slot(4, "Bot Dusk", "lion")
	d.pilot = AiPilot.new()
	# What Bob's game sent when joining (cleaned as the server cleans it).
	b.stats = StatsStore.clean_record({"kills": 40, "deaths": 20, "shots": 500, "hits": 200, "games": {"1v1": 9}, "wins": {"1v1": 6}, "junk": 1})
	_check(b.stats["kills"] == 40 and not b.stats.has("junk"), "a joining pilot's stats are cleaned")
	_check(host.team == 1 and b.team == 2 and c.team == 1 and d.team == 2 and session.match_format() == "2v2", "two a side is 2v2")
	session._server_tick(0.1)
	session._server_tick(NetProtocol.PICK_TIME + 0.1)
	_check(session.phase == NetSession.Phase.ACTIVE, "the match is on")

	# Bob shoots: counted for Bob's game, and nothing saved on this PC for him.
	DirAccess.remove_absolute(_file)
	var shot := b.mech.begin_shot()
	b.mech.note_hit(shot, host.mech)
	_check(b.stats_pending.get("shots", 0) == 1 and b.stats_pending.get("hits", 0) == 1 and b.stats["shots"] == 501, "Bob's shot and hit are saved up for his game, and shown on the board")
	session._send_stats()
	_check(b.stats_pending.is_empty() and not FileAccess.file_exists(_file), "sent to his game; the server keeps no file of it")
	# The host shoots a three-pellet shot: one shot; two pellets on Bob are one hit; one on Cy (a teammate) is none.
	shot = host.mech.begin_shot()
	host.mech.note_hit(shot, b.mech)
	host.mech.note_hit(shot, b.mech)
	host.mech.note_hit(shot, c.mech)
	host.mech.begin_shot()
	host.mech.note_hit(host.mech.current_shot, c.mech)
	var me := StatsStore.mine()
	_check(me["shots"] == 2 and me["hits"] == 1, "the host's two trigger pulls and one hit go straight into this PC's stats (%s)" % me)
	# A rocket that blows up on Bob and catches Bot Dusk: one shot, one hit.
	var rocket_def := GameData.get_entry("weapons", "rocket_pod")
	host.mech.begin_shot()
	var rocket := Projectile.fire(rocket_def, b.mech.global_position + Vector3(0, 6, 0), b.mech.global_position, host.mech, 1.0)
	rocket.authoritative = true
	world.add_child(rocket)
	d.mech.global_position = b.mech.global_position + Vector3(3, 0, 0)
	rocket.global_position = b.mech.global_position + Vector3(0, 2, 0)
	var torso: Node = null
	for node in b.mech.find_children("*", "", true, false):
		if node.has_meta("part_id") and node.get_meta("part_id") == "torso":
			torso = node
	rocket._impact(torso)
	me = StatsStore.mine()
	_check(me["shots"] == 3 and me["hits"] == 2, "a rocket hurting two enemies is one shot, one hit")
	var before := int(StatsStore.mine()["shots"])
	for weapon in host.mech.weapons:
		if weapon.is_melee():
			host.mech._fire(weapon)
	_check(int(StatsStore.mine()["shots"]) == before, "melee isn't counted for accuracy")

	# The host kills Bob; Cy kills the host (a teammate, with friendly fire on: no kill, but a death).
	b.mech.take_hit("torso", 100000.0, host.mech, "autocannon")
	b.mech.take_hit("head", 100000.0, host.mech, "autocannon")
	_check(StatsStore.mine()["kills"] == 8 and b.stats_pending.get("deaths", 0) == 1 and b.stats["deaths"] == 21, "a kill for the host, a death for Bob")
	host.mech.rules.friendly_fire = true
	host.mech.take_hit("torso", 100000.0, c.mech, "autocannon")
	host.mech.take_hit("head", 100000.0, c.mech, "autocannon")
	_check(c.stats.get("kills", 0) == 0 and StatsStore.mine()["deaths"] == 1, "killing a teammate is no kill, but the death counts")
	_check(d.stats.is_empty() and d.stats_pending.is_empty(), "computer pilots have no stats")

	# Everyone here sees everyone's stats.
	session._broadcast_match()
	var board := StatsBoard.rows_from(session.pilot_stats)
	var names := board.map(func(row: Dictionary) -> String: return row["name"])
	_check(names.size() == 3 and names.has("Host") and names.has("Bob") and names.has("Cy") and not names.has("Bot Dusk"), "the board lists the three people here (%s)" % [names])
	var bob_row: Dictionary = board.filter(func(row: Dictionary) -> bool: return row["name"] == "Bob")[0]
	_check(bob_row["kills"] == 40 and bob_row["deaths"] == 21 and StatsStore.games_in(bob_row, "1v1") == 9, "Bob's row is his own stats plus this match")
	_check(session._match_state()["pilot_stats"].size() == 3, "and they go to every pilot with the match state")

	# Team 1 wins.
	session.team_wins = [3, 0]
	session._end_round(1)
	_check(session.phase == NetSession.Phase.FINISHED, "team 1 wins the match")
	me = StatsStore.mine()
	_check(StatsStore.games_in(me, "2v2") == 3 and StatsStore.games_in(me, "2v2", "wins") == 1, "the host gets a 2v2 game, won (%s)" % me)
	_check(StatsStore.games_in(b.stats, "2v2") == 1 and StatsStore.total_wins(b.stats) == 6, "Bob: a 2v2 game, lost")
	_check(b.stats_pending.is_empty(), "the result is sent to each game at once")
	StatsStore.reset()
	_check(StatsStore.games_in(StatsStore.mine(), "2v2") == 3, "the host's stats were saved on this PC")
	var kills_before := int(StatsStore.mine()["kills"])
	session._on_mech_destroyed(b, b.mech)
	_check(int(StatsStore.mine()["kills"]) == kills_before, "nothing counts after the match is over")
	session._slots.erase(4)
	_check(session.match_format() == "2v1", "uneven teams: 2v1")
	session.rules = Ruleset.load_id("standard")
	_check(session.match_format() == "ffa", "a free-for-all is ffa")

	# A pilot's game: changes from the server add to their stats, and their stats go with them.
	_fresh()
	session.s_stats({"kills": 2, "games": {"1v1": 1}, "wins": {"1v1": 1}})
	_check(StatsStore.mine()["kills"] == 2 and StatsStore.games_in(StatsStore.mine(), "1v1", "wins") == 1 and FileAccess.file_exists(_file), "a pilot's game adds what the server sends, and saves it")
	_check(session.hello_info()["stats"]["kills"] == 2, "joining a server, the game sends its stats")
	session.stop()
	world.queue_free()
	await process_frame


func _web() -> void:
	var session := NetSession.new()
	var web := WebAdmin.new()
	web.session = session
	web._page = FileAccess.get_file_as_bytes(WebAdmin.PAGE)
	var answer := web._answer({"method": "GET", "path": "/api/stats", "query": {}, "headers": {}, "body": ""}, "test").get_string_from_utf8()
	_check(answer.begins_with("HTTP/1.1 404"), "the server's web page has no stats")
	_check(not FileAccess.get_file_as_string(WebAdmin.PAGE).contains("/stats"), "and the status page doesn't link to any")
	web.free()
	session.free()


func _screens() -> void:
	_fresh()
	StatsStore.apply({"kills": 30, "deaths": 10, "shots": 200, "hits": 90, "games": {"1v1": 4, "2v2": 2, "ffa": 1}, "wins": {"1v1": 3}})
	var menu: StatsMenu = load("res://scenes/stats_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	var texts := menu.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(texts.has("3.00") and texts.has("45.0%") and texts.has("43%"), "your page shows K/D, accuracy and win rate (%s)" % [texts.slice(0, 30)])
	_check(texts.has("1v1") and texts.has("75%") and texts.has("Other"), "and your games by format")
	menu._press_reset()
	_check(StatsStore.mine()["kills"] == 30, "reset asks first")
	menu._press_reset()
	_check(StatsStore.mine() == StatsStore.blank(), "pressed again, your stats are reset")
	menu.queue_free()
	# The board in a match.
	var session := NetSession.new()
	session.my_id = 2
	session.server_name = "Sydney 1"
	session.pilot_stats = [
		[1, "Ann", {"kills": 10, "deaths": 2, "shots": 50, "hits": 30, "games": {"1v1": 5}, "wins": {"1v1": 4}}],
		[2, "Me", {"kills": 9, "deaths": 1, "shots": 80, "hits": 20, "games": {"2v2": 3}, "wins": {}}],
		[3, "Newbie", {"kills": 1, "deaths": 0, "games": {}}],
		"rubbish",
	]
	var board := StatsBoard.new()
	board.session = session
	root.add_child(board)
	board.open()
	await process_frame
	_check(board.table.rows.size() == 3, "the board shows the pilots here")
	var ranked := board.table.ranked()
	_check(ranked[0][1]["name"] == "Me" and ranked[1][1]["name"] == "Ann" and ranked[2][0] == 0, "ranked by K/D: Me 9.00, Ann 5.00, Newbie not yet ranked")
	await process_frame
	var cells := board.table.cell_texts()
	_check(cells.has("Me  (you)") and cells.has("Pilots on Sydney 1") == false and board._title.text == "Pilots on Sydney 1", "your row is marked, and the server named")
	board.table.rank_by("accuracy")
	_check(board.table.ranked()[0][1]["name"] == "Ann", "ranked by accuracy: Ann 60%")
	board.close()
	_check(not board.is_open(), "it closes")
	board.queue_free()
	session.free()
	await process_frame
