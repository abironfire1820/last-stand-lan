extends Node
## Global game state, shared constants and bootstrapping (autoload: Game).

signal match_config_changed(config: Dictionary)

const KILL_LIMIT := 40
const TEAM_BLUE := 0
const TEAM_RED := 1
const MAX_PARTY := 8

## Runtime match configuration, see blueprint section 12 (MatchConfig).
## No time limit exists anywhere in the design: a match ends at KILL_LIMIT kills only.
var match_config: Dictionary = {}
## Filled by MatchController at the end of a match (blueprint section 11).
var last_result: Dictionary = {}
## Active room (M7). Hosts mutate it; clients receive a copy via LAN notices.
var room_state: RoomState = null
var room_is_host := false
## Latest host-side performance sample: per-bot AI cost, entity count, FPS.
var perf: Dictionary = {}

var _bootstrapped := false


func _ready() -> void:
	# Autoloads are added one by one, so defer until every singleton exists.
	call_deferred("_bootstrap")


func _bootstrap() -> void:
	if _bootstrapped:
		return
	_bootstrapped = true
	_register_desktop_input()
	SettingsStore.apply_all()
	ProfileStore.ensure_profile()


func team_name(team: int) -> String:
	return "Blue" if team == TEAM_BLUE else "Red"


func team_color(team: int) -> Color:
	return Color(0.25, 0.62, 0.96) if team == TEAM_BLUE else Color(0.96, 0.33, 0.32)


func enemy_of(team: int) -> int:
	return TEAM_RED if team == TEAM_BLUE else TEAM_BLUE


## Builds the config for an offline Normal TDM match (the player + party vs bots).
## Room TDM (human vs human) is built by the host in M7.
func make_match_config(mode: String = "bot_tdm", map_id: String = "yard") -> Dictionary:
	var red_size := 4
	var party_humans := 1
	var party_autoload := get_node_or_null("/root/Party")
	if party_autoload != null:
		party_humans = maxi(1, party_autoload.members.size())
	match_config = {
		"mode": mode,
		"map_id": map_id,
		"kill_limit": KILL_LIMIT,
		"friendly_fire": false,
		"red_size": red_size,
		"blue_size": party_humans,
		"party_humans": party_humans,
		"blue_bots": maxi(red_size - party_humans, 0),
		"bot_difficulty": "medium",
		"loadout": "default",
		"perspective": str(SettingsStore.get_value("display", "perspective", "tpp")),
	}
	match_config_changed.emit(match_config)
	return match_config


## Builds the network match config for a room. The host simulates bots for both
## teams; clients only receive snapshots. Teams come from RoomState.
func build_room_match_config(room: RoomState, as_host: bool, host_address: String = "") -> Dictionary:
	var config := make_match_config("room_tdm", room.map_id)
	config["friendly_fire"] = room.friendly_fire
	config["red_size"] = int(room.bots[RoomState.TEAM_RED])
	config["blue_bots"] = int(room.bots[RoomState.TEAM_BLUE])
	config["blue_size"] = room.team_humans(RoomState.TEAM_BLUE)
	config["room_teams"] = room.room_teams_by_player()
	config["max_players"] = room.capacity
	config["net_port"] = room.port
	config["net_role"] = "host" if as_host else "client"
	config["net_address"] = host_address
	var team := room.find_team(str(ProfileStore.profile.get("playerId", "")))
	config["local_team"] = team if team != -1 else TEAM_BLUE
	match_config = config
	match_config_changed.emit(match_config)
	return config


func default_loadout_id() -> String:
	return str(SettingsStore.get_value("display", "loadout", "default"))


func _register_desktop_input() -> void:
	# Touch is the primary input. These actions only exist so the project can be
	# played and profiled on a desktop build without a phone.
	_ensure_action("move_forward", [KEY_W])
	_ensure_action("move_back", [KEY_S])
	_ensure_action("move_left", [KEY_A])
	_ensure_action("move_right", [KEY_D])
	_ensure_action("jump", [KEY_SPACE])
	_ensure_action("crouch", [KEY_CTRL])
	_ensure_action("sprint", [KEY_SHIFT])
	_ensure_action("reload", [KEY_R])
	_ensure_action("throw_grenade", [KEY_G])
	_ensure_action("toggle_perspective", [KEY_V])
	_ensure_action("pause_menu", [KEY_ESCAPE])


func _ensure_action(action: StringName, keycodes: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for code in keycodes:
		var event := InputEventKey.new()
		event.physical_keycode = code
		InputMap.action_add_event(action, event)
