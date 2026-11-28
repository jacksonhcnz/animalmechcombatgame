class_name WebAdmin
extends Node
## A dedicated server's web site: a small HTTP server inside the game server. It serves the game
## itself, to play in a web browser (the files of the Web export, in `game_root`), and the server's
## status page. Anyone who can reach the port can play and see the status page; the admin controls
## (kick a player, restart the match) need the admin password, and are off if none is set. Plain
## HTTP: keep it to a trusted network, or put it behind an HTTPS reverse proxy (see server/README.md).
##
## The game's files are sent with an ETag, so a browser keeps them and next time only asks whether
## they changed (they do when the server is updated); a file with a .gz copy beside it is sent
## compressed to browsers that take that.
##
##   GET  /                 the game (index.html in game_root), or the status page if there is none
##   GET  /<file>           the game's other files (index.wasm, index.pck, index.js, ...)
##   GET  /admin            the status page (web/admin.html)
##   GET  /api/status       the server, the match and the players (JSON)
##   GET  /api/log?after=N  log lines numbered above N (JSON)
##   GET  /stats            the player stats page (web/stats.html), open to anyone
##   GET  /api/stats        every pilot's stats on this server (JSON, see StatsStore.page)
##   POST /api/login        checks the password (header X-Admin-Password)
##   POST /api/xp-backup    downloads the weapon XP file (needs the password)
##   POST /api/kick         {"id": player id, "reason": text}, with X-Admin-Password
##   POST /api/restart      restarts the match, with X-Admin-Password

const PAGE := "res://web/admin.html"
const STATS_PAGE := "res://web/stats.html"
const MAX_REQUEST := 16384
const REQUEST_TIMEOUT := 5.0
## How long a reply may take to send (the game's files are big, and some links slow).
const SEND_TIMEOUT := 600.0
## Bytes handed to one connection per frame.
const CHUNK := 1 << 18
const TYPES := {
	"html": "text/html; charset=utf-8", "js": "text/javascript", "wasm": "application/wasm",
	"pck": "application/octet-stream", "png": "image/png", "svg": "image/svg+xml", "ico": "image/x-icon",
	"json": "application/json", "webmanifest": "application/manifest+json", "css": "text/css",
}
## Wrong passwords from one address before it is locked out for LOCKOUT seconds.
const MAX_FAILURES := 5
const LOCKOUT := 60.0

var session: NetSession
var password: String = ""
## The folder holding the Web export of the game ("" or missing: no game, just the status page).
var game_root: String = ""

var _server := TCPServer.new()
var _clients: Array[Dictionary] = []
var _failures: Dictionary = {}
var _page: PackedByteArray
## The game's files read so far: name -> {"mtime", "size", "etag", "data"}.
var _files: Dictionary = {}


func listen(port: int, bind: String = "*") -> Error:
	_page = FileAccess.get_file_as_bytes(PAGE)
	return _server.listen(port, bind)


func _exit_tree() -> void:
	_server.stop()


func _process(delta: float) -> void:
	while _server.is_connection_available():
		_clients.append({"peer": _server.take_connection(), "data": PackedByteArray(), "age": 0.0})
	for client in _clients.duplicate():
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		client["age"] += delta
		var limit := SEND_TIMEOUT if client.has("out") else REQUEST_TIMEOUT
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or client["age"] > limit:
			peer.disconnect_from_host()
			_clients.erase(client)
			continue
		if client.has("out"):
			# Sending a reply, a piece at a time so a big file never holds up the game.
			var out: PackedByteArray = client["out"]
			var at: int = client["sent"]
			var sent: Array = peer.put_partial_data(out.slice(at, mini(at + CHUNK, out.size())))
			if sent[0] != OK:
				peer.disconnect_from_host()
				_clients.erase(client)
				continue
			client["sent"] = at + int(sent[1])
			if int(client["sent"]) >= out.size():
				peer.disconnect_from_host()
				_clients.erase(client)
			continue
		var waiting := peer.get_available_bytes()
		if waiting > 0:
			var got: Array = peer.get_partial_data(mini(waiting, MAX_REQUEST))
			if got[0] == OK:
				client["data"].append_array(got[1])
		var request := _parse(client["data"])
		if request.is_empty() and client["data"].size() < MAX_REQUEST:
			continue
		var reply := _answer(request, peer.get_connected_host()) if not request.is_empty() else _reply(413, "text/plain", "Too big".to_utf8_buffer())
		client["out"] = reply
		client["sent"] = 0
		client["age"] = 0.0


## The request once it has all arrived: {method, path, query, headers, body}; {} until then.
func _parse(data: PackedByteArray) -> Dictionary:
	var text := data.get_string_from_utf8()
	var head_end := text.find("\r\n\r\n")
	if head_end < 0:
		return {}
	var lines := text.substr(0, head_end).split("\r\n")
	var first := lines[0].split(" ")
	if first.size() < 2:
		return {"method": "BAD", "path": "", "query": {}, "headers": {}, "body": ""}
	var headers := {}
	for k in range(1, lines.size()):
		var colon := lines[k].find(":")
		if colon > 0:
			headers[lines[k].substr(0, colon).strip_edges().to_lower()] = lines[k].substr(colon + 1).strip_edges()
	var body := text.substr(head_end + 4)
	if body.to_utf8_buffer().size() < int(headers.get("content-length", "0")):
		return {}
	var target := first[1]
	var query := {}
	var mark := target.find("?")
	if mark >= 0:
		for pair in target.substr(mark + 1).split("&"):
			var eq := pair.find("=")
			if eq > 0:
				query[pair.substr(0, eq).uri_decode()] = pair.substr(eq + 1).uri_decode()
		target = target.substr(0, mark)
	return {"method": first[0], "path": target, "query": query, "headers": headers, "body": body}


func _answer(request: Dictionary, from: String) -> PackedByteArray:
	var path: String = request["path"]
	match [request["method"], path]:
		["GET", "/admin"], ["GET", "/admin/"], ["GET", "/admin.html"]:
			return _reply(200, "text/html; charset=utf-8", _page)
		["GET", "/"]:
			if _has_game():
				return _game_file("index.html", request)
			return _reply(200, "text/html; charset=utf-8", _page)
		["GET", "/stats"], ["GET", "/stats/"], ["GET", "/stats.html"]:
			return _reply(200, "text/html; charset=utf-8", FileAccess.get_file_as_bytes(STATS_PAGE))
		["GET", "/api/stats"]:
			return _json(200, stats_reply(session.server_name))
		["GET", "/api/status"]:
			var status := session.status()
			status["admin"] = password != ""
			return _json(200, status)
		["GET", "/api/log"]:
			var after := int(request["query"].get("after", "0"))
			var lines: Array = []
			for line: Dictionary in session.log_lines:
				if int(line["n"]) > after:
					lines.append(line)
			return _json(200, {"lines": lines})
		["POST", "/api/xp-backup"]:
			var refused_backup := _check_password(request, from)
			if refused_backup != "":
				return _json(403, {"error": refused_backup})
			var stamp := Time.get_date_string_from_system()
			session.log_event("Weapon XP backup downloaded from %s" % from)
			return _reply(200, "application/json", XpStore.shared().export_text().to_utf8_buffer(),
				"Cache-Control: no-store\r\nContent-Disposition: attachment; filename=\"animalmech-xp-%s.json\"\r\n" % stamp)
		["POST", "/api/login"], ["POST", "/api/kick"], ["POST", "/api/restart"]:
			var refused := _check_password(request, from)
			if refused != "":
				return _json(403, {"error": refused})
			if path == "/api/kick":
				var body: Variant = JSON.parse_string(str(request["body"]))
				if not (body is Dictionary and body.has("id")):
					return _json(400, {"error": "Say which player"})
				var reason := str(body.get("reason", "")).strip_edges().left(80)
				if not session.kick(int(body["id"]), reason if reason != "" else "Kicked by the server admin"):
					return _json(404, {"error": "No such player"})
			elif path == "/api/restart":
				session.restart_match()
			return _json(200, {"ok": true})
	if request["method"] == "GET" and _has_game():
		return _game_file(path.trim_prefix("/"), request)
	return _reply(404, "text/plain", "Not found".to_utf8_buffer())


## What /api/stats answers: the stats of every pilot this server keeps, and the ranking rules.
static func stats_reply(server_name: String) -> Dictionary:
	return {
		"server": server_name, "formats": StatsStore.FORMATS, "min_games": StatsStore.MIN_GAMES,
		"min_shots": StatsStore.MIN_SHOTS, "players": StatsStore.shared().page(),
	}


func _has_game() -> bool:
	return game_root != "" and FileAccess.file_exists(game_root.path_join("index.html"))


## One of the game's files, from the top of game_root only. Sent with an ETag, so a browser that
## has it already gets a short "not changed" (304), and compressed if there is a .gz copy.
func _game_file(name: String, request: Dictionary) -> PackedByteArray:
	if name == "" or "/" in name or "\\" in name or name.begins_with(".") or name.ends_with(".gz"):
		return _reply(404, "text/plain", "Not found".to_utf8_buffer())
	var accepts_gzip := str(request["headers"].get("accept-encoding", "")).contains("gzip")
	var served := name + ".gz" if accepts_gzip and FileAccess.file_exists(game_root.path_join(name + ".gz")) else name
	var file := _read_game_file(served)
	if file.is_empty():
		return _reply(404, "text/plain", "Not found".to_utf8_buffer())
	var type: String = TYPES.get(name.get_extension().to_lower(), "application/octet-stream")
	var extra := "ETag: %s\r\nCache-Control: no-cache\r\nVary: Accept-Encoding\r\n" % file["etag"]
	if served != name:
		extra += "Content-Encoding: gzip\r\n"
	if str(request["headers"].get("if-none-match", "")) == file["etag"]:
		return _reply(304, type, PackedByteArray(), extra)
	return _reply(200, type, file["data"], extra)


## A game file's bytes and ETag, read again only when it changes on disk ({} if there is none).
func _read_game_file(name: String) -> Dictionary:
	var path := game_root.path_join(name)
	if not FileAccess.file_exists(path):
		return {}
	var mtime := FileAccess.get_modified_time(path)
	var known: Dictionary = _files.get(name, {})
	if known.is_empty() or int(known["mtime"]) != mtime:
		var data := FileAccess.get_file_as_bytes(path)
		known = {"mtime": mtime, "data": data, "etag": "\"%s\"" % FileAccess.get_md5(path)}
		_files[name] = known
	return known


## "" if the password is right; otherwise why not. Too many wrong guesses lock an address out.
func _check_password(request: Dictionary, from: String) -> String:
	if password == "":
		return "Admin controls are off on this server (no admin password is set)"
	var now := Time.get_ticks_msec() / 1000.0
	var record: Dictionary = _failures.get(from, {"count": 0, "until": 0.0})
	if now < float(record["until"]):
		return "Too many wrong passwords: try again in %d seconds" % ceili(float(record["until"]) - now)
	if str(request["headers"].get("x-admin-password", "")) != password:
		record["count"] = int(record["count"]) + 1
		if int(record["count"]) >= MAX_FAILURES:
			record = {"count": 0, "until": now + LOCKOUT}
			session.log_event("Too many wrong admin passwords from %s: locked out for %d seconds" % [from, int(LOCKOUT)])
		_failures[from] = record
		return "Wrong password"
	_failures.erase(from)
	return ""


func _json(code: int, data: Variant) -> PackedByteArray:
	return _reply(code, "application/json", JSON.stringify(data).to_utf8_buffer())


func _reply(code: int, type: String, body: PackedByteArray, extra: String = "Cache-Control: no-store\r\n") -> PackedByteArray:
	var reasons := {200: "OK", 304: "Not Modified", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 413: "Payload Too Large"}
	var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\n%sX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n" % [code, reasons.get(code, "OK"), type, body.size(), extra]
	var out := head.to_utf8_buffer()
	out.append_array(body)
	return out
