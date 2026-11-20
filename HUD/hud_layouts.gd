extends Node
## Custom HUD layout storage (autoload: HudLayouts).
## Three saved slots, 2/3/4-finger presets, normalized rects so the same layout
## works on 16:9, 19.5:9 and 4:3. Persisted to user://hud_layouts.json.
## Pure data + file IO, usable headless.

const DATA_PATH := "res://Data/hud_layouts.json"
const FILE_PATH := "user://hud_layouts.json"
const SLOT_COUNT := 3
const MIN_FRACTION := 0.04
const MIN_PIXELS := 44.0
const MAX_OPACITY := 1.0
const MIN_OPACITY := 0.15
const SNAP_STEP := 1.0 / 40.0

var defaults: Dictionary = {}
var presets: Dictionary = {}
var layout_defs: Array = []
var active_index := 0


func _ready() -> void:
	load_all()


func load_all() -> void:
	var raw := _read_json(DATA_PATH)
	defaults = raw.get("elements", {})
	presets = raw.get("presets", {})
	var saved := _read_json(FILE_PATH)
	if saved.is_empty() or not (saved.get("layouts", []) is Array):
		reset_to_defaults(false)
		return
	active_index = clampi(int(saved.get("active", 0)), 0, SLOT_COUNT - 1)
	layout_defs.clear()
	var incoming: Array = saved.get("layouts", [])
	for i in SLOT_COUNT:
		var source: Dictionary = incoming[i] if i < incoming.size() and incoming[i] is Dictionary else {}
		layout_defs.append(_normalize_layout(source, "Layout %d" % (i + 1)))
	validate_all()


func default_layout(layout_name: String = "Default") -> Dictionary:
	var elements := {}
	for id in defaults.keys():
		elements[id] = _normalize_element(defaults[id].duplicate(true))
	return {"name": layout_name, "elements": elements, "snap": true, "grid": 32}


func reset_to_defaults(persist: bool = true) -> void:
	layout_defs.clear()
	for i in SLOT_COUNT:
		layout_defs.append(default_layout("Layout %d" % (i + 1)))
	active_index = 0
	if persist:
		save()


func current() -> Dictionary:
	if layout_defs.is_empty():
		return default_layout()
	return layout_defs[clampi(active_index, 0, layout_defs.size() - 1)]


func active_elements() -> Dictionary:
	return current().get("elements", {}).duplicate(true)


func set_active(index: int) -> void:
	active_index = clampi(index, 0, maxi(layout_defs.size() - 1, 0))


func element(id: String) -> Dictionary:
	var elements: Dictionary = current().get("elements", {})
	return elements.get(id, {}).duplicate(true)


func set_element(id: String, values: Dictionary) -> void:
	var layout := current()
	var elements: Dictionary = layout.get("elements", {})
	if not elements.has(id):
		return
	for key in ["x", "y", "w", "h", "opacity", "visible"]:
		if values.has(key):
			elements[id][key] = values[key]
	elements[id] = _normalize_element(elements[id])
	validate_all()


func set_element_rect(id: String, rect: Rect2) -> void:
	set_element(id, {"x": rect.position.x, "y": rect.position.y, "w": rect.size.x, "h": rect.size.y})


func apply_preset(preset_name: String) -> bool:
	if not presets.has(preset_name):
		return false
	var layout := default_layout(str(preset_name).capitalize())
	var preset: Dictionary = presets[preset_name]
	var elements: Dictionary = preset.get("elements", {})
	for id in elements.keys():
		if layout["elements"].has(id):
			for key in elements[id].keys():
				layout["elements"][id][key] = elements[id][key]
	for hidden_id in preset.get("hidden", []):
		if layout["elements"].has(hidden_id):
			layout["elements"][hidden_id]["visible"] = false
	layout_defs[clampi(active_index, 0, layout_defs.size() - 1)] = _normalize_layout(layout, layout["name"])
	validate_all()
	return true


func preset_names() -> Array:
	return presets.keys()


func validate_all() -> void:
	for i in layout_defs.size():
		layout_defs[i] = _normalize_layout(layout_defs[i], "Layout %d" % (i + 1))


## Clamps every element on screen at a real viewport size. Minimum sizes are
## expressed in pixels so a 4:3 tablet keeps usable touch targets.
func validate(layout: Dictionary, viewport_size: Vector2) -> Dictionary:
	return _normalize_layout(layout, str(layout.get("name", "Layout")), viewport_size)


func to_rect(entry: Dictionary, viewport_size: Vector2) -> Rect2:
	return Rect2(
		Vector2(float(entry.get("x", 0.0)) * viewport_size.x, float(entry.get("y", 0.0)) * viewport_size.y),
		Vector2(float(entry.get("w", 0.1)) * viewport_size.x, float(entry.get("h", 0.1)) * viewport_size.y)
	)


## Applies one element to a live Control, using anchors at the top-left so the
## normalized rect stays correct at any resolution.
func apply_to_control(control: Control, entry: Dictionary, viewport_size: Vector2) -> void:
	if control == null:
		return
	var rect := to_rect(entry, viewport_size)
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 0.0
	control.anchor_bottom = 0.0
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.end.x
	control.offset_bottom = rect.end.y
	control.modulate.a = clampf(float(entry.get("opacity", 1.0)), MIN_OPACITY, MAX_OPACITY)
	control.visible = bool(entry.get("visible", true))


func snap_value(value: float) -> float:
	return round(value / SNAP_STEP) * SNAP_STEP


func save() -> bool:
	var payload := {
		"version": 1,
		"active": active_index,
		"layouts": layout_defs,
	}
	return _write_json(FILE_PATH, payload)


func delete_saved() -> void:
	if FileAccess.file_exists(FILE_PATH):
		DirAccess.remove_absolute(FILE_PATH)


# --- internals --------------------------------------------------------------

func _normalize_layout(source: Dictionary, layout_name: String,
		viewport_size: Vector2 = Vector2(1280, 720)) -> Dictionary:
	var elements := {}
	for id in defaults.keys():
		elements[id] = _normalize_element(defaults[id].duplicate(true), viewport_size)
	var incoming: Dictionary = source.get("elements", {})
	for id in incoming.keys():
		if not elements.has(id):
			continue
		for key in ["x", "y", "w", "h", "opacity", "visible"]:
			if incoming[id].has(key):
				elements[id][key] = incoming[id][key]
		elements[id] = _normalize_element(elements[id], viewport_size)
	return {
		"name": str(source.get("name", layout_name)),
		"elements": elements,
		"snap": bool(source.get("snap", true)),
		"grid": int(source.get("grid", 32)),
	}


func _normalize_element(entry: Dictionary, viewport_size: Vector2 = Vector2(1280, 720)) -> Dictionary:
	var min_w := maxf(MIN_FRACTION, MIN_PIXELS / maxf(viewport_size.x, 1.0))
	var min_h := maxf(MIN_FRACTION, MIN_PIXELS / maxf(viewport_size.y, 1.0))
	var w := clampf(float(entry.get("w", 0.1)), min_w, 1.0)
	var h := clampf(float(entry.get("h", 0.1)), min_h, 1.0)
	var x := clampf(float(entry.get("x", 0.0)), 0.0, maxf(1.0 - w, 0.0))
	var y := clampf(float(entry.get("y", 0.0)), 0.0, maxf(1.0 - h, 0.0))
	return {
		"x": x,
		"y": y,
		"w": w,
		"h": h,
		"opacity": clampf(float(entry.get("opacity", 1.0)), MIN_OPACITY, MAX_OPACITY),
		"visible": bool(entry.get("visible", true)),
	}


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("HudLayouts: %s is not a JSON object" % path)
		return {}
	return parsed


func _write_json(path: String, payload: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("HudLayouts: cannot write %s" % path)
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return true
