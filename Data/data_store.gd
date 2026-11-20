extends Node
## Loads and caches all data-driven config (autoload: DataStore).
## Numbers live in res://Data/*.json, never hard-coded in gameplay scripts.

const WEAPONS_PATH := "res://Data/weapons.json"
const BOTS_PATH := "res://Data/bots_medium.json"
const CAPACITY_PATH := "res://Data/capacity.json"
const AVATARS_PATH := "res://Data/avatars.json"
const OUTFITS_PATH := "res://Data/outfits.json"
const MAPS_PATH := "res://Data/maps.json"
const GRENADES_PATH := "res://Data/grenades.json"
const AIM_ASSIST_PATH := "res://Data/aim_assist.json"
const NETWORK_PATH := "res://Data/network.json"

var _weapons: Dictionary = {}
var _weapon_order: Array[String] = []
var _loadouts: Array = []
var _bots: Dictionary = {}
var _capacity: Dictionary = {}
var _avatars: Array = []
var _outfits: Array = []
var _skin_colors: Array = []
var _maps: Array = []
var _grenades: Dictionary = {}
var _grenade_order: Array[String] = []
var _aim_assist: Dictionary = {}
var _network: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	_load_weapons()
	_bots = _read_json(BOTS_PATH)
	_capacity = _read_json(CAPACITY_PATH)
	var avatars_data := _read_json(AVATARS_PATH)
	_avatars = avatars_data.get("avatars", [])
	var outfits_data := _read_json(OUTFITS_PATH)
	_outfits = outfits_data.get("outfits", [])
	_skin_colors = outfits_data.get("skin_colors", [])
	var maps_data := _read_json(MAPS_PATH)
	_maps = maps_data.get("maps", [])
	_load_grenades()
	_aim_assist = _read_json(AIM_ASSIST_PATH)
	_network = _read_json(NETWORK_PATH)


func weapons() -> Array[WeaponData]:
	var out: Array[WeaponData] = []
	for id in _weapon_order:
		out.append(_weapons[id])
	return out


func weapon_ids() -> Array[String]:
	return _weapon_order.duplicate()


func get_weapon(weapon_id: String) -> WeaponData:
	return _weapons.get(weapon_id, null)


func loadouts() -> Array:
	return _loadouts.duplicate(true)


func get_loadout(loadout_id: String) -> Dictionary:
	for entry in _loadouts:
		if str(entry.get("id", "")) == loadout_id:
			return entry.duplicate(true)
	return _loadouts[0].duplicate(true) if _loadouts.size() > 0 else {}


func bots_medium() -> Dictionary:
	return _bots.duplicate(true)


func capacity_config() -> Dictionary:
	return _capacity.duplicate(true)


func avatars() -> Array:
	return _avatars.duplicate(true)


func outfits() -> Array:
	return _outfits.duplicate(true)


func skin_colors() -> Array:
	return _skin_colors.duplicate(true)


func get_avatar(avatar_id: String) -> Dictionary:
	for entry in _avatars:
		if str(entry.get("id", "")) == avatar_id:
			return entry.duplicate(true)
	return {}


func get_outfit(outfit_id: String) -> Dictionary:
	for entry in _outfits:
		if str(entry.get("id", "")) == outfit_id:
			return entry.duplicate(true)
	return {}


func maps() -> Array:
	return _maps.duplicate(true)


func get_map(map_id: String) -> Dictionary:
	for entry in _maps:
		if str(entry.get("id", "")) == map_id:
			return entry.duplicate(true)
	return {}


func grenades() -> Array[GrenadeData]:
	var out: Array[GrenadeData] = []
	for id in _grenade_order:
		out.append(_grenades[id])
	return out


func get_grenade(grenade_id: String) -> GrenadeData:
	return _grenades.get(grenade_id, null)


func aim_assist_config() -> Dictionary:
	return _aim_assist.duplicate(true)


func network_config() -> Dictionary:
	return _network.duplicate(true)


func _load_grenades() -> void:
	_grenades.clear()
	_grenade_order.clear()
	var data := _read_json(GRENADES_PATH)
	for entry in data.get("grenades", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var grenade := GrenadeData.from_dict(entry)
		_grenades[grenade.id] = grenade
		_grenade_order.append(grenade.id)


func _load_weapons() -> void:
	_weapons.clear()
	_weapon_order.clear()
	var data := _read_json(WEAPONS_PATH)
	for entry in data.get("weapons", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var weapon := WeaponData.from_dict(entry)
		_weapons[weapon.id] = weapon
		_weapon_order.append(weapon.id)
	_loadouts = data.get("loadouts", [])


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("DataStore: cannot open %s" % path)
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("DataStore: %s is not a JSON object" % path)
		return {}
	return parsed
