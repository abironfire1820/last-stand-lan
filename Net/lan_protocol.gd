class_name LanProtocol
extends RefCounted
## LAN presence / invite message helpers. Messages are small JSON documents so
## they stay readable in packet captures; unreliable sends are repeated.

const VERSION := 1
const M_PRESENCE := "presence"
const M_INVITE := "invite"
const M_INVITE_REPLY := "invite_reply"
const M_NOTICE := "notice"
const BROADCAST := "255.255.255.255"


static func presence_payload(player: Dictionary, state: String, party_id: String,
		room: Dictionary, port: int) -> Dictionary:
	var appearance = player.get("appearance", {})
	return {
		"m": M_PRESENCE,
		"v": VERSION,
		"id": str(player.get("playerId", "")),
		"name": str(player.get("name", "Player")),
		"avatar": str(player.get("avatarId", "av_01")),
		"appearance": appearance if typeof(appearance) == TYPE_DICTIONARY else {},
		"state": state,
		"party": party_id,
		"room": room,
		"port": port,
	}


static func invite_payload(message_id: String, from_player: Dictionary, to_id: String,
		party_id: String, port: int) -> Dictionary:
	return {
		"m": M_INVITE,
		"v": VERSION,
		"mid": message_id,
		"to": to_id,
		"fromId": str(from_player.get("playerId", "")),
		"fromName": str(from_player.get("name", "Player")),
		"fromAvatar": str(from_player.get("avatarId", "av_01")),
		"fromAppearance": from_player.get("appearance", {}),
		"partyId": party_id,
		"port": port,
	}


static func reply_payload(message_id: String, from_player: Dictionary, to_id: String,
		accepted: bool, reason: String, port: int) -> Dictionary:
	return {
		"m": M_INVITE_REPLY,
		"v": VERSION,
		"mid": message_id,
		"to": to_id,
		"fromId": str(from_player.get("playerId", "")),
		"fromName": str(from_player.get("name", "Player")),
		"fromAvatar": str(from_player.get("avatarId", "av_01")),
		"fromAppearance": from_player.get("appearance", {}),
		"accept": accepted,
		"reason": reason,
		"port": port,
	}


static func notice_payload(kind: String, to_id: String, from_id: String,
		extra: Dictionary) -> Dictionary:
	var payload := extra.duplicate(true)
	payload["m"] = M_NOTICE
	payload["v"] = VERSION
	payload["kind"] = kind
	payload["to"] = to_id
	payload["fromId"] = from_id
	return payload


static func encode(message: Dictionary) -> PackedByteArray:
	return JSON.stringify(message).to_utf8_buffer()


static func decode(bytes: PackedByteArray) -> Dictionary:
	var text := bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	if int(parsed.get("v", VERSION)) != VERSION:
		return {}
	var kind := str(parsed.get("m", ""))
	if kind not in [M_PRESENCE, M_INVITE, M_INVITE_REPLY, M_NOTICE]:
		return {}
	return parsed


## Turns a presence/invite payload into the player record the party UI uses.
static func record_from(message: Dictionary, address: String = "", port: int = 0) -> Dictionary:
	return {
		"playerId": str(message.get("fromId", message.get("id", ""))),
		"name": str(message.get("fromName", message.get("name", "Player"))),
		"avatarId": str(message.get("fromAvatar", message.get("avatar", "av_01"))),
		"appearance": message.get("fromAppearance", message.get("appearance", {})),
		"partyId": str(message.get("partyId", message.get("party", ""))),
		"state": str(message.get("state", "lobby")),
		"address": address,
		"port": int(message.get("port", port)),
	}
