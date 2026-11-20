extends Node
## Settings storage + application (autoload: SettingsStore).
## Blueprint section 10: everything lives in settings.json and is applied instantly.

const FILE_NAME := "settings.json"

const DEFAULTS := {
	"sound": {
		"master": 0.9,
		"music": 0.5,
		"sfx": 0.85,
		"ui": 0.8,
		"mute": false,
	},
	"controls": {
		"camera_sensitivity": 1.0,
		"ads_sensitivity": 0.75,
		"gyro_enabled": false,
		"gyro_sensitivity": 1.0,
		"invert_y": false,
		"hold_to_fire": true,
		"ads_toggle": false,
		"auto_reload": true,
		"auto_sprint": false,
		"aim_assist": true,
		"aim_assist_strength": 0.35,
		"left_fire_button": false,
	},
	"hud_layouts": [],
	"graphics": {
		"preset": "low",
		"fps_cap": 30,
		"resolution_scale": 0.85,
		"shadows": "blob",
		"effects": "low",
		"battery_saver": false,
		"show_fps": false,
	},
	"display": {
		"perspective": "tpp",
		"fov": 75.0,
		"crosshair_style": "cross",
		"crosshair_color": "#f2f5f7",
		"damage_numbers": true,
		"minimap_scale": 1.0,
		"hud_scale": 1.0,
		"loadout": "default",
		"language": "en",
		"tutorial_done": false,
	},
	"network": {
		"show_ping": true,
		"port": 45871,
		"keep_screen_awake": true,
	},
}

var data: Dictionary = {}


func _ready() -> void:
	load_settings()
	apply_all()


func load_settings() -> void:
	var loaded := SaveSystem.load_json(FILE_NAME, {})
	data = _merge_defaults(DEFAULTS.duplicate(true), loaded)


func save_settings() -> void:
	SaveSystem.save_json(FILE_NAME, data)


func get_value(section: String, key: String, fallback: Variant = null) -> Variant:
	var sec: Dictionary = data.get(section, {})
	if sec.has(key):
		return sec[key]
	return fallback


func set_value(section: String, key: String, value: Variant, persist: bool = true) -> void:
	if not data.has(section) or typeof(data[section]) != TYPE_DICTIONARY:
		data[section] = {}
	data[section][key] = value
	if persist:
		save_settings()
	apply_all()


func reset_section(section: String) -> void:
	if not DEFAULTS.has(section):
		return
	data[section] = DEFAULTS[section].duplicate(true)
	save_settings()
	apply_all()


func apply_all() -> void:
	_apply_graphics()
	_apply_audio()


func _apply_graphics() -> void:
	var g: Dictionary = data.get("graphics", {})
	var cap := int(g.get("fps_cap", 30))
	if bool(g.get("battery_saver", false)):
		cap = mini(cap, 30)
	Engine.max_fps = cap
	var res_scale := clampf(float(g.get("resolution_scale", 0.85)), 0.5, 1.0)
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = res_scale


func _apply_audio() -> void:
	var s: Dictionary = data.get("sound", {})
	var muted := bool(s.get("mute", false))
	var master := 0.0 if muted else clampf(float(s.get("master", 0.9)), 0.0, 1.0)
	_set_bus_linear("Master", master)
	_set_bus_linear("Music", clampf(float(s.get("music", 0.5)), 0.0, 1.0))
	_set_bus_linear("SFX", clampf(float(s.get("sfx", 0.85)), 0.0, 1.0))
	_set_bus_linear("UI", clampf(float(s.get("ui", 0.8)), 0.0, 1.0))


func _set_bus_linear(bus_name: String, linear: float) -> void:
	var index := _ensure_bus(bus_name)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(index, linear <= 0.001)


func _ensure_bus(bus_name: String) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index != -1:
		return index
	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")
	return index


func _merge_defaults(base: Dictionary, incoming: Dictionary) -> Dictionary:
	for key in incoming.keys():
		if base.has(key) \
				and typeof(base[key]) == TYPE_DICTIONARY \
				and typeof(incoming[key]) == TYPE_DICTIONARY:
			base[key] = _merge_defaults(base[key], incoming[key])
		else:
			base[key] = incoming[key]
	return base
