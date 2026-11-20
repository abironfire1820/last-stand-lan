extends Node
## Small JSON persistence helper for everything stored in user:// (autoload: SaveSystem).


func save_json(file_name: String, data: Dictionary) -> bool:
	var path := "user://" + file_name
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("SaveSystem: cannot write %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


func load_json(file_name: String, fallback: Dictionary = {}) -> Dictionary:
	var path := "user://" + file_name
	if not FileAccess.file_exists(path):
		return fallback.duplicate(true)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("SaveSystem: cannot read %s" % path)
		return fallback.duplicate(true)
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveSystem: %s is not valid JSON, using fallback" % path)
		return fallback.duplicate(true)
	return parsed


func has_json(file_name: String) -> bool:
	return FileAccess.file_exists("user://" + file_name)


func delete_json(file_name: String) -> void:
	var path := "user://" + file_name
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
