extends Node
## Local profile: playerId, name, avatar and cosmetics (autoload: ProfileStore).

const FILE_NAME := "profile.json"
const DEFAULT_SKIN := "#d9a273"
const DEFAULT_OUTFIT := "of_01"
const DEFAULT_AVATAR := "av_01"

var profile: Dictionary = {}


func _ready() -> void:
	load_profile()


func load_profile() -> void:
	var loaded := SaveSystem.load_json(FILE_NAME, {})
	profile = _sanitize(loaded)
	save_profile()


func ensure_profile() -> Dictionary:
	if profile.is_empty():
		load_profile()
	return profile


func save_profile() -> void:
	SaveSystem.save_json(FILE_NAME, profile)


func player_id() -> String:
	return str(profile.get("playerId", ""))


func display_name() -> String:
	return str(profile.get("name", NameRules.FALLBACK_NAME))


func apply_name(raw: String, taken: Array = []) -> String:
	var applied := NameRules.unique(raw, taken)
	profile["name"] = applied
	save_profile()
	return applied


func set_avatar(avatar_id: String) -> void:
	profile["avatarId"] = avatar_id
	save_profile()


func appearance() -> Dictionary:
	var app: Dictionary = profile.get("appearance", {})
	return app.duplicate(true)


func set_appearance_part(key: String, value: String) -> void:
	var app: Dictionary = profile.get("appearance", {})
	app[key] = value
	profile["appearance"] = app
	save_profile()


func reset() -> void:
	profile = _new_profile()
	save_profile()


func _new_profile() -> Dictionary:
	return {
		"playerId": _generate_id(),
		"name": "%s %04d" % [NameRules.FALLBACK_NAME, randi_range(0, 9999)],
		"avatarId": DEFAULT_AVATAR,
		"appearance": {
			"skinColor": DEFAULT_SKIN,
			"outfitId": DEFAULT_OUTFIT,
		},
		"settingsVersion": 1,
	}


func _sanitize(loaded: Dictionary) -> Dictionary:
	var fresh := _new_profile()
	var out := fresh
	out["playerId"] = str(loaded.get("playerId", fresh["playerId"]))
	if out["playerId"].length() < 8:
		out["playerId"] = fresh["playerId"]
	var name := str(loaded.get("name", fresh["name"]))
	out["name"] = name if NameRules.is_valid(name) else fresh["name"]
	out["avatarId"] = str(loaded.get("avatarId", fresh["avatarId"]))
	var app: Dictionary = loaded.get("appearance", {})
	out["appearance"] = {
		"skinColor": str(app.get("skinColor", DEFAULT_SKIN)),
		"outfitId": str(app.get("outfitId", DEFAULT_OUTFIT)),
	}
	return out


func _generate_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()
