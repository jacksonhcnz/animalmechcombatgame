extends SceneTree
## Player stats: the store (counters, games by format, wins, new keys, ranking with minimums),
## what a match server counts (kills on enemies only, deaths, one shot per trigger pull, one hit
## per shot however many pellets or blasts land, games and wins at the end, no computer pilots),
## the server's /api/stats and /stats page, and the stats screen. Run with:
##   godot --headless --path . --script tests/stats_test.gd

var _checks := 0
var _failures := 0
var _folder := "user://stats_test"


func _initialize() -> void:
	create_timer(90.0).timeout.connect(func() -> void:
		printerr("FAIL: stats test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _clear() -> void:
	for name in ["xp.json", "stats.json"]:
		if FileAccess.file_exists(_folder.path_join(name)):
			DirAccess.remove_absolute(_folder.path_join(name))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_folder)
	_clear()
	XpStore.use_path(_folder.path_join("xp.json"))
	_store()
	_ranking()
	await _match()
	_web()
	await _screen()
	_clear()
	print("stats_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _store() -> void:
	var store := StatsStore.shared()
	_check(store.path == _folder.path_join("stats.json"), "stats are kept next to the weapon XP (%s)" % store.path)
	store.add("aaa", "kills", "Ann", 3)
	store.add("aaa", "deaths", "Ann")
	store.add("aaa", "shots", "Ann", 10)
	store.add("aaa", "hits", "Ann", 4)
	store.add_game("aaa", "1v1", true)
	store.add_game("aaa", "2v2", false)
	store.add_game("aaa", "ffa", true)
	var ann := store.player("aaa")
	_check(ann["kills"] == 3 and ann["deaths"] == 1 and ann["shots"] == 10 and ann["hits"] == 4, "kills, deaths, shots and hits add up")
	_check(StatsStore.kd(ann) == 3.0 and is_equal_approx(StatsStore.accuracy(ann), 0.4), "K/D 3.00, accuracy 40%")
	_check(StatsStore.games_in(ann, "1v1") == 1 and StatsStore.games_in(ann, "2v2") == 1 and StatsStore.games_in(ann, "other") == 1 and StatsStore.total_games(ann) == 3, "games by format, free-for-all under Other")
	_check(StatsStore.total_wins(ann) == 2 and is_equal_approx(StatsStore.win_rate(ann), 2.0 / 3.0), "wins and win rate")
	_check(StatsStore.kd({"kills": 5, "deaths": 0}) == 5.0, "no deaths: K/D is the kills")
	_check(store.save() and FileAccess.file_exists(store.path), "stats are saved")
	StatsStore.use_path(store.path)
	_check(StatsStore.shared().player("aaa")["kills"] == 3, "and read back")
	store = StatsStore.shared()
	# A new key keeps the stats.
	store.add("old", "kills", "Bea", 2)
	store.add_game("old", "3v3", true)
	store.add("new", "kills", "Bea", 1)
	_check(store.migrate("new", ["old"]) and store.player("new")["kills"] == 3 and StatsStore.games_in(store.player("new"), "3v3") == 1 and store.player("old").is_empty(), "making a new key carries the stats over")
	var page := store.page()
	_check(page.size() == 2 and page[0]["id"] == "aaa" and not page[0].has("hash"), "the page lists pilots by a short id, most played first")
	_check(str(page[0]["id"]).length() <= 12, "the id is only the start of the hash")
	store.add("", "kills")
	_check(store.player_count() == 2, "pilots with no key aren't counted")


func _ranking() -> void:
	var rows := [
		{"name": "Ace", "kills": 30, "deaths": 10, "shots": 200, "hits": 80, "games": {"1v1": 5}, "wins": {"1v1": 4}},
		{"name": "Bo", "kills": 50, "deaths": 25, "shots": 300, "hits": 60, "games": {"2v2": 6}, "wins": {}},
		{"name": "Cal", "kills": 9, "deaths": 1, "shots": 10, "hits": 9, "games": {"1v1": 1}, "wins": {"1v1": 1}},
		{"name": "Di", "kills": 20, "deaths": 10, "shots": 100, "hits": 50, "games": {"3v3": 3}, "wins": {"3v3": 3}},
	]
	var by_kd := StatsStore.ranked(rows, "kd")
	_check(by_kd[0][1]["name"] == "Ace" and by_kd[0][0] == 1, "Ace tops K/D at 3.00")
	_check(by_kd[1][0] == 2 and by_kd[2][0] == 2, "Bo and Di share second at 2.00 (%s, %s)" % [by_kd[1][1]["name"], by_kd[2][1]["name"]])
	_check(by_kd[1][1]["name"] == "Bo", "a tie goes to the one with more games first")
	_check(by_kd[3][0] == 0 and by_kd[3][1]["name"] == "Cal", "one game isn't enough to be ranked by K/D, however good")
	var by_kills := StatsStore.ranked(rows, "kills")
	_check(by_kills[0][1]["name"] == "Bo" and by_kills[3][0] == 4, "kills rank everyone")
	var by_accuracy := StatsStore.ranked(rows, "accuracy")
	_check(by_accuracy[0][1]["name"] == "Di" and by_accuracy[3][1]["name"] == "Cal" and by_accuracy[3][0] == 0, "accuracy: Di 50%, Cal unranked")
	var by_wins := StatsStore.ranked(rows, "win_rate")
	_check(by_wins[0][1]["name"] == "Di" and by_wins[1][1]["name"] == "Ace", "win rate: Di 100%, Ace 80%")
	_check(StatsStore.ranked(rows, "kd", 1)[0][1]["name"] == "Cal", "a server's own minimum games can be lower")


func _part(mech: Mech) -> Node:
	for node in mech.find_children("*", "", true, false):
		if node.has_meta("part_id") and node.get_meta("part_id") == "torso":
			return node
	return null


func _match() -> void:
	var world := Node3D.new()
	root.add_child(world)
	Arena.build_canyon(world, "mesa_basin")
	var mechs := Node3D.new()
	world.add_child(mechs)
	var session := NetSession.new()
	session.mechs_root = mechs
	world.add_child(session)
	await process_frame
	_check(session.start_server(17998, "standard_match", "stats test", 8, {}, "mesa_basin") == OK, "a test server starts")
	var a := session._add_slot(2, "Ann", "lion")
	var b := session._add_slot(3, "Bob", "velociraptor")
	var c := session._add_slot(4, "Cy", "lion")
	var d := session._add_slot(5, "Bot Dusk", "lion")
	a.key_hash = PlayerKey.my_hash()
	b.key_hash = "bob-hash-0001"
	c.key_hash = "cy-hash-00001"
	d.pilot = AiPilot.new()
	_check(session.match_format() == "2v2", "two a side is 2v2")
	session._server_tick(0.1)
	session._server_tick(NetProtocol.PICK_TIME + 0.1)
	_check(session.phase == NetSession.Phase.ACTIVE, "the match is on")
	var stats := StatsStore.shared()

	# Ann fires a three-pellet shot: one shot. Two pellets hit Bob: one hit. One hits Cy, her teammate: no hit.
	var shot := a.mech.begin_shot()
	a.mech.note_hit(shot, b.mech)
	a.mech.note_hit(shot, b.mech)
	a.mech.note_hit(shot, c.mech)
	a.mech.begin_shot()
	a.mech.note_hit(a.mech.current_shot, c.mech)
	var ann := stats.player(a.key_hash)
	_check(ann.get("shots", 0) == 2 and ann.get("hits", 0) == 1, "two trigger pulls, one hit on an enemy (%s shots, %s hits)" % [ann.get("shots"), ann.get("hits")])
	# A rocket from Ann blows up on Bob, and the blast catches Bot Dusk too: still one hit.
	var rocket_def := GameData.get_entry("weapons", "rocket_pod")
	_check(not rocket_def.is_empty(), "the rocket pod is there to fire")
	a.mech.begin_shot()
	var rocket := Projectile.fire(rocket_def, b.mech.global_position + Vector3(0, 6, 0), b.mech.global_position, a.mech, 1.0)
	rocket.authoritative = true
	world.add_child(rocket)
	d.mech.global_position = b.mech.global_position + Vector3(3, 0, 0)
	rocket.global_position = b.mech.global_position + Vector3(0, 2, 0)
	rocket._impact(_part(b.mech))
	_check(stats.player(a.key_hash)["shots"] == 3 and stats.player(a.key_hash)["hits"] == 2, "a rocket that hurts two enemies is one shot, one hit (%s)" % stats.player(a.key_hash))
	# Melee strikes don't count as shots.
	var blade_before := int(stats.player(a.key_hash)["shots"])
	for weapon in a.mech.weapons:
		if weapon.is_melee():
			a.mech._fire(weapon)
	_check(int(stats.player(a.key_hash)["shots"]) == blade_before, "melee isn't counted for accuracy")

	# Ann kills Bob; Cy kills Ann (her teammate: no kill counted, but Ann's death is).
	b.mech.take_hit("torso", 100000.0, a.mech, "autocannon")
	b.mech.take_hit("head", 100000.0, a.mech, "autocannon")
	_check(stats.player(a.key_hash)["kills"] == 1 and stats.player(b.key_hash)["deaths"] == 1, "a kill and a death are counted")
	a.mech.rules.friendly_fire = true  # as in hardcore
	a.mech.take_hit("torso", 100000.0, c.mech, "autocannon")
	a.mech.take_hit("head", 100000.0, c.mech, "autocannon")
	_check(stats.player(c.key_hash).get("kills", 0) == 0 and stats.player(a.key_hash)["deaths"] == 1, "killing a teammate is no kill, but the death counts")
	_check(not stats.player("").size() and stats.page().all(func(row: Dictionary) -> bool: return row["name"] != "Bot Dusk"), "computer pilots have no stats")

	# Team 1 wins the match.
	session.team_wins = [3, 0]
	session._end_round(1)
	_check(session.phase == NetSession.Phase.FINISHED, "team 1 wins the match")
	ann = stats.player(a.key_hash)
	var bob := stats.player(b.key_hash)
	_check(StatsStore.games_in(ann, "2v2") == 1 and int(ann["wins"].get("2v2", 0)) == 1, "Ann: a 2v2 game, won")
	_check(StatsStore.games_in(bob, "2v2") == 1 and StatsStore.total_wins(bob) == 0, "Bob: a 2v2 game, lost")
	_check(StatsStore.games_in(stats.player(c.key_hash), "2v2") == 1, "Cy: a 2v2 game too")
	var file: Variant = JSON.parse_string(FileAccess.get_file_as_string(stats.path))
	_check(file is Dictionary and file["players"].has(b.key_hash), "the stats are saved when the match ends")
	# Kills between matches don't count.
	var kills_before := int(stats.player(a.key_hash)["kills"])
	session._on_mech_destroyed(b, b.mech)
	_check(int(stats.player(a.key_hash)["kills"]) == kills_before, "nothing counts after the match is over")
	# Uneven teams and free-for-all.
	session._slots.erase(5)
	_check(session.match_format() == "2v1", "someone left: 2v1")
	session.rules = Ruleset.load_id("standard")
	_check(session.match_format() == "ffa", "a free-for-all is ffa")
	session.stop()
	world.queue_free()
	await process_frame


func _web() -> void:
	var reply := WebAdmin.stats_reply("Sydney 1")
	_check(reply["server"] == "Sydney 1" and reply["min_games"] == StatsStore.MIN_GAMES and reply["players"].size() >= 4, "/api/stats sends every pilot and the ranking rules")
	var session := NetSession.new()
	session.server_name = "Sydney 1"
	var web := WebAdmin.new()
	web.session = session
	web._page = FileAccess.get_file_as_bytes(WebAdmin.PAGE)
	var answer := web._answer({"method": "GET", "path": "/api/stats", "query": {}, "headers": {}, "body": ""}, "test").get_string_from_utf8()
	_check(answer.begins_with("HTTP/1.1 200") and answer.contains("\"players\"") and not answer.contains(PlayerKey.my_hash()), "the API answers, without anyone's full key hash")
	var page := web._answer({"method": "GET", "path": "/stats", "query": {}, "headers": {}, "body": ""}, "test").get_string_from_utf8()
	_check(page.begins_with("HTTP/1.1 200") and page.contains("Player stats") and page.contains("/api/stats"), "/stats is the stats page")
	_check(FileAccess.get_file_as_string(WebAdmin.PAGE).contains("href=\"/stats\""), "the status page links to it")
	web.free()
	session.free()


func _screen() -> void:
	var screen: StatsMenu = load("res://scenes/stats_menu.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	await process_frame
	_check(screen.source == "local" and screen.rows.size() >= 4, "the screen opens on this PC's stats")
	var mine := screen.ranked().filter(func(entry: Array) -> bool: return entry[1]["id"] == screen.my_id())
	_check(mine.size() == 1, "and finds your own row")
	screen.rank_by("kills")
	_check(screen.ranked()[0][1]["name"] == "Ann" or screen.ranked()[0][1]["kills"] >= 1, "ranking by kills")
	var labels := screen._table.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	await process_frame
	labels = screen._table.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(labels.any(func(t: String) -> bool: return t.contains("(you)")), "your row is marked")
	# A server's stats, with some rubbish in them.
	var ok := screen.show_reply({"server": "Sydney 1", "min_games": 1, "min_shots": 1, "players": [
		{"id": screen.my_id(), "name": "Me", "kills": 12, "deaths": 4, "shots": 50, "hits": 20, "games": {"1v1": 2, "3v3": 1}, "wins": {"1v1": 2}},
		{"id": "x", "name": "Rival", "kills": "lots", "deaths": -3, "shots": 10, "hits": 9, "games": {"2v2": "4"}, "wins": []},
		"not a row",
	]})
	_check(ok and screen.source == "server" and screen.rows.size() == 2, "a server's stats are shown")
	var rival: Dictionary = screen.rows[1]
	_check(rival["kills"] == 0 and rival["deaths"] == 0 and rival["games"]["2v2"] == 4 and rival["wins"] == {}, "and its odd values are made safe")
	screen.rank_by("kd")
	_check(screen.ranked()[0][1]["name"] == "Me" and screen.ranked()[0][0] == 1, "with the server's minimums, you're first by K/D")
	_check(not screen.show_reply({"nope": true}), "a reply that isn't stats is refused")
	await process_frame
	var cards := screen._you.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(cards.has("#1") and cards.has("3.00") and cards.has("40.0%"), "your own numbers are shown above the table (%s)" % [cards])
	screen.show_local()
	_check(screen.source == "local", "and back to this PC")
	screen.queue_free()
	await process_frame
