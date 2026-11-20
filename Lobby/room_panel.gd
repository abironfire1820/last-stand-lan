class_name RoomPanel
extends Control
## Room TDM panel (M7): create a room, browse LAN rooms, join, then manage the
## host's roster (teams, bots, kick/move, friendly fire) or wait as a client.
## All rules live in RoomState; this file is UI + LAN notice wiring.

signal closed

var presence: LanPresence
var lan_rows: Array = []
var capacity := 8

var _content: VBoxContainer
var _hint: Label
var _capacity_label: Label
var _room_name := ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var frame := UIKit.panel(self, Vector2(960, 600))
	frame.anchor_left = 0.5
	frame.anchor_right = 0.5
	frame.anchor_top = 0.5
	frame.anchor_bottom = 0.5
	frame.offset_left = -480
	frame.offset_right = 480
	frame.offset_top = -300
	frame.offset_bottom = 300

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	frame.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.add_child(UIKit.section_title("ROOM TDM"))
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(fill)
	var close_button := UIKit.button("CLOSE", Vector2(110, 38))
	close_button.pressed.connect(_close)
	head.add_child(close_button)
	box.add_child(head)

	_capacity_label = UIKit.label("", 13, UIKit.TEXT_DIM)
	box.add_child(_capacity_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	scroll.add_child(_content)

	_hint = UIKit.label("", 14, UIKit.TEXT_DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_hint)


func open() -> void:
	visible = true
	refresh()


func _close() -> void:
	visible = false
	closed.emit()


func refresh() -> void:
	if not is_inside_tree() or _content == null:
		return
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_capacity_label.text = "Host-phone capacity probe: up to %d players (no hard-coded cap, never auto-kicks)." % maxi(capacity, 2)
	var room := Game.room_state
	if room == null:
		_build_lobby()
	elif Game.room_is_host:
		_build_host(room)
	else:
		_build_client(room)


func _build_lobby() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var edit := LineEdit.new()
	edit.placeholder_text = "Room name (optional)"
	edit.text = _room_name
	edit.custom_minimum_size = Vector2(320, 44)
	edit.text_changed.connect(func(text: String) -> void: _room_name = text)
	row.add_child(edit)
	var create := UIKit.button("CREATE ROOM", Vector2(200, 44), true)
	create.pressed.connect(_create_room)
	row.add_child(create)
	_content.add_child(row)
	_content.add_child(UIKit.spacer(6))

	_content.add_child(UIKit.section_title("ROOMS ON YOUR WI-FI"))
	var found := 0
	var seen := {}
	for lan in lan_rows:
		var info: Dictionary = lan.get("room", {})
		if info.is_empty():
			continue
		var host_id := str(info.get("hostId", ""))
		if host_id != str(lan.get("playerId", "")) or seen.has(host_id):
			continue
		seen[host_id] = true
		found += 1
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		var label_text := "%s  ·  host %s  ·  %d/%d" % [
			str(info.get("name", "Room")), str(info.get("hostName", lan.get("name", "Host"))),
			int(info.get("humans", 1)), int(info.get("capacity", 0))]
		var label := UIKit.label(label_text, 15, UIKit.TEXT)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(label)
		var full := int(info.get("entities", 0)) >= int(info.get("capacity", 0))
		var join := UIKit.button("FULL" if full else "JOIN", Vector2(96, 38))
		join.disabled = full
		join.pressed.connect(func() -> void: _join_room(host_id))
		line.add_child(join)
		_content.add_child(line)
	if found == 0:
		_content.add_child(UIKit.label(
			"No rooms found yet. Rooms appear automatically on the same Wi-Fi network; " +
			"routers with client isolation hide them (use a phone hotspot, or add the host IP manually).",
			13, UIKit.TEXT_DIM))


func _build_host(room: RoomState) -> void:
	_content.add_child(UIKit.label("%s  ·  host %s  ·  port %d" % [
		room.room_name, room.host_name, room.port], 17, UIKit.TEXT))
	var entities := room.total_entities()
	var capacity_text := "Players/bots: %d / %d" % [entities, room.capacity]
	var capacity_line := UIKit.label(capacity_text, 14,
		UIKit.DANGER if entities >= room.capacity else UIKit.TEXT_DIM)
	_content.add_child(capacity_line)
	if entities >= room.capacity:
		_content.add_child(UIKit.label(
			"At capacity: new joins are refused. Remove a bot or raise capacity by freeing the host phone.",
			13, UIKit.DANGER))
	_content.add_child(UIKit.spacer(4))

	var teams := HBoxContainer.new()
	teams.add_theme_constant_override("separation", 18)
	teams.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for team in [RoomState.TEAM_BLUE, RoomState.TEAM_RED]:
		teams.add_child(_team_column(room, team))
	_content.add_child(teams)
	_content.add_child(UIKit.spacer(6))

	var options := HBoxContainer.new()
	options.add_theme_constant_override("separation", 14)
	options.add_child(UIKit.toggle_row("Friendly fire", room.friendly_fire,
		func(on: bool) -> void:
			room.friendly_fire = on
			_after_change()))
	var balance := UIKit.button("BALANCE WITH BOTS", Vector2(210, 40))
	balance.pressed.connect(func() -> void:
		room.balance_teams_with_bots()
		_after_change())
	options.add_child(balance)
	_content.add_child(options)

	var start := UIKit.button("START MATCH  (first to %d)" % Game.KILL_LIMIT, Vector2(320, 52), true)
	start.disabled = not room.can_start()
	start.pressed.connect(_start_match)
	_content.add_child(start)
	if not room.can_start():
		_content.add_child(UIKit.label("Start blocked: each team needs at least one human or bot.",
			13, UIKit.DANGER))
	var leave := UIKit.button("CLOSE ROOM", Vector2(170, 40))
	leave.pressed.connect(_close_room)
	_content.add_child(leave)


func _team_column(room: RoomState, team: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(UIKit.label("%s  (%d)" % [Game.team_name(team).to_upper(), room.team_size(team)],
		16, Game.team_color(team)))
	var bot_row := HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 6)
	bot_row.add_child(UIKit.label("BOTS %d" % int(room.bots[team]), 14, UIKit.TEXT_DIM))
	var remove := UIKit.button("–", Vector2(38, 30))
	remove.pressed.connect(func() -> void:
		room.remove_bot(team)
		_after_change())
	bot_row.add_child(remove)
	var add := UIKit.button("+", Vector2(38, 30))
	add.pressed.connect(func() -> void:
		room.add_bot(team)
		_after_change())
	bot_row.add_child(add)
	column.add_child(bot_row)
	var other := RoomState.TEAM_RED if team == RoomState.TEAM_BLUE else RoomState.TEAM_BLUE
	for member in room.teams[team]:
		var member_id := str(member.get("playerId", ""))
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		var name_text := str(member.get("name", "Player"))
		if member_id == room.host_id:
			name_text = "★ " + name_text
		var label := UIKit.label(name_text, 14, UIKit.TEXT)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(label)
		var move := UIKit.button("→ %s" % Game.team_name(other).substr(0, 1), Vector2(46, 28))
		move.disabled = member_id == room.host_id
		move.pressed.connect(func() -> void:
			room.move_to(member_id, other)
			_after_change())
		line.add_child(move)
		var kick := UIKit.button("KICK", Vector2(54, 28))
		kick.disabled = member_id == room.host_id
		kick.pressed.connect(func() -> void:
			if room.kick(member_id):
				if presence != null:
					presence.send_notice(member_id, "room_kicked", {"reason": "kicked"})
				_after_change())
		line.add_child(kick)
		column.add_child(line)
	if room.teams[team].is_empty():
		column.add_child(UIKit.label("no humans", 13, UIKit.TEXT_DIM))
	return column


func _build_client(room: RoomState) -> void:
	_content.add_child(UIKit.label("%s  ·  host %s" % [room.room_name, room.host_name], 17, UIKit.TEXT))
	_content.add_child(UIKit.label("Waiting for the host to start. Your team is set by the host.",
		14, UIKit.TEXT_DIM))
	for team in [RoomState.TEAM_BLUE, RoomState.TEAM_RED]:
		_content.add_child(UIKit.label("%s  (%d)" % [Game.team_name(team).to_upper(), room.team_size(team)],
			15, Game.team_color(team)))
		for member in room.teams[team]:
			var name_text := str(member.get("name", "Player"))
			if str(member.get("playerId", "")) == str(ProfileStore.profile.get("playerId", "")):
				name_text += " (you)"
			_content.add_child(UIKit.label("  " + name_text, 14, UIKit.TEXT))
		if int(room.bots[team]) > 0:
			_content.add_child(UIKit.label("  BOTS × %d" % int(room.bots[team]), 13, UIKit.TEXT_DIM))
	var leave := UIKit.button("LEAVE ROOM", Vector2(170, 40))
	leave.pressed.connect(_leave_room)
	_content.add_child(leave)


# --- actions ----------------------------------------------------------------

func _create_room() -> void:
	var room := RoomState.new()
	room.max_bots_per_team = 4
	var port := int(DataStore.network_config().get("discovery_port", 45871)) + 1
	room.create(ProfileStore.profile, _room_name, "yard", maxi(capacity, 2), port)
	# Party members enter together on Blue.
	for member in Party.members:
		var id := str(member.get("playerId", ""))
		if id != "" and id != str(ProfileStore.profile.get("playerId", "")):
			room.join(member, RoomState.TEAM_BLUE)
	Game.room_state = room
	Game.room_is_host = true
	_hint.text = "Room created. Share it on your Wi-Fi — party members are already on Blue."
	_after_change()


func _join_room(host_id: String) -> void:
	if presence == null:
		return
	if presence.send_notice(host_id, "room_request", {"record": ProfileStore.profile}):
		_hint.text = "Join request sent…"


func _leave_room() -> void:
	var room := Game.room_state
	if room != null and presence != null and not Game.room_is_host:
		presence.send_notice(room.host_id, "room_leave", {})
	Game.room_state = null
	Game.room_is_host = false
	if presence != null:
		presence.set_room({})
	_hint.text = "Left the room."
	refresh()


func _close_room() -> void:
	var room := Game.room_state
	if room != null and presence != null:
		for id in room.room_teams_by_player().keys():
			if str(id) != str(ProfileStore.profile.get("playerId", "")):
				presence.send_notice(str(id), "room_kicked", {"reason": "host_left"})
	Game.room_state = null
	Game.room_is_host = false
	if presence != null:
		presence.set_room({})
	_hint.text = "Room closed."
	refresh()


func _after_change() -> void:
	var room := Game.room_state
	if room == null:
		return
	if presence != null:
		presence.set_room(room.info() if Game.room_is_host else {})
		if Game.room_is_host:
			for id in room.room_teams_by_player().keys():
				if str(id) != str(ProfileStore.profile.get("playerId", "")):
					presence.send_notice(str(id), "room_state", room.state_payload())
	refresh()


func _start_match() -> void:
	var room := Game.room_state
	if room == null or not room.can_start():
		return
	var host_address := ""
	if presence != null:
		var host_record: Dictionary = presence.players.get(
			str(ProfileStore.profile.get("playerId", "")), {})
		host_address = str(host_record.get("address", ""))
	var config := Game.build_room_match_config(room, true)
	if presence != null:
		for id in room.room_teams_by_player().keys():
			if str(id) != str(ProfileStore.profile.get("playerId", "")):
				presence.send_notice(str(id), "room_start", {
					"hostId": room.host_id,
					"hostAddress": host_address,
					"port": room.port,
					"mapId": room.map_id,
				})
		presence.set_room({})
	_hint.text = "Starting room match…"
	SceneFlow.goto_match()


# --- LAN notices ------------------------------------------------------------

func handle_notice(kind: String, payload: Dictionary, from_id: String) -> void:
	match kind:
		"room_request":
			_host_handle_request(payload, from_id)
		"room_accept":
			_client_apply_state(payload)
			_hint.text = "Joined the room."
		"room_state":
			if not Game.room_is_host:
				_client_apply_state(payload)
		"room_denied":
			_hint.text = "Could not join: %s." % str(payload.get("reason", "unavailable")).replace("_", " ")
		"room_kicked":
			var reason := str(payload.get("reason", "kicked"))
			Game.room_state = null
			Game.room_is_host = false
			if presence != null:
				presence.set_room({})
			_hint.text = "You were removed from the room." if reason == "kicked" else "The host closed the room."
			refresh()
		"room_leave":
			var room := Game.room_state
			if room != null and Game.room_is_host and room.leave(from_id):
				_after_change()
				_hint.text = "A player left the room."
		"room_start":
			_client_start(payload)
			return
	refresh()


func _host_handle_request(payload: Dictionary, requester_id: String) -> void:
	if presence == null:
		return
	var room := Game.room_state
	if room == null or not Game.room_is_host:
		presence.send_notice(requester_id, "room_denied", {"reason": "no_room"})
		return
	if not room.can_join():
		presence.send_notice(requester_id, "room_denied", {"reason": "full"})
		return
	var record: Dictionary = payload.get("record", {})
	if record.is_empty():
		record = {"playerId": requester_id, "name": requester_id}
	record["playerId"] = str(record.get("playerId", requester_id))
	if room.join(record) == -1:
		presence.send_notice(requester_id, "room_denied", {"reason": "full"})
		return
	presence.send_notice(requester_id, "room_accept", room.state_payload())
	_hint.text = "%s joined the room." % str(record.get("name", "Player"))
	_after_change()


func _client_apply_state(payload: Dictionary) -> void:
	var state := RoomState.new()
	state.apply_state(payload)
	Game.room_state = state
	Game.room_is_host = false


func _client_start(payload: Dictionary) -> void:
	var room := Game.room_state
	if room == null:
		return
	var host_address := str(payload.get("hostAddress", ""))
	if host_address == "" and presence != null:
		host_address = str(presence.players.get(room.host_id, {}).get("address", ""))
	Game.build_room_match_config(room, false, host_address)
	Game.match_config["net_port"] = int(payload.get("port", room.port))
	_hint.text = "Joining the match…"
	SceneFlow.goto_match()
