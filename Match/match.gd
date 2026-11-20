extends Node3D
## Match controller. Three modes share one spawn/score/result flow:
##  - offline: local player (+ bot teammates) vs Medium bots
##  - host: authoritative listen server; local player + remote players + bots
##  - client: predicted local movement, snapshots for everyone else
## First team to the kill limit wins; there is no timer anywhere.

const PLAYER_SCENE := preload("res://Character/player.tscn")
const BOT_SCRIPT := preload("res://Character/bot.gd")
const RESPAWN_DELAY := 3.0
const SNAPSHOT_HZ := 18.0
const INPUT_HZ := 30.0
const HOST_ENTITY_ID := 1
const BOT_ENTITY_BASE := 100
const PLAYER_ENTITY_BASE := 2
const POSITION_TOLERANCE := 0.6

var config: Dictionary = {}
var kill_limit := Game.KILL_LIMIT
var score: Dictionary = {Game.TEAM_BLUE: 0, Game.TEAM_RED: 0}

var player: Player = null
var net_role := "offline"

var _hud: Hud
var _touch: TouchControls
var _spawns: Dictionary = {}
var _bots: Array[Bot] = []
var _respawn_left := -1.0
var _match_over := false
var _preview: TrajectoryPreview
var _perf_timer := 0.0

# --- networking state -------------------------------------------------------
var _session: NetSession = null
var _capacity: CapacityMonitor
var _remote_players: Dictionary = {}   # peer_id -> Player
var _remote_ids: Dictionary = {}       # peer_id -> entity id
var _last_buttons2: Dictionary = {}    # peer_id -> int
var _net_respawn: Dictionary = {}      # peer_id -> seconds left
var _held_slots: Dictionary = {}       # playerId -> {player, entityId, team, expires}
var _id_nodes: Dictionary = {}         # entity id -> damageable node
var _node_ids: Dictionary = {}         # damageable node -> entity id
## Counters used by the network tests to prove gunfire audio replication.
var shot_events_broadcast := 0
var shot_events_received := 0
var _next_player_id := PLAYER_ENTITY_BASE
var _next_bot_id := BOT_ENTITY_BASE
var _history := LagComp.new()
var _history_tick := 0
var _snapshot_left := 0.0
var _input_left := 0.0
var _input_seq := 0
var _tick := 0
var _latest_snapshot_tick := -1
var _welcome := false
var _local_entity_id := HOST_ENTITY_ID
var _net_names: Dictionary = {}
var _host_left_handled := false
var _avatars: Dictionary = {}          # entity id -> NetAvatar
var _grenade_proxies: Array = []
var _was_cooking := false
var _interp_s := 0.1
var _capacity_left := 0.0


func _ready() -> void:
	config = Game.match_config
	if config.is_empty():
		config = Game.make_match_config()
	kill_limit = int(config.get("kill_limit", Game.KILL_LIMIT))
	net_role = str(config.get("net_role", "offline"))
	_interp_s = float(DataStore.network_config().get("interpolation_ms", 100)) / 1000.0

	_build_environment()
	_spawns = TestMap.build(self, str(config.get("map_id", "yard")))
	if net_role == "client":
		_spawn_player()
		_build_hud()
		_setup_client_network()
		Game.last_result = {}
		return

	_build_navigation()
	_spawn_player()
	_spawn_bots()
	_build_trajectory_preview()
	_build_hud()
	if net_role == "host":
		_setup_host_network()
	Game.last_result = {}


func _process(delta: float) -> void:
	if _match_over:
		return
	if net_role == "host":
		_host_network_tick(delta)
	elif net_role == "client":
		_client_network_tick(delta)
	_update_preview()
	_perf_timer -= delta
	if _perf_timer <= 0.0:
		_perf_timer = 1.0
		Game.perf = perf_report()
	if _respawn_left > 0.0:
		_respawn_left -= delta
		_hud.show_respawn(_respawn_left)
		if _respawn_left <= 0.0:
			_respawn_player()


func _physics_process(_delta: float) -> void:
	if net_role != "host" or _match_over:
		return
	_history_tick += 1
	_history.record_tick(_history_tick, _history_entries())


func _spawn_player() -> void:
	player = PLAYER_SCENE.instantiate()
	player.team = int(config.get("local_team", Game.TEAM_BLUE))
	player.is_local = true
	add_child(player)
	player.setup(player.team, true, ProfileStore.display_name(), ProfileStore.appearance())
	player.global_position = _pick_spawn(player.team)
	player.camera_rig.yaw = PI * 0.5
	player.died.connect(_on_player_died)
	player.respawned.connect(_on_player_respawned)
	player.grenade_thrown.connect(_on_grenade_thrown)
	player.grenade_cooked_off.connect(_on_grenade_cooked_off)
	player.spawned_shot.connect(func() -> void: _on_gunshot_source(player))
	_local_entity_id = HOST_ENTITY_ID
	_id_nodes[HOST_ENTITY_ID] = player
	_node_ids[player] = HOST_ENTITY_ID


func _build_navigation() -> void:
	var region := NavSetup.build(self, str(config.get("map_id", "yard")), TestMap.GEOMETRY_VERSION)
	if region.navigation_mesh.get_polygon_count() == 0:
		push_warning("Match: navmesh bake produced no polygons, bots use direct steering")


func _spawn_bots() -> void:
	var bot_config := DataStore.bots_medium()
	var names: Array = bot_config.get("names", [])
	var max_bots := int(bot_config.get("max_bots", 8))
	var red_count := mini(int(config.get("red_size", 4)), max_bots)
	var blue_count := mini(int(config.get("blue_bots", 0)), maxi(max_bots - red_count, 0))
	_spawn_bot_team(Game.TEAM_RED, red_count, names, 0)
	_spawn_bot_team(Game.TEAM_BLUE, blue_count, names, red_count)


## Normal TDM: the party (Blue) is topped up with bot teammates and Red is all bots.
func _spawn_bot_team(team: int, count: int, names: Array, name_offset: int) -> void:
	var spawns: Array = _spawns.get("spawns_red" if team == Game.TEAM_RED else "spawns_blue", [])
	var patrol := _patrol_points(team)
	for i in count:
		var index := name_offset + i
		var bot: Bot = BOT_SCRIPT.new()
		bot.team = team
		add_child(bot)
		var label := str(names[index % names.size()]) if names.size() > 0 else "Bot %d" % (index + 1)
		bot.setup(team, label)
		bot.patrol_points = patrol
		var spot: Vector3 = spawns[i % spawns.size()] if spawns.size() > 0 else Vector3(26, 0.1, 18)
		bot.global_position = spot + Vector3(0, 0, float(i) * 1.4)
		bot.died.connect(_on_bot_died)
		bot.respawn_requested.connect(_on_bot_respawn_requested)
		bot.fired_shot.connect(func() -> void: _on_gunshot_source(bot))
		bot.grenade_requested.connect(func(grenade_data: GrenadeData, origin: Vector3, direction: Vector3, fuse_s: float) -> void:
			_spawn_grenade(grenade_data, origin, direction, fuse_s, bot.team, bot))
		_bots.append(bot)
		_id_nodes[_next_bot_id] = bot
		_node_ids[bot] = _next_bot_id
		_next_bot_id += 1


func _patrol_points(team: int) -> Array:
	var points: Array = []
	var x := 18.0 if team == Game.TEAM_RED else -18.0
	var zs := [-24.0, -10.0, 4.0, 18.0, 28.0]
	for z in zs:
		points.append(Vector3(x, 0.1, z))
	points.append(Vector3(4.0 if team == Game.TEAM_RED else -4.0, 0.1, 0.0))
	return points


func _build_environment() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.71, 0.79)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.76, 0.82)
	environment.ambient_light_energy = 0.95
	environment.fog_enabled = false
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 1.05
	sun.shadow_enabled = false
	add_child(sun)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_hud = Hud.new()
	layer.add_child(_hud)
	_touch = TouchControls.new()
	_hud.attach_touch_controls(_touch)
	_touch.setup(player)
	_hud.setup(player)
	_hud.set_score(score[Game.TEAM_BLUE], score[Game.TEAM_RED], kill_limit)
	_hud.enable_tutorial(net_role == "offline")
	_hud.pause_pressed.connect(_toggle_pause)
	_hud.edit_hud_requested.connect(_open_hud_editor)
	_hud.leave_match_requested.connect(_leave_match)
	_hud.rematch_requested.connect(_rematch)
	_touch.pause_requested.connect(_toggle_pause)
	if net_role == "host":
		_hud.set_network_status("HOST · waiting for probes")


func _on_grenade_thrown(grenade_data: GrenadeData, origin: Vector3, direction: Vector3, fuse_s: float) -> void:
	_spawn_grenade(grenade_data, origin, direction, fuse_s, player.team, player)


func _on_grenade_cooked_off(grenade_data: GrenadeData, origin: Vector3, direction: Vector3) -> void:
	_spawn_grenade(grenade_data, origin, direction, 0.02, player.team, player)


func _spawn_grenade(grenade_data: GrenadeData, origin: Vector3, direction: Vector3,
		fuse_s: float, team: int, thrower: Node) -> void:
	if net_role == "client":
		return  # the host owns grenade simulation and replicates it
	var grenade := Grenade.new()
	add_child(grenade)
	grenade.global_position = origin
	grenade.setup(grenade_data, thrower, team, grenade_data.throw_velocity(direction), fuse_s)


func _build_trajectory_preview() -> void:
	_preview = TrajectoryPreview.new()
	add_child(_preview)


func _update_preview() -> void:
	if _preview == null or player == null:
		return
	if player.cooking and player.alive:
		_preview.show_path(player.throw_preview_points())
	elif _preview.is_showing():
		_preview.hide_path()


## Gunshots are audible through walls: enemy bots investigate the noise.
func _on_gunshot_source(source: Node3D) -> void:
	if source == null or not is_instance_valid(source):
		return
	var source_team := int(source.get("team"))
	for bot in _bots:
		if bot.team != source_team:
			bot.hear_noise(source.global_position)
	var weapon_id := ""
	if source is Player:
		var weapon = source.current_weapon()
		if weapon != null:
			weapon_id = weapon.data.id
	elif source is Bot:
		weapon_id = source.weapon_id()
	Sfx.play_weapon(weapon_id, source.global_position + Vector3.UP * 1.2)
	if net_role == "host" and _session != null:
		var entity_id := int(_node_ids.get(source, -1))
		if entity_id > 0:
			# Unreliable: a lost shot sound is harmless, a reliable stream of them is not.
			_session.broadcast(NetProtocol.encode_event("shot", {
				"id": entity_id,
				"weapon": weapon_id,
			}), false)
			shot_events_broadcast += 1


func perf_report() -> Dictionary:
	var total := 0.0
	for bot in _bots:
		total += bot.get_ai_cost_ms()
	var humans := 1 + _remote_players.size()
	var report := {
		"bots": _bots.size(),
		"humans": humans,
		"bot_ai_ms_total": total,
		"per_bot_ai_ms": total / maxf(float(_bots.size()), 1.0),
		"fps": Engine.get_frames_per_second(),
		"entities": _bots.size() + humans,
	}
	if _capacity != null:
		report["host_capacity"] = _capacity.status()
	return report


# --- scoring ----------------------------------------------------------------

func _on_player_died(_victim: Player, attacker: Node) -> void:
	if attacker != null and attacker != player:
		score[Game.TEAM_RED] += 1
		_hud.add_kill_feed(str(attacker.get("display_name")), player.display_name,
			Game.team_color(Game.TEAM_RED))
		_hud.set_score(score[Game.TEAM_BLUE], score[Game.TEAM_RED], kill_limit)
		_check_end()
	Sfx.play_3d("death", player.global_position)
	_respawn_left = RESPAWN_DELAY
	_hud.show_respawn(RESPAWN_DELAY)


func _on_player_respawned() -> void:
	_hud.hide_respawn()


func _on_bot_died(victim: Node, attacker: Node) -> void:
	if _match_over:
		return
	Sfx.play_3d("death", (victim as Node3D).global_position)
	var victim_team := int(victim.get("team"))
	var scorer := Game.enemy_of(victim_team)
	score[scorer] = int(score[scorer]) + 1
	var killer := str(victim.get("display_name"))
	if attacker is Player:
		attacker.kills += 1
		killer = attacker.display_name
	elif attacker is Bot:
		killer = attacker.display_name
	_hud.add_kill_feed(killer, str(victim.get("display_name")), Game.team_color(scorer))
	_hud.set_score(score[Game.TEAM_BLUE], score[Game.TEAM_RED], kill_limit)
	if net_role == "host":
		_broadcast_event("kill", {
			"killer": killer,
			"victim": str(victim.get("display_name")),
			"team": scorer,
		})
	_check_end()


func _on_bot_respawn_requested(bot: Node) -> void:
	if _match_over or not (bot is Bot):
		return
	var bot_team := int(bot.get("team"))
	var spot := _pick_spawn(bot_team)
	(bot as Bot).respawn_at(spot, PI * 0.5 if bot_team == Game.TEAM_RED else -PI * 0.5)
	Sfx.play_3d("spawn", spot)


func _check_end() -> void:
	for team in [Game.TEAM_BLUE, Game.TEAM_RED]:
		if int(score[team]) >= kill_limit:
			_end_match(team)
			return


func _end_match(winner: int) -> void:
	if _match_over:
		return
	_match_over = true
	_respawn_left = -1.0
	var result := _build_result(winner)
	Game.last_result = result
	_hud.show_result(result)
	get_tree().paused = true
	if net_role == "host" and _session != null:
		_session.broadcast(NetProtocol.encode_event("match_end", result), true)


func _build_result(winner: int) -> Dictionary:
	var entries: Array = []
	entries.append({
		"id": ProfileStore.player_id(),
		"name": ProfileStore.display_name(),
		"team": player.team,
		"kills": player.kills,
		"deaths": player.deaths,
		"damage": int(player.damage_dealt),
		"bot": false,
	})
	for peer_id in _remote_players.keys():
		var remote: Player = _remote_players[peer_id]
		entries.append({
			"id": str(peer_id),
			"name": remote.display_name,
			"team": remote.team,
			"kills": remote.kills,
			"deaths": remote.deaths,
			"damage": int(remote.damage_dealt),
			"bot": false,
		})
	for i in _bots.size():
		var bot := _bots[i]
		entries.append({
			"id": "bot_%d" % i,
			"name": bot.display_name,
			"team": bot.team,
			"kills": bot.kills,
			"deaths": bot.deaths,
			"damage": int(bot.damage_dealt),
			"bot": true,
		})
	entries.sort_custom(_sort_by_kills)
	var mvp := ""
	if entries.size() > 0:
		mvp = str(entries[0]["id"])
	return {
		"winner_team": winner,
		"local_team": player.team,
		"score_blue": score[Game.TEAM_BLUE],
		"score_red": score[Game.TEAM_RED],
		"kill_limit": kill_limit,
		"players": entries,
		"mvp_id": mvp,
	}


func _sort_by_kills(a: Dictionary, b: Dictionary) -> bool:
	if int(a["kills"]) != int(b["kills"]):
		return int(a["kills"]) > int(b["kills"])
	return int(a["damage"]) > int(b["damage"])


func _pick_spawn(team: int) -> Vector3:
	var spots: Array = _spawns.get("spawns_blue" if team == Game.TEAM_BLUE else "spawns_red", [])
	if spots.is_empty():
		return Vector3.ZERO
	var enemies: Array[Vector3] = []
	if player != null and player.team != team and player.alive:
		enemies.append(player.global_position)
	for peer_id in _remote_players.keys():
		var remote: Player = _remote_players[peer_id]
		if remote != null and is_instance_valid(remote) and remote.team != team and remote.alive:
			enemies.append(remote.global_position)
	for bot in _bots:
		if bot.team != team and bot.alive:
			enemies.append(bot.global_position)
	var best: Vector3 = spots[0]
	var best_distance := -1.0
	for spot in spots:
		var min_distance := 9999.0
		for enemy in enemies:
			min_distance = minf(min_distance, spot.distance_to(enemy))
		if min_distance > best_distance:
			best_distance = min_distance
			best = spot
	return best


func _respawn_player() -> void:
	_respawn_left = -1.0
	_hud.hide_respawn()
	player.respawn_at(_pick_spawn(player.team))
	player.camera_rig.yaw = PI * 0.5 if player.team == Game.TEAM_BLUE else -PI * 0.5
	Sfx.play_3d("spawn", player.global_position)


func _toggle_pause() -> void:
	if _match_over:
		return
	_hud.toggle_pause()
	get_tree().paused = _hud.is_paused()


func _open_hud_editor() -> void:
	if _hud == null:
		return
	_hud.hide_pause()
	var editor := HudEditor.new()
	editor.provider = _hud
	_hud.add_child(editor)
	editor.set_anchors_preset(Control.PRESET_FULL_RECT)
	editor.closed.connect(func() -> void:
		editor.queue_free()
		if not _match_over:
			_hud.show_pause())


func _leave_match() -> void:
	get_tree().paused = false
	if _session != null:
		_session.close()
	SceneFlow.goto_lobby()


func _rematch() -> void:
	get_tree().paused = false
	if _session != null:
		_session.close()
	get_tree().reload_current_scene()


# ===========================================================================
# HOST
# ===========================================================================

func _setup_host_network() -> void:
	_session = NetSession.new()
	add_child(_session)
	_session.packet_received.connect(_on_host_packet)
	_session.peer_disconnected.connect(_on_host_peer_left)
	_session.peer_connected.connect(func(peer_id: int) -> void:
		print("host: peer %d connected" % peer_id))
	_capacity = CapacityMonitor.new()
	_capacity.configure(DataStore.capacity_config())
	_capacity.start_probe()
	var port := int(config.get("net_port", int(DataStore.network_config().get("discovery_port", 45871)) + 1))
	if not _session.host(port, 16):
		_hud.set_network_status("HOST failed on port %d" % port)
		return
	_snapshot_left = 0.0
	_broadcast_roster()
	if Game.last_result.is_empty():
		Game.perf["net_role"] = "host"


func _host_network_tick(delta: float) -> void:
	_snapshot_left -= delta
	if _snapshot_left <= 0.0:
		_snapshot_left = 1.0 / SNAPSHOT_HZ
		_broadcast_snapshot()
	# Remote respawn timers.
	for peer_id in _net_respawn.keys():
		_net_respawn[peer_id] = float(_net_respawn[peer_id]) - delta
		if float(_net_respawn[peer_id]) <= 0.0:
			_net_respawn.erase(peer_id)
			var remote: Player = _remote_players.get(peer_id)
			if remote != null and is_instance_valid(remote):
				remote.respawn_at(_pick_spawn(remote.team), PI * 0.5 if remote.team == Game.TEAM_BLUE else -PI * 0.5)
	# Slot hold expiry.
	for player_id in _held_slots.keys():
		var held: Dictionary = _held_slots[player_id]
		if float(held.get("expires", 0.0)) <= _now_seconds():
			_free_held_slot(player_id)
	_capacity.tick(delta * 1000.0)
	_capacity_left -= delta
	if _capacity_left <= 0.0:
		_capacity_left = 1.0
		var status := _capacity.status()
		var text := "HOST %d clients · p95 %.0f ms · cap %d" % [
			_session.client_count(), float(status["p95_ms"]), int(status["capacity"])]
		if bool(status["critical"]):
			text += " · AT CAPACITY"
		elif bool(status["warning"]):
			text += " · high load"
		_hud.set_network_status(text)


func _on_host_packet(peer_id: int, message: Dictionary) -> void:
	match int(message.get("type", 0)):
		NetProtocol.T_HELLO:
			_host_accept_client(peer_id, message)
		NetProtocol.T_INPUT:
			_host_apply_input(peer_id, message)
		NetProtocol.T_BYE:
			_host_drop_client(peer_id, "left")


func _host_accept_client(peer_id: int, hello: Dictionary) -> void:
	var player_id := str(hello.get("playerId", "peer_%d" % peer_id))
	var team := _assign_team(player_id, hello)
	var remote: Player = null
	var entity_id := 0
	if _held_slots.has(player_id):
		var held: Dictionary = _held_slots[player_id]
		remote = held.get("player", null)
		entity_id = int(held.get("entityId", 0))
		team = int(held.get("team", team))
		_held_slots.erase(player_id)
		if remote != null and is_instance_valid(remote):
			remote.set_physics_process(true)
			remote.visible = true
			remote.respawn_at(_pick_spawn(team), PI * 0.5)
		else:
			remote = null
	var capacity_limit := mini(_capacity.capacity, int(config.get("max_players", 99)))
	if remote == null:
		if _remote_players.size() + _bots.size() + 1 >= capacity_limit:
			_session.send(peer_id, NetProtocol.encode_event("room_full",
				{"reason": "Host capacity reached"}), true)
			return
		remote = _create_remote_player(team, str(hello.get("name", "Player")), hello.get("appearance", {}))
		entity_id = _next_player_id
		_next_player_id += 1
		if _next_player_id >= BOT_ENTITY_BASE:
			_next_player_id = PLAYER_ENTITY_BASE
	remote.team = team
	remote.display_name = str(hello.get("name", "Player"))
	remote.set_meta("lan_player_id", player_id)
	_remote_players[peer_id] = remote
	_remote_ids[peer_id] = entity_id
	_id_nodes[entity_id] = remote
	_node_ids[remote] = entity_id
	_last_buttons2[peer_id] = 0
	if not bool(remote.get_meta("net_connected", false)):
		remote.set_meta("net_connected", true)
		remote.died.connect(func(victim: Node, attacker: Node) -> void:
			_on_remote_died(_peer_of(remote), victim, attacker))
		remote.hit_resolver = func(origin: Vector3, direction: Vector3, max_distance: float, from_team: int) -> Dictionary:
			return _resolve_lag_hit(_peer_of(remote), origin, direction, max_distance, from_team)
		# The host resolves remote shots, so its gunshot hook also drives bot
		# hearing and relays the shot sound to the other clients.
		remote.spawned_shot.connect(func() -> void: _on_gunshot_source(remote))
	_session.send(peer_id, NetProtocol.encode_welcome({
		"entityId": entity_id,
		"team": team,
		"tick": _history_tick,
		"score_blue": score[Game.TEAM_BLUE],
		"score_red": score[Game.TEAM_RED],
		"kill_limit": kill_limit,
		"friendly_fire": bool(config.get("friendly_fire", false)),
		"map_id": str(config.get("map_id", "yard")),
		"host_name": player.display_name,
	}), true)
	_broadcast_roster()
	_hud.set_network_status("HOST · %d clients" % _session.client_count())


func _assign_team(player_id: String, hello: Dictionary) -> int:
	var room_teams: Dictionary = config.get("room_teams", {})
	if room_teams.has(player_id):
		return int(room_teams[player_id])
	if config.get("mode", "") == "room_tdm":
		# Fill the smaller human side.
		var blue_humans := 1 if player != null and player.team == Game.TEAM_BLUE else 0
		for id in _remote_players.keys():
			if int(_remote_players[id].team) == Game.TEAM_BLUE:
				blue_humans += 1
		var red_humans := _remote_players.size() - blue_humans + (1 if player != null and player.team == Game.TEAM_RED else 0)
		return Game.TEAM_BLUE if blue_humans <= red_humans else Game.TEAM_RED
	var blue_humans_default := 1
	for id in _remote_players.keys():
		if int(_remote_players[id].team) == Game.TEAM_BLUE:
			blue_humans_default += 1
	return Game.TEAM_BLUE if blue_humans_default < 4 else Game.TEAM_RED


func _create_remote_player(team: int, name_text: String, new_appearance: Dictionary) -> Player:
	var remote: Player = PLAYER_SCENE.instantiate()
	add_child(remote)
	remote.team = team
	remote.is_local = false
	remote.setup(team, false, name_text, new_appearance if typeof(new_appearance) == TYPE_DICTIONARY else {})
	remote.global_position = _pick_spawn(team)
	remote.camera_rig.yaw = PI * 0.5 if team == Game.TEAM_BLUE else -PI * 0.5
	remote.camera_rig.visible = false
	remote.camera_rig.camera.current = false
	remote.network_capture = false
	remote.grenade_thrown.connect(_on_grenade_thrown)
	remote.grenade_cooked_off.connect(_on_grenade_cooked_off)
	remote.spawned_shot.connect(func() -> void: _on_gunshot_source(remote))
	return remote


func _peer_of(node: Node) -> int:
	for peer_id in _remote_players.keys():
		if _remote_players[peer_id] == node:
			return int(peer_id)
	return -1


func _on_remote_died(peer_id: int, victim: Node, attacker: Node) -> void:
	if _match_over:
		return
	Sfx.play_3d("death", (victim as Node3D).global_position)
	var victim_team := int(victim.get("team"))
	var scorer := Game.enemy_of(victim_team)
	score[scorer] = int(score[scorer]) + 1
	var killer := str(victim.get("display_name"))
	if attacker is Player:
		killer = attacker.display_name
	elif attacker is Bot:
		killer = attacker.display_name
	_hud.add_kill_feed(killer, str(victim.get("display_name")), Game.team_color(scorer))
	_hud.set_score(score[Game.TEAM_BLUE], score[Game.TEAM_RED], kill_limit)
	_broadcast_event("kill", {
		"killer": killer,
		"victim": str(victim.get("display_name")),
		"team": scorer,
	})
	if peer_id >= 0:
		_net_respawn[peer_id] = RESPAWN_DELAY
	_check_end()


func _host_apply_input(peer_id: int, input: Dictionary) -> void:
	var remote: Player = _remote_players.get(peer_id)
	if remote == null or not is_instance_valid(remote):
		return
	if not remote.alive:
		return
	remote.set_move_input(input.get("move", Vector2.ZERO))
	remote.camera_rig.set_aim(float(input.get("yaw", 0.0)), deg_to_rad(float(input.get("pitch", 0.0))))
	var buttons := int(input.get("buttons", 0))
	remote.set_fire(bool(buttons & NetProtocol.BTN_FIRE))
	remote.set_ads(bool(buttons & NetProtocol.BTN_ADS))
	remote.set_sprint(bool(buttons & NetProtocol.BTN_SPRINT))
	if bool(buttons & NetProtocol.BTN_CROUCH) != remote.crouched:
		remote.set_crouched(bool(buttons & NetProtocol.BTN_CROUCH))
	var buttons2 := int(input.get("buttons2", 0))
	var previous2 := int(_last_buttons2.get(peer_id, 0))
	_last_buttons2[peer_id] = buttons2
	if buttons2 & NetProtocol.BTN2_SWAP:
		remote.next_weapon()
	if buttons2 & NetProtocol.BTN2_RELOAD:
		remote.reload()
	if buttons2 & NetProtocol.BTN2_JUMP:
		remote.request_jump()
	if bool(buttons2 & NetProtocol.BTN2_RELEASE):
		remote.release_grenade()
	elif bool(buttons2 & NetProtocol.BTN2_COOK):
		if not remote.cooking:
			remote.begin_grenade_cook()
	elif remote.cooking:
		remote.release_grenade()
	# A duplicate input frame is harmless; explicit validation hooks live here.
	remote.set_meta("last_input_seq", int(input.get("seq", 0)))
	if previous2 == buttons2:
		remote.set_meta("repeat_inputs", int(remote.get_meta("repeat_inputs", 0)) + 1)


func _on_host_peer_left(peer_id: int) -> void:
	_host_drop_client(peer_id, "disconnected")


func _host_drop_client(peer_id: int, reason: String) -> void:
	var remote: Player = _remote_players.get(peer_id)
	if remote == null:
		return
	var player_id := str(remote.get_meta("lan_player_id", remote.display_name))
	var entity_id := int(_remote_ids.get(peer_id, 0))
	_remote_players.erase(peer_id)
	_remote_ids.erase(peer_id)
	_net_respawn.erase(peer_id)
	_last_buttons2.erase(peer_id)
	remote.set_physics_process(false)
	remote.visible = false
	remote.alive = false
	remote.health = 0.0
	_held_slots[player_id] = {
		"player": remote,
		"entityId": entity_id,
		"team": remote.team,
		"expires": _now_seconds() + float(DataStore.network_config().get("slot_hold_s", 30.0)),
	}
	_broadcast_event("peer_left", {"peer": peer_id, "reason": reason})
	_broadcast_roster()


func _free_held_slot(player_id: String) -> void:
	var held: Dictionary = _held_slots.get(player_id, {})
	if held.is_empty():
		return
	var node: Player = held.get("player", null)
	if node != null and is_instance_valid(node):
		_id_nodes.erase(int(held.get("entityId", 0)))
		node.queue_free()
	_held_slots.erase(player_id)


func _history_entries() -> Array:
	var entries: Array = []
	if player != null and player.alive:
		entries.append({"id": _local_entity_id, "pos": player.global_position, "height": 1.7, "radius": 0.4})
	for peer_id in _remote_players.keys():
		var remote: Player = _remote_players[peer_id]
		if remote != null and is_instance_valid(remote) and remote.alive:
			entries.append({"id": int(_remote_ids.get(peer_id, 0)), "pos": remote.global_position, "height": 1.7, "radius": 0.4})
	for i in _bots.size():
		var bot := _bots[i]
		if bot.alive:
			entries.append({"id": BOT_ENTITY_BASE + i, "pos": bot.global_position, "height": 1.8, "radius": 0.42})
	return entries


func _resolve_lag_hit(peer_id: int, origin: Vector3, direction: Vector3,
		max_distance: float, from_team: int) -> Dictionary:
	var ping := _session.ping_for(peer_id) if _session != null else 0.0
	var rewind := clampi(int(round(ping / 1000.0 * 30.0 * 0.5)), 0, 6)
	var result := _history.raycast(origin, direction, max_distance, rewind)
	if not bool(result.get("hit", false)):
		return {}
	var node = _id_nodes.get(int(result.get("id", 0)))
	if node == null or not is_instance_valid(node):
		return {}
	if int(node.get("team")) == from_team or not bool(node.get("alive")):
		return {}
	var wall := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(origin, result.get("point", origin), 1))
	if not wall.is_empty():
		return {}
	return {"hit": true, "body": node, "point": result.get("point", origin), "zone": result.get("zone", "body")}


func _broadcast_snapshot() -> void:
	if _session == null:
		return
	_tick += 1
	var entities: Array = [_entity_snapshot(player, _local_entity_id)]
	for peer_id in _remote_players.keys():
		var remote: Player = _remote_players[peer_id]
		if remote != null and is_instance_valid(remote):
			entities.append(_entity_snapshot(remote, int(_remote_ids.get(peer_id, 0))))
	for i in _bots.size():
		entities.append(_entity_snapshot(_bots[i], BOT_ENTITY_BASE + i))
	var grenades: Array = []
	for child in get_children():
		if child is Grenade and is_instance_valid(child):
			grenades.append({"pos": child.global_position, "fuse": child.fuse_left()})
	_session.broadcast(NetProtocol.encode_snapshot({
		"tick": _tick,
		"score_blue": score[Game.TEAM_BLUE],
		"score_red": score[Game.TEAM_RED],
		"entities": entities,
		"grenades": grenades,
	}), false)


func _entity_snapshot(node: Node, entity_id: int) -> Dictionary:
	var yaw := 0.0
	var ads := false
	if node is Player:
		yaw = (node as Player).camera_rig.yaw
		ads = (node as Player).ads
	elif node is Bot:
		yaw = (node as Bot)._yaw
	return {
		"id": entity_id,
		"team": int(node.get("team")),
		"bot": node is Bot,
		"alive": bool(node.get("alive")),
		"ads": ads,
		"pos": (node as Node3D).global_position,
		"yaw": yaw,
		"health": int(round(float(node.get("health")))),
		"kills": int(node.get("kills")),
		"deaths": int(node.get("deaths")),
		"damage": int(float(node.get("damage_dealt"))),
	}


func _broadcast_event(kind: String, payload: Dictionary) -> void:
	if _session != null:
		_session.broadcast(NetProtocol.encode_event(kind, payload), true)


func _broadcast_roster() -> void:
	if _session == null:
		return
	var roster := {}
	roster[str(_local_entity_id)] = {"name": player.display_name, "bot": false}
	for peer_id in _remote_players.keys():
		var remote: Player = _remote_players[peer_id]
		roster[str(_remote_ids.get(peer_id, 0))] = {"name": remote.display_name, "bot": false}
	for i in _bots.size():
		roster[str(BOT_ENTITY_BASE + i)] = {"name": _bots[i].display_name, "bot": true}
	_session.broadcast(NetProtocol.encode_event("roster", {"players": roster}), true)


func _now_seconds() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


# ===========================================================================
# CLIENT
# ===========================================================================

func _setup_client_network() -> void:
	_session = NetSession.new()
	add_child(_session)
	_session.packet_received.connect(_on_client_packet)
	_session.host_connected.connect(_on_host_connected)
	_session.host_disconnected.connect(_on_host_disconnected)
	_session.host_connection_failed.connect(func() -> void:
		_show_net_notice("Could not reach the host."))
	player.network_capture = true
	player.shots_authoritative = false
	player.died.connect(func(_victim: Player, _attacker: Node) -> void:
		_hud.show_respawn(RESPAWN_DELAY))
	var network_cfg := DataStore.network_config()
	_session.sim_latency_ms = float(config.get("sim_latency_ms", 0.0))
	_session.sim_loss_pct = float(config.get("sim_loss_pct", 0.0))
	var address := str(config.get("net_address", "127.0.0.1"))
	var port := int(config.get("net_port", network_cfg.get("discovery_port", 45871)))
	if not _session.join(address, port):
		_show_net_notice("Could not start the connection to %s:%d" % [address, port])
		return
	_hud.set_network_status("CLIENT · connecting to %s:%d" % [address, port])


func _on_host_connected() -> void:
	_hud.set_network_status("CLIENT · connected, joining…")
	_session.send(1, NetProtocol.encode_hello({
		"playerId": ProfileStore.player_id(),
		"name": ProfileStore.display_name(),
		"avatarId": str(ProfileStore.profile.get("avatarId", "av_01")),
		"appearance": ProfileStore.appearance(),
		"loadout": Game.default_loadout_id(),
		"partyId": Party.party_id,
	}), true)


func _on_client_packet(_peer_id: int, message: Dictionary) -> void:
	match int(message.get("type", 0)):
		NetProtocol.T_WELCOME:
			_welcome = true
			_local_entity_id = int(message.get("entityId", PLAYER_ENTITY_BASE))
			var team := int(message.get("team", player.team))
			if team != player.team:
				player.set_team(team)
				player.global_position = _pick_spawn(team)
			kill_limit = int(message.get("kill_limit", kill_limit))
			_hud.set_score(int(message.get("score_blue", 0)), int(message.get("score_red", 0)), kill_limit)
			_hud.set_network_status("CLIENT · entity %d · team %s" % [_local_entity_id, Game.team_name(team)])
		NetProtocol.T_EVENT:
			_on_client_event(message)
		NetProtocol.T_SNAPSHOT:
			_apply_snapshot(message)


func _on_client_event(message: Dictionary) -> void:
	match str(message.get("kind", "")):
		"roster":
			var players: Dictionary = message.get("players", {})
			for id in players.keys():
				_net_names[str(id)] = players[id]
		"kill":
			_hud.add_kill_feed(str(message.get("killer", "?")), str(message.get("victim", "?")),
				Game.team_color(int(message.get("team", 0))))
		"shot":
			# A client maps entity 1 to its own player slot before the welcome, so
			# skip by local entity id and prefer the snapshot avatar for everyone else.
			var entity_id := int(message.get("id", -1))
			if entity_id == _local_entity_id:
				return
			var shooter: Node3D = _avatars.get(entity_id, null)
			if shooter == null:
				shooter = _id_nodes.get(entity_id, null)
			if shooter == null:
				return
			shot_events_received += 1
			Sfx.play_weapon(str(message.get("weapon", "")),
				shooter.global_position + Vector3.UP * 1.2)
		"match_end":
			if _match_over:
				return
			_match_over = true
			score[Game.TEAM_BLUE] = int(message.get("score_blue", score[Game.TEAM_BLUE]))
			score[Game.TEAM_RED] = int(message.get("score_red", score[Game.TEAM_RED]))
			if player != null:
				message["local_team"] = player.team
			Game.last_result = message
			_hud.show_result(message)
			get_tree().paused = true
		"room_full":
			_show_net_notice(str(message.get("reason", "Room is full.")))
		"peer_left":
			pass


func _on_host_disconnected() -> void:
	if _host_left_handled:
		return
	_host_left_handled = true
	_show_net_notice("Host disconnected — returning to the lobby.")
	get_tree().paused = false
	await get_tree().create_timer(1.0).timeout
	SceneFlow.goto_lobby()


func _client_network_tick(delta: float) -> void:
	if not _welcome:
		return
	_input_left -= delta
	if _input_left <= 0.0:
		_input_left = 1.0 / INPUT_HZ
		_client_send_input()
	if player != null and not player.alive:
		_respawn_left = maxf(_respawn_left, 0.0)
		if _respawn_left > 0.0:
			_respawn_left -= delta
			_hud.show_respawn(_respawn_left)
		elif _respawn_left <= 0.0:
			_respawn_left = -1.0


func _client_send_input() -> void:
	if _session == null or player == null or not _session.connected():
		return
	_input_seq += 1
	var buttons := 0
	if player.fire_held:
		buttons |= NetProtocol.BTN_FIRE
	if player.ads:
		buttons |= NetProtocol.BTN_ADS
	if player.sprinting:
		buttons |= NetProtocol.BTN_SPRINT
	if player.crouched:
		buttons |= NetProtocol.BTN_CROUCH
	var buttons2 := 0
	if player.cooking:
		buttons2 |= NetProtocol.BTN2_COOK
	if _was_cooking and not player.cooking:
		buttons2 |= NetProtocol.BTN2_RELEASE
	_was_cooking = player.cooking
	for action in player.net_actions:
		match str(action):
			"swap":
				buttons2 |= NetProtocol.BTN2_SWAP
			"reload":
				buttons2 |= NetProtocol.BTN2_RELOAD
			"jump":
				buttons2 |= NetProtocol.BTN2_JUMP
	player.net_actions.clear()
	_session.send(1, NetProtocol.encode_input({
		"seq": _input_seq,
		"move": player.move_input,
		"yaw": player.camera_rig.yaw,
		"pitch": rad_to_deg(player.camera_rig.pitch),
		"buttons": buttons,
		"buttons2": buttons2,
	}), false)


func _apply_snapshot(snapshot: Dictionary) -> void:
	var tick := int(snapshot.get("tick", 0))
	if tick <= _latest_snapshot_tick:
		return
	_latest_snapshot_tick = tick
	score[Game.TEAM_BLUE] = int(snapshot.get("score_blue", 0))
	score[Game.TEAM_RED] = int(snapshot.get("score_red", 0))
	_hud.set_score(score[Game.TEAM_BLUE], score[Game.TEAM_RED], kill_limit)
	for entity in snapshot.get("entities", []):
		var entity_id := int(entity.get("id", 0))
		if entity_id == _local_entity_id:
			_apply_local_entity(entity)
		else:
			_update_avatar(entity)
	_apply_grenades(snapshot.get("grenades", []))
	if _capacity == null:
		_hud.set_network_status("CLIENT · ping %.0f ms" % (_session.ping_ms if _session != null else 0.0))


func _apply_local_entity(entity: Dictionary) -> void:
	if player == null:
		return
	var authoritative: Vector3 = entity.get("pos", player.global_position)
	var remote_health := float(entity.get("health", player.health))
	var remote_alive := bool(entity.get("alive", true))
	if not remote_alive:
		if player.alive:
			player.alive = false
			player.health = 0.0
			player.fire_held = false
			player.ads = false
			player.velocity = Vector3.ZERO
			player.cancel_grenade_cook()
			player.health_changed.emit(0.0, Player.MAX_HEALTH)
			if player._visual != null:
				player._visual.visible = false
			player.collision.set_deferred("disabled", true)
		if _respawn_left < 0.0:
			_respawn_left = RESPAWN_DELAY
		return
	if not player.alive:
		player.alive = true
		player.health = remote_health
		player.spawn_protection = 0.0
		player.cancel_grenade_cook()
		if player._visual != null:
			player._visual.visible = true
		player.collision.set_deferred("disabled", false)
		player.health_changed.emit(player.health, Player.MAX_HEALTH)
		player.respawned.emit()
		_respawn_left = -1.0
	if absf(player.health - remote_health) > 0.5:
		player.health = remote_health
		player.health_changed.emit(player.health, Player.MAX_HEALTH)
	if player.global_position.distance_to(authoritative) > POSITION_TOLERANCE:
		player.global_position = authoritative
		player.velocity = Vector3.ZERO


func _update_avatar(entity: Dictionary) -> void:
	var entity_id := int(entity.get("id", 0))
	var avatar: NetAvatar = _avatars.get(entity_id)
	if avatar == null:
		var meta: Dictionary = _net_names.get(str(entity_id), {})
		avatar = NetAvatar.new()
		add_child(avatar)
		avatar.setup(int(entity.get("team", 0)), str(meta.get("name", "Player %d" % entity_id)),
			bool(entity.get("bot", false)))
		_avatars[entity_id] = avatar
	avatar.apply_snapshot(entity.get("pos", Vector3.ZERO), float(entity.get("yaw", 0.0)),
		float(entity.get("health", 100)), bool(entity.get("alive", true)),
		bool(entity.get("ads", false)), _interp_s)


func _apply_grenades(grenades: Array) -> void:
	for i in grenades.size():
		var entry: Dictionary = grenades[i]
		if i < _grenade_proxies.size() and is_instance_valid(_grenade_proxies[i]):
			_grenade_proxies[i].sync_state(entry.get("pos", Vector3.ZERO), float(entry.get("fuse", 0.0)))
		else:
			var proxy := Grenade.new()
			proxy.authoritative = false
			add_child(proxy)
			proxy.global_position = entry.get("pos", Vector3.ZERO)
			proxy.setup(DataStore.get_grenade("frag"), null, 0, Vector3.ZERO, float(entry.get("fuse", 0.0)))
			_grenade_proxies.append(proxy)
	while _grenade_proxies.size() > grenades.size():
		var extra = _grenade_proxies.pop_back()
		if is_instance_valid(extra):
			extra.queue_free()


func _show_net_notice(text: String) -> void:
	if _hud != null:
		_hud.show_notice(text)
	_hud.set_network_status(text)
	await get_tree().create_timer(2.0).timeout
	if is_inside_tree() and net_role == "client":
		_leave_match()


# --- client-side remote proxy ----------------------------------------------

class NetAvatar extends Node3D:
	var team := 0
	var is_bot := false
	var display_name := ""
	var health := 100.0
	var alive := true
	var ads := false

	var _visual: Node3D
	var _from_pos := Vector3.ZERO
	var _to_pos := Vector3.ZERO
	var _from_yaw := 0.0
	var _to_yaw := 0.0
	var _t := 1.0
	var _duration := 0.1
	var _started := false

	func setup(team_id: int, name_text: String, bot: bool) -> void:
		team = team_id
		display_name = name_text
		is_bot = bot
		var outfit := {
			"primary": "#35506b" if team == Game.TEAM_BLUE else "#7a3b36",
			"secondary": "#243648" if team == Game.TEAM_BLUE else "#4d2622",
			"hat": "#1c2a38" if team == Game.TEAM_BLUE else "#2f1a17",
		}
		_visual = CharacterVisual.build(outfit, Color("#dcae86"), Game.team_color(team))
		add_child(_visual)
		_visual.add_child(CharacterVisual.name_tag(
			name_text + (" [BOT]" if is_bot else ""), Game.team_color(team).lightened(0.2)))

	func apply_snapshot(pos: Vector3, yaw: float, new_health: float, is_alive: bool,
			aiming: bool, duration: float) -> void:
		if not _started:
			_started = true
			global_position = pos
			rotation.y = yaw
			_t = 1.0
		else:
			_from_pos = global_position
			_from_yaw = rotation.y
			_to_pos = pos
			_to_yaw = yaw
			_t = 0.0
		_duration = maxf(duration, 0.03)
		health = new_health
		ads = aiming
		if is_alive != alive:
			alive = is_alive
			if _visual != null:
				_visual.visible = alive

	func _process(delta: float) -> void:
		if _t >= 1.0:
			return
		_t = minf(1.0, _t + delta / _duration)
		global_position = _from_pos.lerp(_to_pos, _t)
		rotation.y = lerp_angle(_from_yaw, _to_yaw, _t)
