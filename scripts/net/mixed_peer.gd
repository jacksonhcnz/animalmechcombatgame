class_name MixedPeer
extends MultiplayerPeerExtension
## A server's side of the network that takes players over two links at once: ENet (UDP) for the
## desktop game, and WebSocket (TCP) for the game in a web browser, which cannot use UDP. They
## listen on the same port number (one UDP, one TCP) unless given another for browsers. To the game it is one peer: players from
## either link get their own ids and every RPC reaches them the same way.

var enet := ENetMultiplayerPeer.new()
var web := WebSocketMultiplayerPeer.new()

## Which link each player is on: id -> the ENet or WebSocket peer.
var _owner: Dictionary = {}
var _incoming: Array[Dictionary] = []
var _target := 0
var _mode := TRANSFER_MODE_RELIABLE
var _channel := 0
var _status := CONNECTION_DISCONNECTED
var _refuse := false


## Listens for desktop players on UDP `port` and browser players on TCP `browser_port` (0: the
## same number). Returns an Error code; the browser side failing to start leaves the desktop side
## running (see `web_ok`).
func create_server(port: int, max_clients: int, browser_port: int = 0) -> Error:
	var error := enet.create_server(port, max_clients)
	if error != OK:
		return error
	web_ok = web.create_server(browser_port if browser_port > 0 else port) == OK
	for link: MultiplayerPeer in _links():
		link.peer_connected.connect(_on_joined.bind(link))
		link.peer_disconnected.connect(_on_left)
	_status = CONNECTION_CONNECTED
	return OK


## Whether browser players can join (the TCP port was free).
var web_ok := false


func _links() -> Array[MultiplayerPeer]:
	if web_ok:
		return [enet, web]
	return [enet]


## The link a player is on (null if no such player).
func link_of(id: int) -> MultiplayerPeer:
	return _owner.get(id)


## The address a player is connecting from.
func address_of(id: int) -> String:
	var link := link_of(id)
	if link == enet:
		var packet_peer := enet.get_peer(id)
		return packet_peer.get_remote_address() if packet_peer != null else ""
	if link == web:
		return web.get_peer_address(id)
	return ""


## The round trip to a player in milliseconds (-1 when the link cannot say, as for browsers).
func ping_of(id: int) -> int:
	if link_of(id) == enet:
		var packet_peer := enet.get_peer(id)
		if packet_peer != null:
			return int(packet_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	return -1


## Whether a player is playing in a web browser.
func is_web(id: int) -> bool:
	return link_of(id) == web


func _on_joined(id: int, link: MultiplayerPeer) -> void:
	if _owner.has(id) or _refuse:
		# Two links picked the same random id (vanishingly rare), or the server is full: turn it away.
		link.disconnect_peer(id)
		return
	_owner[id] = link
	peer_connected.emit(id)


func _on_left(id: int) -> void:
	if _owner.has(id):
		_owner.erase(id)
		peer_disconnected.emit(id)


func _poll() -> void:
	for link in _links():
		link.poll()
		while link.get_available_packet_count() > 0:
			var from := link.get_packet_peer()
			var channel := link.get_packet_channel()
			var mode := link.get_packet_mode()
			var data := link.get_packet()
			if _owner.get(from) == link:
				_incoming.append({"data": data, "from": from, "channel": channel, "mode": mode})


func _get_available_packet_count() -> int:
	return _incoming.size()


func _get_packet_script() -> PackedByteArray:
	if _incoming.is_empty():
		return PackedByteArray()
	return _incoming.pop_front()["data"]


func _get_packet_peer() -> int:
	return int(_incoming[0]["from"]) if not _incoming.is_empty() else 0


func _get_packet_channel() -> int:
	return int(_incoming[0]["channel"]) if not _incoming.is_empty() else 0


func _get_packet_mode() -> TransferMode:
	return _incoming[0]["mode"] if not _incoming.is_empty() else TRANSFER_MODE_RELIABLE


func _put_packet_script(buffer: PackedByteArray) -> Error:
	var result := OK
	for link in _links():
		var target := _target
		if _target > 0:
			if _owner.get(_target) != link:
				continue
		elif _target < 0:
			# Everyone but one player: that player's link leaves them out, the other sends to all.
			target = _target if _owner.get(-_target) == link else 0
		if target == 0 and not _has_players(link):
			continue
		link.set_target_peer(target)
		link.transfer_mode = _mode
		link.transfer_channel = _channel
		var error := link.put_packet(buffer)
		if error != OK:
			result = error
	return result


func _has_players(link: MultiplayerPeer) -> bool:
	for id in _owner:
		if _owner[id] == link:
			return true
	return false


func _set_target_peer(peer: int) -> void:
	_target = peer


func _set_transfer_mode(mode: TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> TransferMode:
	return _mode


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _get_max_packet_size() -> int:
	return 1 << 24


func _is_server() -> bool:
	return true


func _get_unique_id() -> int:
	return 1


func _is_server_relay_supported() -> bool:
	return false


func _get_connection_status() -> ConnectionStatus:
	return _status


func _set_refuse_new_connections(enable: bool) -> void:
	_refuse = enable
	enet.refuse_new_connections = enable
	web.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return _refuse


func _disconnect_peer(peer: int, force: bool) -> void:
	var link := link_of(peer)
	if link != null:
		link.disconnect_peer(peer, force)
		if force:
			_on_left(peer)


func _close() -> void:
	for link in _links():
		link.close()
	_owner.clear()
	_incoming.clear()
	_status = CONNECTION_DISCONNECTED
