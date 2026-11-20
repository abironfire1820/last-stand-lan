class_name NetProtocol
extends RefCounted
## Host-authoritative wire protocol (M6). Snapshot and input messages are packed
## binary with quantized positions/angles; rare control messages are JSON.
## Pure static functions so the codec is unit tested.

const MAGIC := 0x4C
const T_HELLO := 2
const T_WELCOME := 3
const T_INPUT := 4
const T_SNAPSHOT := 5
const T_EVENT := 6
const T_PING := 7
const T_PONG := 8
const T_BYE := 9

const BTN_FIRE := 1
const BTN_ADS := 2
const BTN_SPRINT := 4
const BTN_CROUCH := 8
const BTN_RELOAD := 16
const BTN_JUMP := 32

const BTN2_SWAP := 1
const BTN2_COOK := 2
const BTN2_RELEASE := 4
const BTN2_RELOAD := 8
const BTN2_JUMP := 16

const SNAPSHOT_ENTITY_BYTES := 15


# --- quantization -----------------------------------------------------------

static func quantize_axis(value: float, max_value: float) -> int:
	return clampi(int(round(value / maxf(max_value, 0.01) * 32767.0)), -32768, 32767)


static func dequantize_axis(value: int, max_value: float) -> float:
	return float(value) / 32767.0 * max_value


static func encode_position(position: Vector3, range_m: float = 64.0) -> Vector2i:
	return Vector2i(quantize_axis(position.x, range_m), quantize_axis(position.z, range_m))


static func decode_position(x: int, z: int, range_m: float = 64.0) -> Vector2:
	return Vector2(dequantize_axis(x, range_m), dequantize_axis(z, range_m))


static func quantize_yaw(yaw: float) -> int:
	return int(round(fposmod(yaw, TAU) / TAU * 65535.0)) % 65536


static func dequantize_yaw(angle: int) -> float:
	return float(angle) / 65535.0 * TAU


# --- input ------------------------------------------------------------------

static func encode_input(frame: Dictionary) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.put_u8(MAGIC)
	buf.put_u8(T_INPUT)
	buf.put_u16(int(frame.get("seq", 0)) % 65536)
	var move: Vector2 = frame.get("move", Vector2.ZERO)
	buf.put_8(clampi(int(round(move.x * 127.0)), -127, 127))
	buf.put_8(clampi(int(round(move.y * 127.0)), -127, 127))
	buf.put_u16(quantize_yaw(float(frame.get("yaw", 0.0))))
	buf.put_16(clampi(int(round(float(frame.get("pitch", 0.0)) * 100.0)), -9000, 9000))
	buf.put_u8(int(frame.get("buttons", 0)) & 0xFF)
	buf.put_u8(int(frame.get("buttons2", 0)) & 0xFF)
	return buf.data_array


static func decode_input(bytes: PackedByteArray) -> Dictionary:
	var buf := StreamPeerBuffer.new()
	buf.data_array = bytes
	if buf.get_size() < 11 or buf.get_u8() != MAGIC or buf.get_u8() != T_INPUT:
		return {}
	return {
		"type": T_INPUT,
		"seq": buf.get_u16(),
		"move": Vector2(clampf(float(buf.get_8()) / 127.0, -1.0, 1.0),
			clampf(float(buf.get_8()) / 127.0, -1.0, 1.0)),
		"yaw": dequantize_yaw(buf.get_u16()),
		"pitch": clampf(float(buf.get_16()) / 100.0, -90.0, 90.0),
		"buttons": buf.get_u8(),
		"buttons2": buf.get_u8(),
	}


# --- snapshot ---------------------------------------------------------------

static func encode_snapshot(state: Dictionary) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.put_u8(MAGIC)
	buf.put_u8(T_SNAPSHOT)
	buf.put_u16(int(state.get("tick", 0)) % 65536)
	buf.put_u8(clampi(int(state.get("score_blue", 0)), 0, 255))
	buf.put_u8(clampi(int(state.get("score_red", 0)), 0, 255))
	var entities: Array = state.get("entities", [])
	buf.put_u8(mini(entities.size(), 255))
	for entity in entities:
		var position: Vector3 = entity.get("pos", Vector3.ZERO)
		var flags := 0
		flags |= int(entity.get("team", 0)) & 1
		if bool(entity.get("bot", false)):
			flags |= 2
		if bool(entity.get("alive", true)):
			flags |= 4
		if bool(entity.get("ads", false)):
			flags |= 8
		buf.put_u8(int(entity.get("id", 0)) & 0xFF)
		buf.put_u8(flags)
		buf.put_16(quantize_axis(position.x, 64.0))
		buf.put_16(quantize_axis(position.y, 32.0))
		buf.put_16(quantize_axis(position.z, 64.0))
		buf.put_u16(quantize_yaw(float(entity.get("yaw", 0.0))))
		buf.put_u8(clampi(int(entity.get("health", 0)), 0, 255))
		buf.put_u8(clampi(int(entity.get("kills", 0)), 0, 255))
		buf.put_u8(clampi(int(entity.get("deaths", 0)), 0, 255))
		buf.put_u16(clampi(int(entity.get("damage", 0)), 0, 65535))
	var grenades: Array = state.get("grenades", [])
	buf.put_u8(mini(grenades.size(), 16))
	for grenade in grenades:
		var position: Vector3 = grenade.get("pos", Vector3.ZERO)
		buf.put_16(quantize_axis(position.x, 64.0))
		buf.put_16(quantize_axis(position.y, 32.0))
		buf.put_16(quantize_axis(position.z, 64.0))
		buf.put_u8(clampi(int(round(float(grenade.get("fuse", 0.0)) * 10.0)), 0, 255))
	return buf.data_array


static func decode_snapshot(bytes: PackedByteArray) -> Dictionary:
	var buf := StreamPeerBuffer.new()
	buf.data_array = bytes
	if buf.get_size() < 8 or buf.get_u8() != MAGIC or buf.get_u8() != T_SNAPSHOT:
		return {}
	var tick := buf.get_u16()
	var score_blue := buf.get_u8()
	var score_red := buf.get_u8()
	var count := buf.get_u8()
	if buf.get_available_bytes() < count * SNAPSHOT_ENTITY_BYTES + 1:
		return {}
	var entities: Array = []
	for i in count:
		var id := buf.get_u8()
		var flags := buf.get_u8()
		var position := Vector3(
			dequantize_axis(buf.get_16(), 64.0),
			dequantize_axis(buf.get_16(), 32.0),
			dequantize_axis(buf.get_16(), 64.0))
		var entity := {
			"id": id,
			"team": flags & 1,
			"bot": bool(flags & 2),
			"alive": bool(flags & 4),
			"ads": bool(flags & 8),
			"pos": position,
			"yaw": dequantize_yaw(buf.get_u16()),
			"health": buf.get_u8(),
			"kills": buf.get_u8(),
			"deaths": buf.get_u8(),
			"damage": buf.get_u16(),
		}
		entities.append(entity)
	var grenade_count := buf.get_u8()
	var grenades: Array = []
	for i in grenade_count:
		if buf.get_available_bytes() < 7:
			break
		grenades.append({
			"pos": Vector3(
				dequantize_axis(buf.get_16(), 64.0),
				dequantize_axis(buf.get_16(), 32.0),
				dequantize_axis(buf.get_16(), 64.0)),
			"fuse": float(buf.get_u8()) / 10.0,
		})
	return {
		"type": T_SNAPSHOT,
		"tick": tick,
		"score_blue": score_blue,
		"score_red": score_red,
		"entities": entities,
		"grenades": grenades,
	}


# --- control messages -------------------------------------------------------

static func encode_control(type: int, payload: Dictionary) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.put_u8(MAGIC)
	buf.put_u8(type)
	buf.put_data(JSON.stringify(payload).to_utf8_buffer())
	return buf.data_array


static func encode_hello(payload: Dictionary) -> PackedByteArray:
	return encode_control(T_HELLO, payload)


static func encode_welcome(payload: Dictionary) -> PackedByteArray:
	return encode_control(T_WELCOME, payload)


static func encode_event(kind: String, payload: Dictionary = {}) -> PackedByteArray:
	var body := payload.duplicate(true)
	body["kind"] = kind
	return encode_control(T_EVENT, body)


static func encode_ping(payload: Dictionary = {}) -> PackedByteArray:
	return encode_control(T_PING, payload)


static func encode_pong(payload: Dictionary = {}) -> PackedByteArray:
	return encode_control(T_PONG, payload)


static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 3:
		return {}
	var buf := StreamPeerBuffer.new()
	buf.data_array = bytes
	if buf.get_u8() != MAGIC:
		return {}
	var type := buf.get_u8()
	if type == T_INPUT:
		return decode_input(bytes)
	if type == T_SNAPSHOT:
		return decode_snapshot(bytes)
	var raw := buf.get_data(buf.get_available_bytes())
	if raw[0] != OK:
		return {}
	var parsed: Variant = JSON.parse_string((raw[1] as PackedByteArray).get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	parsed["type"] = type
	return parsed


## Rough per-snapshot size budget check for the capacity/bandwidth model.
static func snapshot_size(entities: int, grenades: int = 0) -> int:
	return 8 + entities * SNAPSHOT_ENTITY_BYTES + 1 + grenades * 7
