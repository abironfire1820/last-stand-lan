class_name NetSession
extends Node
## ENet host/client transport (M6). Snapshots go unreliable, control messages
## reliable. Optional simulated latency/loss lets the whole stack be tested on
## one machine under phone-like conditions.
##
## Raw ENet is polled directly, so several sessions can run in one process for
## headless tests without touching the SceneTree MultiplayerAPI.

signal host_connected
signal host_connection_failed
signal host_disconnected
signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal packet_received(peer_id: int, message: Dictionary)
signal stats_updated(stats: Dictionary)

var role := "none"          # "host" | "client"
var sim_latency_ms := 0.0
var sim_loss_pct := 0.0

var ping_ms := 0.0
var bytes_sent_per_s := 0
var bytes_received_per_s := 0

var _peer: ENetMultiplayerPeer = null
var _clients: Dictionary = {}
var _was_connected := false
var _outbox: Array = []
var _now := 0.0
var _ping_left := 0.0
var _stats_left := 0.0
var _sent_window := 0
var _received_window := 0
var _rng := RandomNumberGenerator.new()
var _ping_sent_at := {}
var _pongs := {}


func _ready() -> void:
	set_process(false)
	_rng.randomize()


func host(port: int, max_clients: int = 16) -> bool:
	close()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, max_clients)
	if err != OK:
		_peer = null
		push_error("NetSession: cannot host on port %d (error %d)" % [port, err])
		return false
	role = "host"
	_now = 0.0
	_ping_left = 1.0
	_stats_left = 1.0
	set_process(true)
	return true


func join(address: String, port: int) -> bool:
	close()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(address, port)
	if err != OK:
		_peer = null
		push_error("NetSession: cannot join %s:%d (error %d)" % [address, port, err])
		return false
	role = "client"
	_now = 0.0
	_ping_left = 1.0
	_stats_left = 1.0
	_was_connected = false
	set_process(true)
	return true


func close() -> void:
	set_process(false)
	if _peer != null:
		_peer.close()
	_peer = null
	role = "none"
	_clients.clear()
	_outbox.clear()
	_was_connected = false
	_ping_sent_at.clear()
	_pongs.clear()


func is_host() -> bool:
	return role == "host"


func connected() -> bool:
	if _peer == null:
		return false
	if role == "client":
		return _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	return true


func local_peer_id() -> int:
	return _peer.get_unique_id() if _peer != null else 0


func peer_ids() -> Array:
	if role == "host":
		return _clients.keys()
	return [1] if connected() else []


func client_count() -> int:
	return _clients.size()


func ping_for(peer_id: int = 0) -> float:
	if role == "client":
		return ping_ms
	return float(_pongs.get(peer_id, ping_ms))


func send(peer_id: int, bytes: PackedByteArray, reliable: bool = true) -> void:
	if _peer == null or bytes.is_empty():
		return
	if sim_loss_pct > 0.0 and _rng.randf() * 100.0 < sim_loss_pct:
		return
	_outbox.append({
		"peer": peer_id,
		"bytes": bytes,
		"reliable": reliable,
		"send_at": _now + maxf(sim_latency_ms, 0.0) / 1000.0,
		"queued_at": _now,
	})


func broadcast(bytes: PackedByteArray, reliable: bool = true) -> void:
	if role == "host":
		for peer_id in _clients.keys():
			send(int(peer_id), bytes, reliable)
	elif connected():
		send(1, bytes, reliable)


func _process(delta: float) -> void:
	if _peer == null:
		return
	_now += delta
	_peer.poll()
	_track_peers()
	_drain_incoming()
	_flush_outbox()
	_ping_left -= delta
	if _ping_left <= 0.0:
		_ping_left = 1.0
		_send_ping()
	_stats_left -= delta
	if _stats_left <= 0.0:
		_stats_left = 1.0
		bytes_sent_per_s = _sent_window
		bytes_received_per_s = _received_window
		_sent_window = 0
		_received_window = 0
		stats_updated.emit({
			"ping_ms": ping_for(1),
			"sent_bytes_s": bytes_sent_per_s,
			"received_bytes_s": bytes_received_per_s,
			"clients": _clients.size(),
		})
	if role == "client":
		var status := _peer.get_connection_status()
		if status == MultiplayerPeer.CONNECTION_CONNECTED and not _was_connected:
			_was_connected = true
			host_connected.emit()
		elif status == MultiplayerPeer.CONNECTION_DISCONNECTED and _was_connected:
			_was_connected = false
			host_disconnected.emit()
		elif status == MultiplayerPeer.CONNECTION_DISCONNECTED and not _was_connected and _now > 5.0:
			# Never connected within five seconds.
			set_process(false)
			host_connection_failed.emit()


func _drain_incoming() -> void:
	while _peer.get_available_packet_count() > 0:
		# get_packet_peer() describes the next queued packet, so read it first.
		var from_id := _peer.get_packet_peer()
		var bytes := _peer.get_packet()
		_received_window += bytes.size()
		# ENetMultiplayerPeer does not expose get_peers(); a peer proves itself
		# by sending its HELLO/input, which is also the moment to track it.
		if role == "host" and not _clients.has(from_id):
			_clients[from_id] = {"connected_at": _now, "bytes": 0}
			peer_connected.emit(from_id)
		var message := NetProtocol.decode(bytes)
		if message.is_empty():
			continue
		var type := int(message.get("type", 0))
		if type == NetProtocol.T_PING:
			send(from_id, NetProtocol.encode_pong({
				"ts": message.get("ts", 0.0),
				"echo": message.get("echo", 0.0),
			}), true)
			continue
		if type == NetProtocol.T_PONG:
			var sent_at := float(message.get("ts", 0.0))
			if sent_at > 0.0:
				ping_ms = clampf((Time.get_ticks_msec() - sent_at) * 0.5, 0.0, 2000.0)
				_pongs[from_id] = ping_ms
			continue
		if type == NetProtocol.T_BYE:
			if role == "host":
				_peer.disconnect_peer(from_id)
			continue
		packet_received.emit(from_id, message)


func _track_peers() -> void:
	if role != "host":
		return
	for id in _clients.keys():
		# ENetMultiplayerPeer drops disconnected peers from its map; do not try to
		# interpret intermediate ENet states here.
		if _peer.get_peer(int(id)) == null:
			_clients.erase(id)
			peer_disconnected.emit(int(id))


func _flush_outbox() -> void:
	for i in range(_outbox.size() - 1, -1, -1):
		var entry: Dictionary = _outbox[i]
		if float(entry.get("send_at", 0.0)) > _now:
			continue
		var peer_id := int(entry["peer"])
		var bytes: PackedByteArray = entry["bytes"]
		if _peer == null:
			_outbox.remove_at(i)
			continue
		var enet_peer := _peer.get_peer(peer_id)
		if enet_peer == null:
			# Keep waiting for the handshake, but never queue forever.
			if _now - float(entry.get("queued_at", _now)) > 5.0:
				_outbox.remove_at(i)
			continue
		_outbox.remove_at(i)
		_peer.set_target_peer(peer_id)
		_peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE if bool(entry.get("reliable", true)) else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE)
		if _peer.put_packet(bytes) == OK:
			_sent_window += bytes.size()


func _send_ping() -> void:
	var payload := {"ts": Time.get_ticks_msec()}
	var bytes := NetProtocol.encode_ping(payload)
	if role == "host":
		for peer_id in _clients.keys():
			send(int(peer_id), bytes, false)
	elif connected():
		send(1, bytes, false)
