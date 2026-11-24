class_name WebAdmin
extends Node
## A dedicated server's web page: a small HTTP server inside the game server. Anyone who can reach
## the port sees the status page; the admin controls (kick a player, restart the match) need the
## admin password, and are off if none is set. Plain HTTP: keep it to a trusted network, or put
## it behind an HTTPS reverse proxy (see server/README.md).
##
##   GET  /                 the page (web/admin.html)
##   GET  /api/status       the server, the match and the players (JSON)
##   GET  /api/log?after=N  log lines numbered above N (JSON)
##   POST /api/login        checks the password (header X-Admin-Password)
##   POST /api/kick         {"id": player id, "reason": text}, with X-Admin-Password
##   POST /api/restart      restarts the match, with X-Admin-Password

const PAGE := "res://web/admin.html"
const MAX_REQUEST := 16384
const REQUEST_TIMEOUT := 5.0
## Wrong passwords from one address before it is locked out for LOCKOUT seconds.
const MAX_FAILURES := 5
const LOCKOUT := 60.0

var session: NetSession
var password: String = ""

var _server := TCPServer.new()
var _clients: Array[Dictionary] = []
var _failures: Dictionary = {}
var _page: PackedByteArray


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
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or client["age"] > REQUEST_TIMEOUT:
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
		peer.put_data(reply)
		peer.disconnect_from_host()
		_clients.erase(client)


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
		["GET", "/"], ["GET", "/index.html"]:
			return _reply(200, "text/html; charset=utf-8", _page)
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
	return _reply(404, "text/plain", "Not found".to_utf8_buffer())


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


func _reply(code: int, type: String, body: PackedByteArray) -> PackedByteArray:
	var reasons := {200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 413: "Payload Too Large"}
	var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n" % [code, reasons.get(code, "OK"), type, body.size()]
	var out := head.to_utf8_buffer()
	out.append_array(body)
	return out
