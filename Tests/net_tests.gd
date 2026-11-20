extends Node
## Headless network tests (M5/M6/M7). Run with:
##   godot --headless --path . res://Tests/net_tests.tscn
## Uses real UDP/ENet on 127.0.0.1 (loopback), with simulated latency/loss at the
## application layer, then runs a full host + client match in one process.

var _failures := 0
var _host_match: Node = null
var _client_match: Node = null


func _ready() -> void:
	_run.call_deferred()


func _fail(message: String) -> void:
	_failures += 1
	printerr("FAIL: " + message)


func _ok(condition: bool, label: String) -> void:
	if not condition:
		_fail(label)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _run() -> void:
	await get_tree().process_frame
	await _test_transport()
	await _test_full_match()
	await _test_lan_presence()
	await _test_room_notices()
	if _host_match != null:
		_host_match.queue_free()
	if _client_match != null:
		_client_match.queue_free()
	get_tree().paused = false
	await get_tree().process_frame
	print("network tests complete, %d failure(s)" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


# --- real ENet transport ----------------------------------------------------

func _test_transport() -> void:
	var host := NetSession.new()
	add_child(host)
	var client := NetSession.new()
	add_child(client)
	client.sim_latency_ms = 40.0
	var connected := {"value": false}
	client.host_connected.connect(func() -> void: connected["value"] = true)
	var received_inputs: Array = []
	var received_snapshots: Array = []
	host.packet_received.connect(func(_id: int, message: Dictionary) -> void:
		if int(message.get("type", 0)) == NetProtocol.T_INPUT:
			received_inputs.append(message))
	client.packet_received.connect(func(_id: int, message: Dictionary) -> void:
		if int(message.get("type", 0)) == NetProtocol.T_SNAPSHOT:
			received_snapshots.append(message))
	if not host.host(47101, 4):
		_fail("host could not bind port 47101")
		host.queue_free()
		client.queue_free()
		return
	if not client.join("127.0.0.1", 47101):
		_fail("client could not join the host")
		host.queue_free()
		client.queue_free()
		return
	await _wait(1.5)
	_ok(bool(connected["value"]), "client connected to the host")
	_ok(host.client_count() == 1, "host sees one client (got %d)" % host.client_count())
	_ok(client.ping_ms >= 0.0 and client.ping_ms < 1000.0, "ping is measured (%.0f ms)" % client.ping_ms)

	for i in 12:
		client.send(1, NetProtocol.encode_input({
			"seq": i, "move": Vector2(0, 1), "yaw": 1.0, "pitch": 0.0,
			"buttons": 0, "buttons2": 0,
		}), false)
		await _wait(0.03)
	_ok(received_inputs.size() >= 6, "host received input frames (%d of 12)" % received_inputs.size())

	for i in 24:
		host.broadcast(NetProtocol.encode_snapshot({
			"tick": i,
			"score_blue": i,
			"score_red": 0,
			"entities": [{
				"id": 1, "team": 0, "bot": false, "alive": true, "ads": false,
				"pos": Vector3(float(i) * 0.1, 0.0, 0.0), "yaw": 0.0,
				"health": 100, "kills": 0, "deaths": 0, "damage": 0,
			}],
			"grenades": [],
		}), false)
		await _wait(0.04)
	_ok(received_snapshots.size() >= 18, "client received snapshots (%d of 24)" % received_snapshots.size())
	if received_snapshots.size() > 0:
		var last: Dictionary = received_snapshots[received_snapshots.size() - 1]
		_ok(int(last.get("score_blue", -1)) >= 0, "snapshot payload decodes on the client")
	_ok(host.bytes_sent_per_s >= 0 and client.bytes_received_per_s >= 0, "bandwidth counters run")
	_ok(NetProtocol.snapshot_size(12, 0) * 18 < 15000,
		"12-entity snapshots fit the 15 kB/s per-client budget")

	var latency_client := NetSession.new()
	add_child(latency_client)
	latency_client.sim_latency_ms = 120.0
	latency_client.sim_loss_pct = 5.0
	var seen := {"snapshots": 0}
	latency_client.packet_received.connect(func(_id: int, message: Dictionary) -> void:
		if int(message.get("type", 0)) == NetProtocol.T_SNAPSHOT:
			seen["snapshots"] += 1)
	latency_client.join("127.0.0.1", 47101)
	await _wait(1.0)
	for i in 40:
		host.broadcast(NetProtocol.encode_snapshot({
			"tick": i, "score_blue": 0, "score_red": 0, "entities": [], "grenades": [],
		}), false)
		await _wait(0.03)
	_ok(int(seen["snapshots"]) >= 20,
		"snapshots survive 120 ms latency + 5%% loss (%d of 40)" % int(seen["snapshots"]))
	latency_client.close()
	latency_client.queue_free()
	host.close()
	client.close()
	host.queue_free()
	client.queue_free()
	await get_tree().process_frame


# --- room notices (M7) ------------------------------------------------------

func _test_room_notices() -> void:
	get_tree().paused = false
	var host := LanPresence.new()
	var guest := LanPresence.new()
	add_child(host)
	add_child(guest)
	host.configure({"playerId": "host01", "name": "Host", "avatarId": "av_01", "appearance": {}})
	guest.configure({"playerId": "guest01", "name": "Guest", "avatarId": "av_02", "appearance": {}})
	host.start(47221)
	guest.start(47222)
	host.add_direct_peer("127.0.0.1", 47222)
	guest.add_direct_peer("127.0.0.1", 47221)
	await _wait(1.2)
	_ok(host.players.has("guest01") and guest.players.has("host01"), "room peers discovered")

	var room := RoomState.new()
	room.create({"playerId": "host01", "name": "Host"}, "Net Room", "yard", 6, 47223)
	room.add_bot(RoomState.TEAM_RED)
	_ok(room.can_start(), "host + one bot can start")
	var client_room := RoomState.new()
	var flags := {"kicked": false, "started": false}
	guest.notice_received.connect(func(kind: String, payload: Dictionary) -> void:
		match kind:
			"room_accept":
				client_room.apply_state(payload)
			"room_state":
				client_room.apply_state(payload)
			"room_kicked":
				flags["kicked"] = true
			"room_start":
				flags["started"] = true
	)

	_ok(guest.send_notice("host01", "room_request", {"record": {"playerId": "guest01", "name": "Guest"}}),
		"join request sent")
	_ok(room.join({"playerId": "guest01", "name": "Guest"}) == RoomState.TEAM_RED,
		"guest fills the empty team")
	host.send_notice("guest01", "room_accept", room.state_payload())
	await _wait(0.8)
	_ok(client_room.find_team("guest01") == RoomState.TEAM_RED, "guest receives its assigned team")
	_ok(client_room.can_start(), "client sees a startable room")

	_ok(room.move_to("guest01", RoomState.TEAM_BLUE), "host moves the guest")
	host.send_notice("guest01", "room_state", room.state_payload())
	await _wait(0.8)
	_ok(client_room.find_team("guest01") == RoomState.TEAM_BLUE, "team move reaches the guest")

	_ok(room.kick("guest01"), "host kicks the guest")
	host.send_notice("guest01", "room_kicked", {"reason": "kicked"})
	await _wait(0.8)
	_ok(bool(flags["kicked"]), "kick notice reaches the guest")

	host.send_notice("guest01", "room_start", {"hostId": "host01", "port": 47223, "mapId": "yard"})
	await _wait(0.8)
	_ok(bool(flags["started"]), "start notice reaches the guest")

	room.join({"playerId": "guest01", "name": "Guest"})
	var config := Game.build_room_match_config(room, true)
	_ok(str(config.get("net_role", "")) == "host", "room config runs the host")
	_ok(int(config.get("net_port", 0)) == 47223, "room config carries the host port")
	_ok(int(config.get("red_size", -1)) == 1, "room config carries Red bots")
	_ok(int(config.get("room_teams", {}).get("guest01", -1)) == room.find_team("guest01"),
		"room config carries the human team map")
	_ok(int(config.get("max_players", 0)) == 6, "room config carries the capacity limit")
	host.stop()
	guest.stop()
	host.queue_free()
	guest.queue_free()


# --- full host + client match ----------------------------------------------

func _test_full_match() -> void:
	var host_config := Game.make_match_config("room_tdm")
	host_config["net_role"] = "host"
	host_config["net_port"] = 47111
	host_config["red_size"] = 1
	host_config["blue_bots"] = 0
	host_config["kill_limit"] = 40
	Game.match_config = host_config
	_host_match = (load("res://Match/match.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(_host_match)
	await _wait(1.2)
	if _host_match == null or _host_match.player == null:
		_fail("host match did not build")
		return
	print("host match up: bots=%d" % _host_match._bots.size())

	var client_config := Game.make_match_config("room_tdm")
	client_config["net_role"] = "client"
	client_config["net_address"] = "127.0.0.1"
	client_config["net_port"] = 47111
	client_config["sim_latency_ms"] = 120.0
	client_config["sim_loss_pct"] = 3.0
	Game.match_config = client_config
	_client_match = (load("res://Match/match.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(_client_match)
	await _wait(3.0)

	_ok(_client_match.player != null, "client match built a local player")
	if _client_match.player == null:
		return
	if not bool(_client_match._welcome):
		_fail("client never received the welcome message")
		return
	_ok(_host_match._remote_players.size() == 1,
		"host created one remote player (got %d)" % _host_match._remote_players.size())
	if _host_match._remote_players.size() != 1:
		return
	var peer_id: int = _host_match._remote_players.keys()[0]
	var remote: Player = _host_match._remote_players[peer_id]
	print("net match: client entity %d on team %d" % [_client_match._local_entity_id, remote.team])

	# Movement: predicted client position should stay close to the host's copy.
	# Touch controls would overwrite move_input with zero every physics frame on a
	# headless client, so drive movement directly for this check.
	if _client_match._touch != null:
		_client_match._touch.set_process(false)
		_client_match._touch.set_physics_process(false)
	var start_pos: Vector3 = _client_match.player.global_position
	var host_start_pos: Vector3 = remote.global_position
	_client_match.player.set_move_input(Vector2(0, 1))
	await _wait(1.2)
	_client_match.player.set_move_input(Vector2.ZERO)
	await _wait(0.2)
	var drift: float = _client_match.player.global_position.distance_to(remote.global_position)
	_ok(_client_match.player.global_position.distance_to(start_pos) > 0.5, "client player moved")
	_ok(remote.global_position.distance_to(host_start_pos) > 0.5, "host applied client movement")
	_ok(drift < 1.5, "client prediction stays within 1.5 m of the host (%.2f m)" % drift)
	print("prediction drift after 1.2 s at 120 ms latency: %.2f m" % drift)

	# Firing input reaches the host: its copy of the client weapon spends ammo.
	var mag_before: int = remote.current_weapon().mag if remote.current_weapon() != null else 0
	_client_match.player.set_fire(true)
	await _wait(0.8)
	_client_match.player.set_fire(false)
	var mag_after: int = remote.current_weapon().mag if remote.current_weapon() != null else 0
	_ok(mag_after < mag_before, "host applied client fire input (%d -> %d ammo)" % [mag_before, mag_after])
	_ok(_host_match.shot_events_broadcast > 0,
		"host relayed client gunfire to peers (%d events)" % _host_match.shot_events_broadcast)

	# Host gunfire reaches the client as an unreliable shot event. Touch controls
	# would clear the trigger every frame in a headless run.
	if _host_match._touch != null:
		_host_match._touch.set_process(false)
		_host_match._touch.set_physics_process(false)
	_host_match.player.set_fire(true)
	await _wait(0.6)
	_host_match.player.set_fire(false)
	await _wait(0.4)
	_ok(_client_match.shot_events_received > 0,
		"client heard host/bot gunfire (%d events)" % _client_match.shot_events_received)

	# Death + respawn replicate to the client.
	remote.spawn_protection = 0.0
	remote.apply_damage(500, Game.TEAM_BLUE, _host_match.player, "body", "ar1")
	await _wait(0.8)
	_ok(not _client_match.player.alive, "client saw the authoritative death")
	await _wait(3.8)
	_ok(_client_match.player.alive, "client saw the authoritative respawn")

	# Score and match end replicate.
	_host_match.score[Game.TEAM_BLUE] = _host_match.kill_limit - 1
	var red_bot: Bot = null
	for bot in _host_match._bots:
		if bot.team == Game.TEAM_RED:
			red_bot = bot
			break
	if red_bot == null:
		_fail("host match has no Red bot to end the match with")
		return
	red_bot.spawn_protection = 0.0
	red_bot.apply_damage(500, Game.TEAM_BLUE, _host_match.player, "body", "ar1")
	# Host and client share one SceneTree here; the host pauses on match end, which
	# would also freeze the client's transport. Unpause so the end event can land,
	# as it would in two separate processes.
	get_tree().paused = false
	await _wait(1.0)
	_ok(_client_match.score[Game.TEAM_BLUE] == _host_match.score[Game.TEAM_BLUE],
		"scores match on both peers (%d vs %d)" % [
			_client_match.score[Game.TEAM_BLUE], _host_match.score[Game.TEAM_BLUE]])
	_ok(bool(_client_match._match_over), "match end reached the client")
	_ok(not Game.last_result.is_empty(), "client received the result payload")
	if not Game.last_result.is_empty():
		_ok(int(Game.last_result.get("winner_team", -1)) == Game.TEAM_BLUE,
			"winner is Blue on both peers")
		_ok(int(Game.last_result.get("score_blue", 0)) == _host_match.kill_limit,
			"result carries the final score")
		_ok(int(Game.last_result.get("local_team", -1)) == _client_match.player.team,
			"client result uses the client's own team")
		var stats_ok := true
		for entry in Game.last_result.get("players", []):
			if int(entry.get("kills", 0)) < 0 or int(entry.get("damage", 0)) < 0:
				stats_ok = false
		_ok(stats_ok, "result stats are non-negative on the client")
	print("net match perf: %s" % str(_host_match.perf_report()))


# --- LAN presence over real UDP loopback ------------------------------------

func _test_lan_presence() -> void:
	get_tree().paused = false
	var alpha := LanPresence.new()
	var bravo := LanPresence.new()
	add_child(alpha)
	add_child(bravo)
	alpha.configure({"playerId": "alpha0001", "name": "Alpha", "avatarId": "av_01", "appearance": {}})
	bravo.configure({"playerId": "bravo0002", "name": "Bravo", "avatarId": "av_02", "appearance": {}})
	alpha.timeout_s = 1.0
	bravo.timeout_s = 1.0
	alpha.retry_copies = 2
	bravo.retry_copies = 2
	if not alpha.start(47201) or not bravo.start(47202):
		_fail("could not bind LAN presence test sockets")
		alpha.queue_free()
		bravo.queue_free()
		return
	alpha.add_direct_peer("127.0.0.1", 47202)
	bravo.add_direct_peer("127.0.0.1", 47201)
	await _wait(1.5)
	_ok(alpha.players.has("bravo0002"), "Alpha discovered Bravo over UDP")
	_ok(bravo.players.has("alpha0001"), "Bravo discovered Alpha over UDP")
	_ok(not alpha.players.has("alpha0001"), "presence ignores its own heartbeat")

	var invite_received := {"record": {}, "mid": ""}
	var reply_received := {"accepted": false, "reason": ""}
	bravo.invite_received.connect(func(record: Dictionary, message_id: String) -> void:
		invite_received["record"] = record
		invite_received["mid"] = message_id)
	alpha.invite_reply_received.connect(func(_record: Dictionary, accepted: bool, reason: String, _mid: String) -> void:
		reply_received["accepted"] = accepted
		reply_received["reason"] = reason)
	_ok(alpha.send_invite("bravo0002"), "invite queued")
	await _wait(0.8)
	_ok(not (invite_received["record"] as Dictionary).is_empty(), "Bravo received the invite")
	_ok(bravo.send_invite_reply("alpha0001", str(invite_received["mid"]), true), "accept reply queued")
	await _wait(0.8)
	_ok(bool(reply_received["accepted"]), "Alpha received the accept reply")

	# Party rules: 8 seats, leader transfer, kick.
	var party := Party
	party.begin_local_party()
	for i in 7:
		party.add_member({"playerId": "p%d" % i, "name": "P%d" % i})
	_ok(party.is_full(), "party fills to eight")
	_ok(not party.add_member({"playerId": "p8", "name": "P8"}), "party rejects a ninth member")
	_ok(party.kick("p0"), "leader can kick a member")
	_ok(not party.kick(party.self_id), "leader cannot kick itself")
	var new_leader := "p1"
	party.remove_member(party.self_id)
	_ok(party.leader_id != "", "leadership transfers when the leader leaves")
	_ok(party.is_member("p1") or party.is_member("p2"), "party keeps its remaining members")

	# Invite popup auto-declines on timeout.
	var popup := InvitePopup.new()
	add_child(popup)
	var answered := {"accepted": true, "count": 0}
	popup.answered.connect(func(accepted: bool, _record: Dictionary, _mid: String) -> void:
		answered["accepted"] = accepted
		answered["count"] = int(answered["count"]) + 1)
	popup.show_invite({"playerId": "bravo0002", "name": "Bravo"}, "mid-1", 0.4)
	await _wait(0.8)
	_ok(int(answered["count"]) == 1, "invite popup answers once")
	_ok(not bool(answered["accepted"]), "invite popup declines on timeout")
	popup.queue_free()

	# Stale presence expires when the peer stops.
	alpha.timeout_s = 0.6
	bravo.stop()
	await _wait(1.5)
	_ok(not alpha.players.has("bravo0002"), "stale LAN entries expire")
	alpha.stop()
	alpha.queue_free()
	bravo.queue_free()

	# Party notices (leader -> member state) over UDP.
	var leader := LanPresence.new()
	var member := LanPresence.new()
	add_child(leader)
	add_child(member)
	leader.configure({"playerId": "leader01", "name": "Leader", "avatarId": "av_01", "appearance": {}})
	member.configure({"playerId": "member01", "name": "Member", "avatarId": "av_02", "appearance": {}})
	leader.start(47211)
	member.start(47212)
	leader.add_direct_peer("127.0.0.1", 47212)
	member.add_direct_peer("127.0.0.1", 47211)
	await _wait(1.2)
	var notice := {"kind": "", "payload": {}}
	member.notice_received.connect(func(kind: String, payload: Dictionary) -> void:
		notice["kind"] = kind
		notice["payload"] = payload)
	_ok(leader.send_notice("member01", "party_state", {
		"partyId": "abc123", "leaderId": "leader01",
		"members": [{"playerId": "leader01", "name": "Leader"}],
	}), "party state notice queued")
	await _wait(0.8)
	_ok(str(notice["kind"]) == "party_state", "member received the party state notice")
	leader.stop()
	member.stop()
	leader.queue_free()
	member.queue_free()
