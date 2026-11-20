class_name LoadoutPanel
extends ColorRect
## Loadout selection screen (M2). Shows the presets from Data/weapons.json with
## their real weapon stats and stores the pick in settings ("display/loadout"),
## which Player reads when a match starts.

signal closed

var _grid: GridContainer
var _selected := "default"


func _ready() -> void:
	color = Color(0.02, 0.03, 0.04, 0.88)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


func open() -> void:
	visible = true
	_refresh()


func _build() -> void:
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	var frame := UIKit.panel(center, Vector2(780, 0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	frame.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 20)
	var title := UIKit.label("LOADOUT", 28, UIKit.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := UIKit.button("CLOSE", Vector2(120, 42))
	close.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	header.add_child(close)
	box.add_child(header)

	box.add_child(UIKit.label(
		"Pick a preset. The primary and sidearm carry into your next match; grenades are always issued.",
		14, UIKit.TEXT_DIM))

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	box.add_child(_grid)


func _refresh() -> void:
	_selected = str(SettingsStore.get_value("display", "loadout", "default"))
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	for loadout in DataStore.loadouts():
		_grid.add_child(_make_card(loadout))


func _make_card(loadout: Dictionary) -> Control:
	var id := str(loadout.get("id", "default"))
	var is_selected := id == _selected

	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = UIKit.PANEL_SOFT
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	if is_selected:
		style.border_color = UIKit.ACCENT
		style.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", style)
	frame.custom_minimum_size = Vector2(350, 168)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	frame.add_child(box)
	box.add_child(UIKit.label(str(loadout.get("name", id)), 18,
		UIKit.ACCENT if is_selected else UIKit.TEXT))

	var primary := DataStore.get_weapon(str(loadout.get("primary", "")))
	if primary != null:
		box.add_child(UIKit.label("PRIMARY  ·  %s" % primary.display_name, 14, UIKit.TEXT_DIM))
		box.add_child(UIKit.label(
			"DMG %d    RPM %d    MAG %d    RANGE %dm" % [
				int(primary.damage), int(primary.rpm), primary.mag_size, int(primary.range_m)],
			13, UIKit.TEXT))
	var sidearm := DataStore.get_weapon(str(loadout.get("sidearm", "")))
	if sidearm != null:
		box.add_child(UIKit.label("SIDEARM  ·  %s" % sidearm.display_name, 14, UIKit.TEXT_DIM))

	var button := UIKit.button("SELECTED" if is_selected else "SELECT", Vector2(160, 40), not is_selected)
	button.disabled = is_selected
	button.pressed.connect(func() -> void: _choose(id))
	box.add_child(button)
	return frame


func _choose(id: String) -> void:
	SettingsStore.set_value("display", "loadout", id)
	_selected = id
	_refresh()
