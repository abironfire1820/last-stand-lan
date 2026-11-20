class_name ProfilePanel
extends Control
## Profile + cosmetic inventory (blueprint 3.1 / 3.2). Everything is local,
## free and built-in; selections replicate through PlayerAppearance in M5+.

signal closed
signal changed

var _name_edit: LineEdit
var _avatar_grid: GridContainer
var _outfit_grid: GridContainer
var _skin_row: HBoxContainer
var _status: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func open() -> void:
	visible = true
	_refresh()
	_status.text = "Names: 3-16 characters, unique on your LAN."


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.04, 0.75)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)

	var frame := UIKit.panel(center, Vector2(680, 0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	frame.add_child(box)

	var title := UIKit.label("PROFILE & INVENTORY", 26, UIKit.TEXT)
	box.add_child(title)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	name_row.add_child(UIKit.label("NAME", 15, UIKit.TEXT_DIM))
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(320, 44)
	_name_edit.max_length = 16
	name_row.add_child(_name_edit)
	var save := UIKit.button("SAVE", Vector2(110, 44), true)
	save.pressed.connect(_on_save_name)
	name_row.add_child(save)
	box.add_child(name_row)

	box.add_child(UIKit.section_title("AVATAR"))
	_avatar_grid = GridContainer.new()
	_avatar_grid.columns = 6
	_avatar_grid.add_theme_constant_override("h_separation", 8)
	_avatar_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_avatar_grid)

	box.add_child(UIKit.section_title("SKIN TONE"))
	_skin_row = HBoxContainer.new()
	_skin_row.add_theme_constant_override("separation", 8)
	box.add_child(_skin_row)

	box.add_child(UIKit.section_title("OUTFIT"))
	_outfit_grid = GridContainer.new()
	_outfit_grid.columns = 5
	_outfit_grid.add_theme_constant_override("h_separation", 8)
	_outfit_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_outfit_grid)

	_status = UIKit.label("", 13, UIKit.TEXT_DIM)
	box.add_child(_status)

	var close := UIKit.button("CLOSE", Vector2(150, 48))
	close.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	box.add_child(close)


func _refresh() -> void:
	if _name_edit == null:
		return
	_name_edit.text = ProfileStore.display_name()
	_rebuild_avatar_grid()
	_rebuild_skin_row()
	_rebuild_outfit_grid()


func _rebuild_avatar_grid() -> void:
	for child in _avatar_grid.get_children():
		child.queue_free()
	var selected := str(ProfileStore.profile.get("avatarId", ""))
	for entry in DataStore.avatars():
		var id := str(entry.get("id", ""))
		var button := Button.new()
		button.custom_minimum_size = Vector2(88, 64)
		button.text = str(entry.get("name", id))
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_stylebox_override("normal", _avatar_style(Color(str(entry.get("color", "#ffffff"))), selected == id))
		button.add_theme_stylebox_override("hover", _avatar_style(Color(str(entry.get("color", "#ffffff"))).lightened(0.15), selected == id))
		button.add_theme_stylebox_override("pressed", _avatar_style(Color(str(entry.get("color", "#ffffff"))).darkened(0.2), true))
		button.add_theme_color_override("font_color", Color(0.1, 0.11, 0.13))
		button.pressed.connect(func() -> void:
			ProfileStore.set_avatar(id)
			_rebuild_avatar_grid()
			_status.text = "Avatar saved."
			_emit_changed())
		_avatar_grid.add_child(button)


func _rebuild_skin_row() -> void:
	for child in _skin_row.get_children():
		child.queue_free()
	var current := str(ProfileStore.appearance().get("skinColor", ""))
	for color_hex in DataStore.skin_colors():
		var color := Color(str(color_hex))
		var button := Button.new()
		button.custom_minimum_size = Vector2(44, 44)
		button.add_theme_stylebox_override("normal", _swatch(color, current == str(color_hex)))
		button.add_theme_stylebox_override("hover", _swatch(color.lightened(0.15), current == str(color_hex)))
		button.add_theme_stylebox_override("pressed", _swatch(color.darkened(0.2), true))
		button.pressed.connect(func() -> void:
			ProfileStore.set_appearance_part("skinColor", str(color_hex))
			_rebuild_skin_row()
			_status.text = "Skin tone saved."
			_emit_changed())
		_skin_row.add_child(button)


func _rebuild_outfit_grid() -> void:
	for child in _outfit_grid.get_children():
		child.queue_free()
	var current := str(ProfileStore.appearance().get("outfitId", ""))
	for entry in DataStore.outfits():
		var id := str(entry.get("id", ""))
		var button := Button.new()
		button.custom_minimum_size = Vector2(112, 72)
		button.text = str(entry.get("name", id))
		button.add_theme_font_size_override("font_size", 12)
		var color := Color(str(entry.get("primary", "#5b6472")))
		button.add_theme_stylebox_override("normal", _avatar_style(color, current == id))
		button.add_theme_stylebox_override("hover", _avatar_style(color.lightened(0.15), current == id))
		button.add_theme_stylebox_override("pressed", _avatar_style(color.darkened(0.2), true))
		button.add_theme_color_override("font_color", UIKit.TEXT)
		button.pressed.connect(func() -> void:
			ProfileStore.set_appearance_part("outfitId", id)
			_rebuild_outfit_grid()
			_status.text = "Outfit saved."
			_emit_changed())
		_outfit_grid.add_child(button)


func _on_save_name() -> void:
	var applied := ProfileStore.apply_name(_name_edit.text)
	_name_edit.text = applied
	_status.text = "Saved as \"%s\"." % applied
	_emit_changed()


func _emit_changed() -> void:
	changed.emit()


func _avatar_style(color: Color, selected: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(8)
	style.set_content_margin_all(8)
	style.border_color = Color(1, 1, 1, 0.95) if selected else Color(0, 0, 0, 0.25)
	style.set_border_width_all(3 if selected else 1)
	return style


func _swatch(color: Color, selected: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(22)
	style.border_color = Color(1, 1, 1, 0.95) if selected else Color(0, 0, 0, 0.3)
	style.set_border_width_all(3 if selected else 1)
	return style
