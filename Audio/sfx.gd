extends Node
## Pooled sound effects (autoload: Sfx).
##
## Every sound is a locally synthesized WAV (see Tools/gen_sfx.py), played from a
## fixed pool so firing never allocates nodes on a low-end phone. Positional
## sounds use AudioStreamPlayer3D; UI sounds use a small 2D pool on the UI bus.
## SettingsStore owns the bus volumes (Master / Music / SFX / UI).

const BANK_PATH := "res://Data/sfx.json"
const SOUND_DIR := "res://Audio/sfx/%s"

var _sounds: Dictionary = {}
var _streams: Dictionary = {}
var _weapon_shots: Dictionary = {}
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _next_3d := 0
var _next_2d := 0
var _last_played_ms: Dictionary = {}


func _ready() -> void:
	_load_bank()
	_build_pools()


func _load_bank() -> void:
	var file := FileAccess.open(BANK_PATH, FileAccess.READ)
	if file == null:
		push_warning("Sfx: missing " + BANK_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Sfx: could not parse " + BANK_PATH)
		return
	var sounds: Dictionary = parsed.get("sounds", {})
	for id in sounds.keys():
		var def: Dictionary = sounds[id]
		var path := SOUND_DIR % str(def.get("file", ""))
		if not ResourceLoader.exists(path):
			push_warning("Sfx: missing sound file " + path)
			continue
		var stream := load(path) as AudioStream
		if stream == null:
			push_warning("Sfx: could not load " + path)
			continue
		_sounds[str(id)] = def
		_streams[str(id)] = stream
	_weapon_shots = parsed.get("weapon_shots", {})


func _build_pools() -> void:
	var bank := _read_bank_count("pool_3d", 16)
	for i in bank:
		var player := AudioStreamPlayer3D.new()
		player.bus = "SFX"
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.max_polyphony = 1
		add_child(player)
		_pool_3d.append(player)
	var ui_count := _read_bank_count("pool_2d", 6)
	for i in ui_count:
		var player := AudioStreamPlayer.new()
		player.bus = "UI"
		add_child(player)
		_pool_2d.append(player)


func _read_bank_count(key: String, fallback: int) -> int:
	var file := FileAccess.open(BANK_PATH, FileAccess.READ)
	if file == null:
		return fallback
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return fallback
	return clampi(int(parsed.get(key, fallback)), 1, 32)


## Plays an id from the bank at a world position. Safe to call every frame:
## per-sound throttling stops hundreds of identical shots stacking.
func play_3d(id: String, position: Vector3, extra_db: float = 0.0) -> void:
	if not _sounds.has(id) or _pool_3d.is_empty():
		return
	var def: Dictionary = _sounds[id]
	if _throttled(id, def):
		return
	var player := _pool_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	player.stream = _streams[id]
	player.bus = str(def.get("bus", "SFX"))
	player.global_position = position
	player.volume_db = float(def.get("volume_db", 0.0)) + extra_db
	player.unit_size = float(def.get("unit_size", 10.0))
	player.max_distance = float(def.get("max_distance", 100.0))
	var jitter := float(def.get("pitch_jitter", 0.0))
	player.pitch_scale = clampf(1.0 + randf_range(-jitter, jitter), 0.6, 1.5)
	player.play()


## Non-positional UI / feedback sound.
func play_ui(id: String, extra_db: float = 0.0) -> void:
	if not _sounds.has(id) or _pool_2d.is_empty():
		return
	var def: Dictionary = _sounds[id]
	if _throttled(id, def):
		return
	var player := _pool_2d[_next_2d]
	_next_2d = (_next_2d + 1) % _pool_2d.size()
	player.stream = _streams[id]
	player.bus = str(def.get("bus", "UI"))
	player.volume_db = float(def.get("volume_db", 0.0)) + extra_db
	var jitter := float(def.get("pitch_jitter", 0.0))
	player.pitch_scale = clampf(1.0 + randf_range(-jitter, jitter), 0.6, 1.5)
	player.play()


## Gunshot for a weapon id. Falls back to the rifle so new weapons still sound.
func play_weapon(weapon_id: String, position: Vector3) -> void:
	var id := str(_weapon_shots.get(weapon_id, "shot_rifle"))
	play_3d(id, position)


func has_sound(id: String) -> bool:
	return _sounds.has(id)


func sound_ids() -> Array:
	return _sounds.keys()


func weapon_sound_id(weapon_id: String) -> String:
	return str(_weapon_shots.get(weapon_id, "shot_rifle"))


func _throttled(id: String, def: Dictionary) -> bool:
	var gap := int(def.get("min_gap_ms", 0))
	if gap <= 0:
		return false
	var now := Time.get_ticks_msec()
	var last := int(_last_played_ms.get(id, -100000))
	if now - last < gap:
		return true
	_last_played_ms[id] = now
	return false
