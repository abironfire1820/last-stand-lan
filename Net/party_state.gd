extends Node
## Party state (autoload: Party). 8 seats, one leader, invite/kick/leave rules.
## The leader owns membership changes; members apply the leader's state payload.

signal changed
signal kicked(member_id: String)

var self_id := ""
var self_name := ""
var self_avatar := "av_01"
var self_appearance: Dictionary = {}
var party_id := ""
var leader_id := ""
var members: Array = []
var max_size := 8
## Invites this device has sent and not resolved: id -> {record, sentAt}.
var pending_invites: Dictionary = {}


func _ready() -> void:
	var cfg := DataStore.network_config()
	max_size = int(cfg.get("party_max", Game.MAX_PARTY))
	refresh_self()
	begin_local_party()


func refresh_self() -> void:
	self_id = ProfileStore.player_id()
	self_name = ProfileStore.display_name()
	self_avatar = str(ProfileStore.profile.get("avatarId", "av_01"))
	self_appearance = ProfileStore.appearance()
	for i in members.size():
		if str(members[i].get("playerId", "")) == self_id:
			members[i] = self_record()
	changed.emit()


func self_record() -> Dictionary:
	return {
		"playerId": self_id,
		"name": self_name,
		"avatarId": self_avatar,
		"appearance": self_appearance,
	}


func is_leader() -> bool:
	return leader_id == self_id


func member_count() -> int:
	return members.size()


func is_full() -> bool:
	return members.size() >= max_size


func is_member(id: String) -> bool:
	for member in members:
		if str(member.get("playerId", "")) == id:
			return true
	return false


func member_ids() -> Array:
	var ids: Array = []
	for member in members:
		ids.append(str(member.get("playerId", "")))
	return ids


## Fresh solo party (leader = this device).
func begin_local_party() -> void:
	party_id = _new_party_id()
	leader_id = self_id
	members = [self_record()]
	changed.emit()


## Joining an invite: the inviter becomes the leader.
func join_remote_party(leader: Dictionary) -> bool:
	var leader_id_value := str(leader.get("playerId", ""))
	if leader_id_value == "" or leader_id_value == self_id:
		return false
	var requested_party := str(leader.get("partyId", ""))
	party_id = requested_party if requested_party != "" else _new_party_id()
	leader_id = leader_id_value
	members = [_normalize(leader)]
	if not is_member(self_id):
		members.append(self_record())
	changed.emit()
	return true


func add_member(record: Dictionary) -> bool:
	var id := str(record.get("playerId", ""))
	if id == "" or id == self_id:
		return false
	if is_member(id):
		return true
	if is_full():
		return false
	members.append(_normalize(record))
	changed.emit()
	return true


func remove_member(id: String) -> bool:
	for i in members.size():
		if str(members[i].get("playerId", "")) == id:
			members.remove_at(i)
			if members.is_empty():
				begin_local_party()
				return true
			if leader_id == id:
				leader_id = str(members[0].get("playerId", ""))
			changed.emit()
			return true
	return false


func promote(id: String) -> bool:
	if not is_leader() or not is_member(id) or id == leader_id:
		return false
	leader_id = id
	changed.emit()
	return true


func kick(id: String) -> bool:
	if not is_leader() or id == self_id or not is_member(id):
		return false
	return remove_member(id)


## Applied by non-leader members from the leader's notice.
func apply_remote_state(payload: Dictionary) -> void:
	var incoming: Array = payload.get("members", [])
	if incoming.is_empty():
		return
	party_id = str(payload.get("partyId", party_id))
	leader_id = str(payload.get("leaderId", leader_id))
	max_size = int(payload.get("maxSize", max_size))
	var next: Array = []
	for member in incoming:
		if typeof(member) != TYPE_DICTIONARY:
			continue
		var normalized := _normalize(member)
		if str(normalized["playerId"]) == self_id:
			normalized = self_record()
		next.append(normalized)
	if next.is_empty():
		return
	members = next
	changed.emit()


func state_payload() -> Dictionary:
	return {
		"partyId": party_id,
		"leaderId": leader_id,
		"maxSize": max_size,
		"members": members.duplicate(true),
	}


func clear_to_local() -> void:
	pending_invites.clear()
	begin_local_party()


func _normalize(record: Dictionary) -> Dictionary:
	var appearance = record.get("appearance", {})
	return {
		"playerId": str(record.get("playerId", "")),
		"name": str(record.get("name", "Player")),
		"avatarId": str(record.get("avatarId", "av_01")),
		"appearance": appearance if typeof(appearance) == TYPE_DICTIONARY else {},
	}


func _new_party_id() -> String:
	return Crypto.new().generate_random_bytes(4).hex_encode()
