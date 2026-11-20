class_name LanPresence
extends Node
## LAN presence, invite and party-notice transport (M5).
## Broadcasts a presence heartbeat every second on a fixed UDP port, listens for
## other phones, expires stale entries after a timeout, and sends invites /
## replies / party state as small JSON datagrams. Unreliable datagrams are
## repeated a few times; message ids make duplicates harmless.
##
## Broadcast can be blocked by router client isolation or by Android Wi-Fi
## multicast filtering. For those cases add_direct_peer() sends the same
## heartbeat/invite unicast to a manually entered host IP.

signal players_changed(players: Array)
signal invite_received(from_record: Dictionary, message_id: String)
signal invite_reply_received(from_record: Dictionary, accepted: bool, reason: String, message_id: String)
signal notice_received(kind: String, payload: Dictionary)
signal invite_sent(to_id: String)
signal status_changed(text: String)

var player_id := ""
var display_name := ""
var avatar_id := "av_01"
var appearance: Dictionary = {}
var state := "lobby"
var party_id := ""
var room_info: Dictionary = {}
var port := 45871
var broadcast_interval := 1.0
var timeout_s := 4.0
var retry_interval := 0.3
var retry_copies := 3
var direct_peers: Array = []
var players: Dictionary = {}

var _socket: PacketPeerUDP = null
var _running := false
var _now := 0.0
var _send_left := 0.0
var _seen: Dictionary = {}
var _seen_time: Dictionary = {}
var _outbox: Array = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var cfg := DataStore.network_config()
	port = int(cfg.get("discovery_port", port))
	broadcast_interval = float(cfg.get("broadcast_interval_s", broadcast_interval))
	timeout_s = float(cfg.get("presence_timeout_s", timeout_s))
	retry_interval = float(cfg.get("retry_interval_s", retry_interval))
	retry_copies = int(cfg.get("invite_retries", retry_copies))
	set_process(false)


func configure(profile: Dictionary) -> void:
	player_id = str(profile.get("playerId", player_id))
	display_name = str(profile.get("name", display_name))
	avatar_id = str(profile.get("avatarId", avatar_id))
	var app = profile.get("appearance", {})
	appearance = app if typeof(app) == TYPE_DICTIONARY else {}


func start(listen_port: int = -1) -> bool:
	stop()
	if listen_port > 0:
		port = listen_port
	_socket = PacketPeerUDP.new()
	var err := _socket.bind(port)
	if err != OK:
		_socket = null
		status_changed.emit("Could not open UDP port %d (error %d)" % [port, err])
		return false
	_socket.set_broadcast_enabled(true)
	_running = true
	_now = 0.0
	_send_left = 0.0
	set_process(true)
	status_changed.emit("Listening for LAN players on port %d" % port)
	return true


func stop() -> void:
	set_process(false)
	if _socket != null:
		_socket.close()
	_socket = null
	_running = false
	players.clear()
	_outbox.clear()
	_seen.clear()
	_seen_time.clear()


func is_running() -> bool:
	return _running


func set_party(state_text: String, party_id_value: String) -> void:
	state = state_text
	party_id = party_id_value
	_send_left = 0.0


func set_room(info: Dictionary) -> void:
	room_info = info.duplicate(true)
	_send_left = 0.0


func add_direct_peer(address: String, peer_port: int = -1) -> bool:
	var clean := address.strip_edges()
	if clean == "":
		return false
	var target_port := peer_port if peer_port > 0 else port
	for peer in direct_peers:
		if str(peer.get("address", "")) == clean and int(peer.get("port", 0)) == target_port:
			return false
	direct_peers.append({"address": clean, "port": target_port})
	_send_left = 0.0
	status_changed.emit("Added %s:%d — scanning directly" % [clean, target_port])
	return true


func player_rows() -> Array:
	var rows: Array = []
	for id in players.keys():
		var record: Dictionary = players[id]
		rows.append({
			"playerId": str(id),
			"name": str(record.get("name", "Player")),
			"avatarId": str(record.get("avatarId", "av_01")),
			"appearance": record.get("appearance", {}),
			"state": str(record.get("state", "lobby")),
			"partyId": str(record.get("partyId", "")),
			"room": record.get("room", {}),
			"address": str(record.get("address", "")),
			"port": int(record.get("port", port)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	return rows


func send_invite(target_id: String) -> bool:
	var target: Dictionary = players.get(target_id, {})
	if target.is_empty() or _socket == null:
		return false
	var message_id := _new_message_id()
	var payload := LanProtocol.invite_payload(message_id, _self_record(), target_id, party_id, port)
	_send_reliable(payload, str(target.get("address", LanProtocol.BROADCAST)), int(target.get("port", port)))
	invite_sent.emit(target_id)
	return true


func send_invite_reply(target_id: String, message_id: String, accepted: bool, reason: String = "") -> bool:
	var target: Dictionary = players.get(target_id, {})
	if _socket == null:
		return false
	# A fresh id keeps the reply out of the invite's dedupe window on the sender.
	var payload := LanProtocol.reply_payload(_new_message_id(), _self_record(), target_id, accepted, reason, port)
	var address := str(target.get("address", LanProtocol.BROADCAST))
	var target_port := int(target.get("port", port))
	_send_reliable(payload, address, target_port)
	return true


func send_notice(target_id: String, kind: String, extra: Dictionary = {}) -> bool:
	var target: Dictionary = players.get(target_id, {})
	if _socket == null or target.is_empty():
		return false
	var payload := LanProtocol.notice_payload(kind, target_id, player_id, extra)
	_send_reliable(payload, str(target.get("address", LanProtocol.BROADCAST)), int(target.get("port", port)))
	return true


func broadcast_now() -> void:
	_send_left = 0.0


func _process(delta: float) -> void:
	if not _running or _socket == null:
		return
	_now += delta
	_receive()
	_send_left -= delta
	if _send_left <= 0.0:
		_send_left = broadcast_interval
		_broadcast_presence()
		_prune_players()
		_clean_seen()
	_process_outbox()


# --- sending ----------------------------------------------------------------

func _presence_payload() -> Dictionary:
	return LanProtocol.presence_payload(_self_record(), state, party_id, room_info, port)


func _self_record() -> Dictionary:
	return {
		"playerId": player_id,
		"name": display_name,
		"avatarId": avatar_id,
		"appearance": appearance,
	}


func _broadcast_presence() -> void:
	var bytes := LanProtocol.encode(_presence_payload())
	_send_bytes(bytes, LanProtocol.BROADCAST, port)
	for peer in direct_peers:
		_send_bytes(bytes, str(peer.get("address", "")), int(peer.get("port", port)))
	# Unicast to everyone already discovered: a router that drops broadcast often
	# still forwards direct traffic.
	for id in players.keys():
		var record: Dictionary = players[id]
		_send_bytes(bytes, str(record.get("address", "")), int(record.get("port", port)))


func _send_reliable(payload: Dictionary, address: String, target_port: int) -> void:
	for i in maxi(retry_copies, 1):
		_outbox.append({
			"bytes": LanProtocol.encode(payload),
			"address": address,
			"port": target_port,
			"send_at": _now + float(i) * retry_interval,
		})


func _process_outbox() -> void:
	for i in range(_outbox.size() - 1, -1, -1):
		var entry: Dictionary = _outbox[i]
		if float(entry.get("send_at", 0.0)) <= _now:
			_send_bytes(entry["bytes"], str(entry["address"]), int(entry["port"]))
			_outbox.remove_at(i)


func _send_bytes(bytes: PackedByteArray, address: String, target_port: int) -> void:
	if _socket == null or address == "" or target_port <= 0:
		return
	_socket.set_dest_address(address, target_port)
	_socket.put_packet(bytes)


# --- receiving --------------------------------------------------------------

func _receive() -> void:
	while _socket.get_available_packet_count() > 0:
		var bytes := _socket.get_packet()
		var from_address := _socket.get_packet_ip()
		var from_port := _socket.get_packet_port()
		var message := LanProtocol.decode(bytes)
		if message.is_empty():
			continue
		_handle(message, from_address, from_port)


func _handle(message: Dictionary, from_address: String, from_port: int) -> void:
	var kind := str(message.get("m", ""))
	var message_id := str(message.get("mid", ""))
	if message_id != "":
		if _seen.has(message_id):
			return
		_seen[message_id] = true
		_seen_time[message_id] = _now
	var target := str(message.get("to", ""))
	if target != "" and target != player_id:
		return
	match kind:
		LanProtocol.M_PRESENCE:
			_merge_presence(message, from_address, from_port)
		LanProtocol.M_INVITE:
			invite_received.emit(LanProtocol.record_from(message, from_address, from_port), message_id)
		LanProtocol.M_INVITE_REPLY:
			var record := LanProtocol.record_from(message, from_address, from_port)
			invite_reply_received.emit(record, bool(message.get("accept", false)),
				str(message.get("reason", "")), message_id)
		LanProtocol.M_NOTICE:
			notice_received.emit(str(message.get("kind", "")), message)


func _merge_presence(message: Dictionary, from_address: String, from_port: int) -> void:
	var id := str(message.get("id", ""))
	if id == "" or id == player_id:
		return
	var record := LanProtocol.record_from(message, from_address, from_port)
	record["id"] = id
	record["avatarId"] = str(message.get("avatar", "av_01"))
	record["appearance"] = message.get("appearance", {})
	record["state"] = str(message.get("state", "lobby"))
	record["partyId"] = str(message.get("party", ""))
	record["room"] = message.get("room", {})
	record["address"] = from_address
	record["port"] = int(message.get("port", from_port))
	var changed := not players.has(id)
	if not changed:
		var old: Dictionary = players[id]
		changed = str(old.get("state", "")) != str(record.get("state", "")) \
			or str(old.get("partyId", "")) != str(record.get("partyId", "")) \
			or str(old.get("name", "")) != str(record.get("name", "")) \
			or str(old.get("address", "")) != str(record.get("address", ""))
	record["lastSeen"] = _now
	players[id] = record
	if changed:
		players_changed.emit(player_rows())


func _prune_players() -> void:
	var removed := false
	for id in players.keys():
		if _now - float(players[id].get("lastSeen", 0.0)) > timeout_s:
			players.erase(id)
			removed = true
	if removed:
		players_changed.emit(player_rows())


func _clean_seen() -> void:
	for message_id in _seen_time.keys():
		if _now - float(_seen_time[message_id]) > 60.0:
			_seen.erase(message_id)
			_seen_time.erase(message_id)


func _new_message_id() -> String:
	return "%s-%d-%d" % [player_id.substr(0, 6), Time.get_ticks_usec(), _rng.randi_range(0, 1_000_000)]
