class_name RoomState
extends RefCounted
## Room TDM state (M7). Flexible Red/Blue sizes, human + bot slots, host kick/move,
## friendly-fire toggle and capacity limited by the host phone (never hard-coded).
## Pure logic so the rules are unit tested.

const TEAM_BLUE := 0
const TEAM_RED := 1

var room_id := ""
var room_name := ""
var map_id := "yard"
var host_id := ""
var host_name := ""
var port := 0
var friendly_fire := false
var balance_bots := true
var capacity := 8
var max_bots_per_team := 4
var teams := {TEAM_BLUE: [], TEAM_RED: []}   # humans: {playerId, name}
var bots := {TEAM_BLUE: 0, TEAM_RED: 0}


func create(host_record: Dictionary, name: String, map: String, capacity_value: int, port_value: int) -> void:
	room_id = Crypto.new().generate_random_bytes(4).hex_encode()
	room_name = name if name != "" else "%s's room" % str(host_record.get("name", "Host"))
	map_id = map
	host_id = str(host_record.get("playerId", ""))
	host_name = str(host_record.get("name", "Host"))
	capacity = maxi(capacity_value, 2)
	port = port_value
	teams = {TEAM_BLUE: [], TEAM_RED: []}
	bots = {TEAM_BLUE: 0, TEAM_RED: 0}
	join(host_record)


func human_count() -> int:
	return teams[TEAM_BLUE].size() + teams[TEAM_RED].size()


func total_entities() -> int:
	return human_count() + bots[TEAM_BLUE] + bots[TEAM_RED]


func team_humans(team: int) -> int:
	return teams[team].size()


func team_size(team: int) -> int:
	return teams[team].size() + int(bots[team])


func find_team(player_id: String) -> int:
	for team in [TEAM_BLUE, TEAM_RED]:
		for member in teams[team]:
			if str(member.get("playerId", "")) == player_id:
				return team
	return -1


func can_join() -> bool:
	return total_entities() < capacity


## Returns the assigned team, or -1 when the room is full.
func join(record: Dictionary, preferred_team: int = -1) -> int:
	var player_id := str(record.get("playerId", ""))
	if player_id == "":
		return -1
	if find_team(player_id) != -1:
		return find_team(player_id)
	if not can_join():
		return -1
	var team := preferred_team
	if team != TEAM_BLUE and team != TEAM_RED:
		team = TEAM_BLUE if team_humans(TEAM_BLUE) <= team_humans(TEAM_RED) else TEAM_RED
	teams[team].append({"playerId": player_id, "name": str(record.get("name", "Player"))})
	return team


func leave(player_id: String) -> bool:
	for team in [TEAM_BLUE, TEAM_RED]:
		for i in teams[team].size():
			if str(teams[team][i].get("playerId", "")) == player_id:
				teams[team].remove_at(i)
				return true
	return false


func move_to(player_id: String, team: int) -> bool:
	if team != TEAM_BLUE and team != TEAM_RED:
		return false
	var current := find_team(player_id)
	if current == -1 or current == team:
		return false
	for i in teams[current].size():
		if str(teams[current][i].get("playerId", "")) == player_id:
			var member: Dictionary = teams[current][i]
			teams[current].remove_at(i)
			teams[team].append(member)
			return true
	return false


func kick(player_id: String) -> bool:
	if player_id == host_id:
		return false
	return leave(player_id)


func add_bot(team: int) -> bool:
	if team != TEAM_BLUE and team != TEAM_RED:
		return false
	if not can_join():
		return false
	if int(bots[team]) >= max_bots_per_team:
		return false
	bots[team] = int(bots[team]) + 1
	return true


func remove_bot(team: int) -> bool:
	if team != TEAM_BLUE and team != TEAM_RED:
		return false
	if int(bots[team]) <= 0:
		return false
	bots[team] = int(bots[team]) - 1
	return true


## Fill the smaller team with bots up to the larger side, within capacity.
func balance_teams_with_bots() -> void:
	balance_bots = true
	var guard := 0
	while absi(team_size(TEAM_BLUE) - team_size(TEAM_RED)) > 0 and guard < 16:
		guard += 1
		var smaller := TEAM_BLUE if team_size(TEAM_BLUE) < team_size(TEAM_RED) else TEAM_RED
		if not add_bot(smaller):
			break


func can_start() -> bool:
	return team_size(TEAM_BLUE) >= 1 and team_size(TEAM_RED) >= 1


func info() -> Dictionary:
	return {
		"roomId": room_id,
		"name": room_name,
		"mapId": map_id,
		"hostId": host_id,
		"hostName": host_name,
		"port": port,
		"humans": human_count(),
		"entities": total_entities(),
		"capacity": capacity,
		"friendlyFire": friendly_fire,
		"teamBlue": team_size(TEAM_BLUE),
		"teamRed": team_size(TEAM_RED),
	}


func apply_info(data: Dictionary) -> void:
	room_id = str(data.get("roomId", room_id))
	room_name = str(data.get("name", room_name))
	map_id = str(data.get("mapId", map_id))
	host_id = str(data.get("hostId", host_id))
	host_name = str(data.get("hostName", host_name))
	port = int(data.get("port", port))
	capacity = int(data.get("capacity", capacity))
	friendly_fire = bool(data.get("friendlyFire", friendly_fire))


func state_payload() -> Dictionary:
	var payload := info()
	payload["teams"] = {
		"blue": teams[TEAM_BLUE].duplicate(true),
		"red": teams[TEAM_RED].duplicate(true),
	}
	payload["bots"] = {"blue": int(bots[TEAM_BLUE]), "red": int(bots[TEAM_RED])}
	payload["balanceBots"] = balance_bots
	payload["maxBotsPerTeam"] = max_bots_per_team
	return payload


func apply_state(data: Dictionary) -> void:
	apply_info(data)
	var team_data: Dictionary = data.get("teams", {})
	if team_data.has("blue"):
		teams[TEAM_BLUE] = team_data["blue"].duplicate(true)
	if team_data.has("red"):
		teams[TEAM_RED] = team_data["red"].duplicate(true)
	var bot_data: Dictionary = data.get("bots", {})
	bots[TEAM_BLUE] = int(bot_data.get("blue", bots[TEAM_BLUE]))
	bots[TEAM_RED] = int(bot_data.get("red", bots[TEAM_RED]))
	balance_bots = bool(data.get("balanceBots", balance_bots))
	max_bots_per_team = int(data.get("maxBotsPerTeam", max_bots_per_team))


func room_teams_by_player() -> Dictionary:
	var out := {}
	for team in [TEAM_BLUE, TEAM_RED]:
		for member in teams[team]:
			out[str(member.get("playerId", ""))] = team
	return out
