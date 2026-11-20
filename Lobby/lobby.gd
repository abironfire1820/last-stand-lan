extends Node3D
## Lobby (blueprint section 3): party table, profile, settings, LAN presence,
## invites, party roster and the Normal TDM / Room entry points.

var _table: PartyTable
var _profile_button: Button
var _invite_panel: InvitePanel
var _invite_popup: InvitePopup
var _profile_panel: ProfilePanel
var _loadout_panel: LoadoutPanel
var _settings_panel: SettingsPanel
var _normal_button: Button
var _room_button: Button
var _hint: Label
var _party_title: Label
var _party_rows: VBoxContainer
var _leave_button: Button
var _presence: LanPresence
var _last_rows: Array = []
var _room_panel: RoomPanel
var _capacity_monitor: CapacityMonitor


func _ready() -> void:
	_build_world()
	_build_ui()
	_start_lan()
	_refresh_party()
	_capacity_monitor = CapacityMonitor.new()
	_capacity_monitor.configure(DataStore.capacity_config())
	_capacity_monitor.start_probe()


func _exit_tree() -> void:
	if _presence != null:
		_presence.stop()


func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.05, 0.07, 0.09)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.45, 0.52, 0.62)
	environment.ambient_light_energy = 0.8
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -30, 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = false
	add_child(sun)

	var camera := Camera3D.new()
	camera.position = Vector3(0, 3.0, 5.6)
	camera.rotation_degrees = Vector3(-18, 0, 0)
	camera.fov = 60.0
	camera.current = true
	add_child(camera)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(24, 24)
	floor_mesh.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.10, 0.13, 0.16)
	material.roughness = 1.0
	floor_mesh.material_override = material
	add_child(floor_mesh)

	_table = PartyTable.new()
	add_child(_table)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	_profile_button = UIKit.button("—", Vector2(230, 54))
	_profile_button.pressed.connect(func() -> void: _open_profile())
	root.add_child(_profile_button)
	_anchor(_profile_button, Vector2(0, 0), Rect2(20, 18, 230, 54))

	var settings_button := UIKit.button("SETTINGS", Vector2(150, 48))
	settings_button.pressed.connect(func() -> void: _open_settings())
	root.add_child(settings_button)
	_anchor(settings_button, Vector2(1, 0), Rect2(-170, 20, 150, 48))

	var inventory_button := UIKit.button("INVENTORY", Vector2(170, 48))
	inventory_button.pressed.connect(func() -> void: _open_profile())
	root.add_child(inventory_button)
	_anchor(inventory_button, Vector2(0, 0.5), Rect2(20, -24, 170, 48))

	var loadout_button := UIKit.button("LOADOUT", Vector2(170, 48))
	loadout_button.pressed.connect(func() -> void: _loadout_panel.open())
	root.add_child(loadout_button)
	_anchor(loadout_button, Vector2(0, 0.5), Rect2(20, 36, 170, 48))

	_build_party_panel(root)

	_invite_panel = InvitePanel.new()
	root.add_child(_invite_panel)
	_anchor(_invite_panel, Vector2(1, 0.5), Rect2(-350, -170, 330, 340))
	_invite_panel.invite_requested.connect(_on_invite_requested)
	_invite_panel.manual_peer_requested.connect(_on_manual_peer_requested)

	_invite_popup = InvitePopup.new()
	root.add_child(_invite_popup)
	_anchor(_invite_popup, Vector2(1, 0.5), Rect2(-370, -360, 350, 150))
	_invite_popup.answered.connect(_on_invite_answered)

	var mode_row := HBoxContainer.new()
	mode_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mode_row.add_theme_constant_override("separation", 16)
	root.add_child(mode_row)
	_anchor(mode_row, Vector2(0.5, 1), Rect2(-360, -132, 720, 60))

	_normal_button = UIKit.button("NORMAL TDM", Vector2(260, 60), true)
	_normal_button.pressed.connect(_start_normal_tdm)
	mode_row.add_child(_normal_button)

	_room_button = UIKit.button("ROOM", Vector2(200, 60))
	_room_button.pressed.connect(_open_room_panel)
	mode_row.add_child(_room_button)

	_hint = UIKit.label("Normal TDM: your party vs bots. First team to 40 kills wins — no timer.",
		13, UIKit.TEXT_DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_hint)
	_anchor(_hint, Vector2(0.5, 1), Rect2(-520, -58, 1040, 22))

	_loadout_panel = LoadoutPanel.new()
	root.add_child(_loadout_panel)
	_loadout_panel.set_anchors_preset(Control.PRESET_FULL_RECT)

	_profile_panel = ProfilePanel.new()
	_profile_panel.visible = false
	root.add_child(_profile_panel)
	_profile_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_profile_panel.closed.connect(_refresh_party)
	_profile_panel.changed.connect(_refresh_party)

	_settings_panel = SettingsPanel.new()
	_settings_panel.visible = false
	root.add_child(_settings_panel)
	_settings_panel.set_anchors_preset(Control.PRESET_FULL_RECT)

	_room_panel = RoomPanel.new()
	root.add_child(_room_panel)
	_room_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_room_panel.closed.connect(func() -> void: _refresh_party())


func _build_party_panel(root: Control) -> void:
	var frame := UIKit.panel(root, Vector2(300, 210))
	_anchor(frame, Vector2(0, 0.5), Rect2(20, 96, 300, 210))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	frame.add_child(box)
	_party_title = UIKit.label("PARTY  1 / 8", 15, UIKit.ACCENT)
	box.add_child(_party_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 130)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_party_rows = VBoxContainer.new()
	_party_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_party_rows.add_theme_constant_override("separation", 4)
	scroll.add_child(_party_rows)
	_leave_button = UIKit.button("LEAVE PARTY", Vector2(180, 36))
	_leave_button.pressed.connect(_leave_party)
	box.add_child(_leave_button)


func _start_lan() -> void:
	Party.refresh_self()
	Party.changed.connect(_on_party_changed)
	_presence = LanPresence.new()
	add_child(_presence)
	_presence.configure(ProfileStore.profile)
	_presence.players_changed.connect(_on_players_changed)
	_presence.invite_received.connect(_on_invite_received)
	_presence.invite_reply_received.connect(_on_invite_reply)
	_presence.notice_received.connect(_on_notice)
	_presence.invite_sent.connect(func(_id: String) -> void:
		_hint.text = "Invite sent — waiting for a reply…")
	_presence.status_changed.connect(func(text: String) -> void:
		if text != "":
			_hint.text = text)
	_room_panel.presence = _presence
	_invite_popup.timeout_s = float(DataStore.network_config().get("invite_timeout_s", 15.0))
	_presence.set_party("lobby", Party.party_id)
	if not _presence.start(int(SettingsStore.get_value("network", "port", 45871))):
		_hint.text = "LAN discovery could not start on this device (UDP port busy or blocked)."


func _refresh_party() -> void:
	var avatar := DataStore.get_avatar(str(ProfileStore.profile.get("avatarId", "")))
	_profile_button.text = "%s  ·  %s" % [
		ProfileStore.display_name(), str(avatar.get("name", "Avatar"))]
	_table.set_members(Party.members)
	_rebuild_party_rows()
	if _presence != null:
		_presence.set_party("party" if Party.member_count() > 1 else "lobby", Party.party_id)
	if _invite_panel != null:
		_invite_panel.set_presence(_last_rows, Party.member_ids())


func _rebuild_party_rows() -> void:
	if _party_rows == null:
		return
	for child in _party_rows.get_children():
		child.queue_free()
	_party_title.text = "PARTY  %d / %d" % [Party.member_count(), Party.max_size]
	for member in Party.members:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var is_leader := str(member.get("playerId", "")) == Party.leader_id
		var name_text := str(member.get("name", "Player"))
		if is_leader:
			name_text = "★ " + name_text
		if str(member.get("playerId", "")) == Party.self_id:
			name_text += " (you)"
		var label := UIKit.label(name_text, 14, UIKit.TEXT)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(label)
		if Party.is_leader() and not is_leader and str(member.get("playerId", "")) != Party.self_id:
			var kick := UIKit.button("KICK", Vector2(58, 28))
			var member_id := str(member.get("playerId", ""))
			kick.pressed.connect(func() -> void: _kick_member(member_id))
			row.add_child(kick)
		_party_rows.add_child(row)
	_leave_button.disabled = Party.member_count() <= 1


# --- LAN events -------------------------------------------------------------

func _on_players_changed(rows: Array) -> void:
	_last_rows = rows
	var filtered: Array = []
	for row in rows:
		if str(row.get("playerId", "")) != Party.self_id:
			filtered.append(row)
	_invite_panel.set_presence(filtered, Party.member_ids())
	if _room_panel != null:
		_room_panel.lan_rows = rows
		_room_panel.refresh()


func _on_invite_requested(player_id: String) -> void:
	if not Party.is_leader():
		_hint.text = "Only the party leader can invite new players."
		return
	if Party.is_full():
		_hint.text = "Your party is full (%d players)." % Party.max_size
		return
	if _presence == null or not _presence.send_invite(player_id):
		_hint.text = "That player is no longer on the LAN."


func _on_manual_peer_requested(address: String) -> void:
	if _presence == null:
		return
	if _presence.add_direct_peer(address, int(SettingsStore.get_value("network", "port", 45871))):
		_hint.text = "Sending presence to %s…" % address


func _on_invite_received(record: Dictionary, message_id: String) -> void:
	_invite_popup.show_invite(record, message_id)


func _on_invite_answered(accepted: bool, record: Dictionary, message_id: String) -> void:
	var from_id := str(record.get("playerId", ""))
	if accepted:
		if Party.is_full():
			if _presence != null:
				_presence.send_invite_reply(from_id, message_id, false, "full")
			_hint.text = "Your party is full — invite declined."
			return
		Party.join_remote_party(record)
		if _presence != null:
			_presence.send_invite_reply(from_id, message_id, true)
			_presence.set_party("party", Party.party_id)
		_hint.text = "Joined %s's party." % str(record.get("name", "Player"))
	else:
		if _presence != null:
			_presence.send_invite_reply(from_id, message_id, false, "declined")
		_hint.text = "Invite declined."


func _on_invite_reply(record: Dictionary, accepted: bool, reason: String, _message_id: String) -> void:
	var name_text := str(record.get("name", "Player"))
	if accepted:
		if Party.add_member(record):
			_hint.text = "%s joined your party." % name_text
		else:
			if _presence != null:
				_presence.send_notice(str(record.get("playerId", "")), "party_full", {})
			_hint.text = "Party is full — %s could not join." % name_text
	elif reason == "full":
		_hint.text = "%s's party is full." % name_text
	else:
		_hint.text = "%s declined the invite." % name_text


func _on_notice(kind: String, payload: Dictionary) -> void:
	match kind:
		"party_state":
			Party.apply_remote_state(payload)
		"party_leave":
			if Party.is_leader():
				var member_id := str(payload.get("memberId", ""))
				if Party.remove_member(member_id):
					_hint.text = "%s left the party." % member_id.substr(0, 6)
					_sync_party_state()
		"kicked":
			Party.clear_to_local()
			if _presence != null:
				_presence.set_party("lobby", Party.party_id)
			_hint.text = "You were removed from the party."
		"party_full":
			Party.clear_to_local()
			if _presence != null:
				_presence.set_party("lobby", Party.party_id)
			_hint.text = "That party filled up — you are back on your own."
		"room_request", "room_accept", "room_state", "room_denied", "room_kicked", "room_leave", "room_start":
			if _room_panel != null:
				_room_panel.handle_notice(kind, payload, str(payload.get("fromId", "")))


func _kick_member(member_id: String) -> void:
	if not Party.kick(member_id):
		return
	if _presence != null:
		_presence.send_notice(member_id, "kicked", {})
		_sync_party_state()
	_hint.text = "Member removed."


func _leave_party() -> void:
	if Party.member_count() <= 1:
		return
	var group_id := Party.party_id
	var was_leader := Party.is_leader()
	var previous_leader := Party.leader_id
	var remaining: Array = []
	for member in Party.members:
		if str(member.get("playerId", "")) != Party.self_id:
			remaining.append(member)
	Party.clear_to_local()
	if _presence != null:
		_presence.set_party("lobby", Party.party_id)
		if was_leader and remaining.size() > 0:
			var payload := {
				"partyId": group_id,
				"leaderId": str(remaining[0].get("playerId", "")),
				"maxSize": Party.max_size,
				"members": remaining,
			}
			for member in remaining:
				_presence.send_notice(str(member.get("playerId", "")), "party_state", payload)
		elif not was_leader and previous_leader != "":
			_presence.send_notice(previous_leader, "party_leave", {"memberId": Party.self_id})
	_hint.text = "Left the party."


func _on_party_changed() -> void:
	_refresh_party()
	if _presence != null and Party.is_leader():
		_sync_party_state()


func _sync_party_state() -> void:
	if _presence == null:
		return
	var payload := Party.state_payload()
	for id in Party.member_ids():
		if id != Party.self_id:
			_presence.send_notice(id, "party_state", payload)


# --- navigation -------------------------------------------------------------

func _open_profile() -> void:
	_profile_panel.open()


func _open_settings() -> void:
	_settings_panel.open()


func _start_normal_tdm() -> void:
	Game.make_match_config("bot_tdm")
	SceneFlow.goto_match()


func _open_room_panel() -> void:
	if _room_panel == null:
		return
	_room_panel.capacity = _capacity_monitor.capacity if _capacity_monitor != null else 8
	_room_panel.open()


func _process(delta: float) -> void:
	if _capacity_monitor != null:
		_capacity_monitor.tick(delta * 1000.0)
		if _room_panel != null and _capacity_monitor.probe_done:
			_room_panel.capacity = _capacity_monitor.capacity


func _anchor(node: Control, anchor: Vector2, rect: Rect2) -> void:
	node.anchor_left = anchor.x
	node.anchor_right = anchor.x
	node.anchor_top = anchor.y
	node.anchor_bottom = anchor.y
	node.offset_left = rect.position.x
	node.offset_top = rect.position.y
	node.offset_right = rect.position.x + rect.size.x
	node.offset_bottom = rect.position.y + rect.size.y
