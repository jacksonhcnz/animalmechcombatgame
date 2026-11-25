extends SceneTree
## The dedicated server: started with its options (here on Crater Town for up to 4 players), it
## takes players, tells them its map, starts a round once two are in, and logs it all. Runs the
## Linux server build if SERVER_BINARY names it (tools/build_linux_server.sh does), otherwise this
## project in server mode. Run with:
##   godot --headless --path . --script tests/dedicated_server_test.gd

const PORT := 17790
const WEB_PORT := 18090
## Browsers join on a port of their own, as `BROWSER_PORT` in server.cfg sets.
const BROWSER_PORT := 18091
const SECRET := "test-secret"
const LOG := "/tmp/amc_dedicated_server_test.log"
## A stand-in for the Web export of the game, for the server to serve.
const GAME := "/tmp/amc_dedicated_server_test_game"

var _checks := 0
var _failures := 0
var _pids: Array[int] = []
var _loose: Array[Node] = []


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: dedicated server test timed out")
		_cleanup()
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _cleanup() -> void:
	for pid in _pids:
		OS.kill(pid)


func _wait_until(condition: Callable, seconds: float) -> bool:
	var waited := 0.0
	while waited < seconds:
		if condition.call():
			return true
		await create_timer(0.1).timeout
		waited += 0.1
	return condition.call()


## [status code, body, headers] for a request to the server's web page.
func _http(path: String, method: HTTPClient.Method, body: String = "", admin_password: String = "", extra: PackedStringArray = []) -> Array:
	var request := HTTPRequest.new()
	request.accept_gzip = false  # to see what the server sends as it is
	root.add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json"])
	headers.append_array(extra)
	if admin_password != "":
		headers.append("X-Admin-Password: " + admin_password)
	request.request("http://127.0.0.1:%d%s" % [WEB_PORT, path], headers, method, body)
	var result: Array = await request.request_completed
	request.queue_free()
	var reply_headers := {}
	for line: String in result[2]:
		reply_headers[line.get_slice(":", 0).strip_edges().to_lower()] = line.substr(line.find(":") + 1).strip_edges()
	return [int(result[1]), (result[3] as PackedByteArray).get_string_from_utf8(), reply_headers, result[3]]


## A pretend Web export: a page, and a big file with a compressed copy beside it.
func _make_game() -> void:
	DirAccess.make_dir_recursive_absolute(GAME)
	var page := FileAccess.open(GAME.path_join("index.html"), FileAccess.WRITE)
	page.store_string("<html><title>Animal Mech Combat game</title></html>")
	page.close()
	var big := PackedByteArray()
	big.resize(3 * 1024 * 1024)
	for i in big.size():
		big[i] = i % 7
	var wasm := FileAccess.open(GAME.path_join("index.wasm"), FileAccess.WRITE)
	wasm.store_buffer(big)
	wasm.close()
	var packed := FileAccess.open(GAME.path_join("index.wasm.gz"), FileAccess.WRITE)
	packed.store_buffer(big.compress(FileAccess.COMPRESSION_GZIP))
	packed.close()


func _server_log() -> String:
	return FileAccess.get_file_as_string(LOG)


func _run() -> void:
	InputSetup.ensure_actions()
	_make_game()
	var options := "--port=%d --map=crater_town --max-players=4 --server-name=Dedicated --web-port=%d --web-bind=127.0.0.1 --web-root=%s --browser-port=%d" % [PORT, WEB_PORT, GAME, BROWSER_PORT]
	var binary := OS.get_environment("SERVER_BINARY")
	var command: String
	if binary != "":
		# The server build: a server with no "--" and no --server needed.
		command = "exec '%s' %s" % [binary, options]
	else:
		command = "exec '%s' --headless --path '%s' -- --server %s" % [OS.get_executable_path(), ProjectSettings.globalize_path("res://"), options]
	DirAccess.remove_absolute(LOG)
	_pids.append(OS.create_process("bash", PackedStringArray(["-c", "AMC_ADMIN_PASSWORD=%s %s > %s 2>&1" % [SECRET, command, LOG]])))
	var up := await _wait_until(func() -> bool: return _server_log().contains("running on UDP port"), 20.0)
	_check(up, "the server starts and says so (%s)" % ("the build" if binary != "" else "the project"))
	_check(_server_log().contains("'Dedicated'") and _server_log().contains("map crater_town") and _server_log().contains("up to 4 players"), "it takes its name, map and size from the command line:\n" + _server_log())

	# A player joins and is told the map.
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
	_loose.append(session.controller)
	scene.add_child(session)
	var joined := [false]
	session.joined.connect(func() -> void: joined[0] = true)
	session.start_client("127.0.0.1", PORT, "Tester", "lion")
	await _wait_until(func() -> bool: return joined[0], 8.0)
	_check(joined[0], "a player joins")
	_check(session.rules != null and session.rules.map == "crater_town", "and is told the server's map")
	await _wait_until(func() -> bool: return _server_log().contains("Tester joined"), 3.0)
	_check(_server_log().contains("Tester joined in a lion from 127.0.0.1 (1 of 4 players)"), "the server logs who joined")

	# A second player starts a round.
	_pids.append(OS.create_process(OS.get_executable_path(), PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--", "--join=ws://127.0.0.1:%d/ws" % BROWSER_PORT, "--name=Second", "--mech=velociraptor"])))
	await _wait_until(func() -> bool: return session.phase == NetSession.Phase.ACTIVE or session.phase == NetSession.Phase.COUNTDOWN, 20.0)
	_check(session.phase == NetSession.Phase.ACTIVE or session.phase == NetSession.Phase.COUNTDOWN, "with two players in, a round starts")
	await _wait_until(func() -> bool: return _server_log().contains("starting with 2 players"), 3.0)
	_check(_server_log().contains("Second joined") and _server_log().contains("starting with 2 players"), "the server logs the round starting")
	_check(_server_log().contains("from 127.0.0.1 in a web browser"), "the second joined over WebSocket, as the game in a web browser does, alongside a desktop player:\n" + _server_log())

	# The web page.
	var page: Array = await _http("/admin", HTTPClient.METHOD_GET)
	_check(page[0] == 200 and str(page[1]).contains("<title>Animal Mech Combat server</title>"), "the server serves its status page at /admin (%d)" % page[0])
	_check(_server_log().contains("Play in a web browser at http://<this server>:%d/" % WEB_PORT) and _server_log().contains("browsers join over TCP port %d" % BROWSER_PORT), "and says where to play in a browser, and the port browsers join on")

	# The game to play in a browser, kept by the browser between visits.
	var game: Array = await _http("/", HTTPClient.METHOD_GET)
	_check(game[0] == 200 and str(game[1]).contains("Animal Mech Combat game"), "the server serves the game to play in a web browser at / (%d)" % game[0])
	var wasm: Array = await _http("/index.wasm", HTTPClient.METHOD_GET)
	_check(wasm[0] == 200 and (wasm[3] as PackedByteArray).size() == 3 * 1024 * 1024 and str(wasm[2].get("content-type", "")) == "application/wasm", "its files, big ones too, in full and with the right type (%d, %d bytes)" % [wasm[0], (wasm[3] as PackedByteArray).size()])
	var etag := str(wasm[2].get("etag", ""))
	_check(etag != "" and str(wasm[2].get("cache-control", "")) == "no-cache", "with an ETag, so the browser keeps them (%s)" % etag)
	var again: Array = await _http("/index.wasm", HTTPClient.METHOD_GET, "", "", PackedStringArray(["If-None-Match: " + etag]))
	_check(again[0] == 304 and (again[3] as PackedByteArray).is_empty(), "a browser that has a file already is told it has not changed, with nothing sent (%d)" % again[0])
	var zipped: Array = await _http("/index.wasm", HTTPClient.METHOD_GET, "", "", PackedStringArray(["Accept-Encoding: gzip, deflate, br"]))
	_check(zipped[0] == 200 and str(zipped[2].get("content-encoding", "")) == "gzip" and (zipped[3] as PackedByteArray).size() < 1024 * 1024, "browsers that take compressed files get the .gz copy (%s, %d bytes)" % [zipped[2].get("content-encoding", "none"), (zipped[3] as PackedByteArray).size()])
	var sneaky: Array = await _http("/../project.godot", HTTPClient.METHOD_GET)
	var hidden: Array = await _http("/index.wasm.gz", HTTPClient.METHOD_GET)
	_check(sneaky[0] == 404 and hidden[0] == 404, "and nothing outside the game's files (%d, %d)" % [sneaky[0], hidden[0]])
	var status_reply: Array = await _http("/api/status", HTTPClient.METHOD_GET)
	var status: Variant = JSON.parse_string(str(status_reply[1]))
	_check(status is Dictionary and status["name"] == "Dedicated" and status["map"] == "crater_town" and status["map_name"] == "Crater Town" and status["max_players"] == 4 and status["admin"] == true, "its status says the server's name, map and size, and that admin is on")
	if status is Dictionary:
		var names: Array = []
		for player: Dictionary in status["players"]:
			names.append(player["name"])
		_check(names.has("Tester") and names.has("Second"), "and lists the players (%s)" % [names])
		var browsers: Array = []
		for player: Dictionary in status["players"]:
			if player.get("browser", false):
				browsers.append(player["name"])
		_check(browsers == ["Second"], "and which of them play in a browser (%s)" % [browsers])
		_check(int(status.get("browser_port", 0)) == BROWSER_PORT, "and the port browsers join on, for the browser game to find (%s)" % status.get("browser_port"))
	var log_reply: Array = await _http("/api/log?after=0", HTTPClient.METHOD_GET)
	_check(str(log_reply[1]).contains("Tester joined"), "the web page shows the server log")
	var wrong: Array = await _http("/api/restart", HTTPClient.METHOD_POST, "{}", "wrong")
	_check(wrong[0] == 403 and str(wrong[1]).contains("Wrong password"), "admin controls refuse a wrong password")
	var second_id := -1
	if status is Dictionary:
		for player: Dictionary in status["players"]:
			if player["name"] == "Second":
				second_id = int(player["id"])
	var kick: Array = await _http("/api/kick", HTTPClient.METHOD_POST, JSON.stringify({"id": second_id, "reason": "Testing"}), SECRET)
	_check(kick[0] == 200, "with the password, admin can kick a player")
	await _wait_until(func() -> bool: return _server_log().contains("Second left"), 5.0)
	_check(_server_log().contains("Second was kicked: Testing") and _server_log().contains("Second left"), "who is kicked and leaves")
	var restart: Array = await _http("/api/restart", HTTPClient.METHOD_POST, "{}", SECRET)
	_check(restart[0] == 200 and _server_log().contains("The match was restarted"), "and can restart the match")
	for i in 5:
		await _http("/api/login", HTTPClient.METHOD_POST, "{}", "guess%d" % i)
	var locked: Array = await _http("/api/login", HTTPClient.METHOD_POST, "{}", SECRET)
	_check(locked[0] == 403 and str(locked[1]).contains("Too many"), "too many wrong passwords lock an address out, even from the right one")

	# The player leaves; the server notes it and keeps running.
	session.stop()
	await _wait_until(func() -> bool: return _server_log().contains("Tester left"), 5.0)
	_check(_server_log().contains("Tester left"), "the server logs who left")
	_check(OS.is_process_running(_pids[0]), "and keeps running")

	print(_server_log())
	_cleanup()
	for child in root.get_children():
		child.free()
	for node in _loose:
		node.free()
	await process_frame
	print("dedicated_server_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
