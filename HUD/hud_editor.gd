class_name HudEditor
extends Control
## Custom HUD editor (M9). Edit mode overlay over the live HUD: drag elements,
## resize with the slider (or mouse wheel), change opacity, toggle visibility,
## snap to grid, pick one of 3 layout slots and 2/3/4-finger presets.
## Changes apply live and are persisted by HudLayouts.save().

signal closed

const DRAW_ORDER := [
	"look_area", "health", "ammo", "weapon_name", "grenade_label", "score",
	"kill_feed", "minimap", "pause", "perspective", "sprint", "move_stick",
	"fire_left", "weapon_swap", "grenade", "ads", "crouch", "reload", "jump", "fire",
]

var provider: Node = null

var _elements: Dictionary = {}
var _selected := ""
var _dragging := false
var _drag_offset := Vector2.ZERO
var _snap := true
var _show_grid := true
var _status: Label
var _opacity_slider: HSlider
var _size_slider: HSlider
var _slot_label: Label
var _visibility_box: CheckBox
var _list_box: VBoxContainer
var _selected_label: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	if HudLayouts.layout_defs.is_empty():
		HudLayouts.load_all()
	_elements = HudLayouts.active_elements()
	_snap = bool(HudLayouts.current().get("snap", true))
	_build()
	apply_all()
	_select(_first_element())


func _first_element() -> String:
	for id in DRAW_ORDER:
		if id != "look_area" and _elements.has(id):
			return id
	return ""


# --- public ---------------------------------------------------------------

func apply_all() -> void:
	if provider != null and provider.has_method("apply_hud_layout"):
		provider.apply_hud_layout(_elements)
	queue_redraw()


# --- UI ---------------------------------------------------------------------

func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.03, 0.05, 0.28)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)

	var bar := UIKit.panel(self, Vector2(0, 52))
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 58
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)
	row.add_child(UIKit.label("CUSTOM HUD", 20, UIKit.ACCENT))

	for i in HudLayouts.SLOT_COUNT:
		var slot := UIKit.button("LAYOUT %d" % (i + 1), Vector2(104, 34))
		slot.pressed.connect(func() -> void: _switch_slot(i))
		row.add_child(slot)

	_slot_label = UIKit.label("", 13, UIKit.TEXT_DIM)
	row.add_child(_slot_label)

	for preset in ["two_finger", "three_finger", "four_finger"]:
		var label := str(preset).replace("_", " ").to_upper()
		var button := UIKit.button(label, Vector2(112, 34))
		button.pressed.connect(func() -> void: _apply_preset(preset))
		row.add_child(button)

	var snap := CheckBox.new()
	snap.text = "SNAP"
	snap.button_pressed = _snap
	snap.toggled.connect(func(value: bool) -> void: _snap = value)
	row.add_child(snap)

	var grid := CheckBox.new()
	grid.text = "GRID"
	grid.button_pressed = _show_grid
	grid.toggled.connect(func(value: bool) -> void:
		_show_grid = value
		queue_redraw())
	row.add_child(grid)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var reset := UIKit.button("RESET", Vector2(94, 34))
	reset.pressed.connect(_reset_layout)
	row.add_child(reset)
	var cancel := UIKit.button("CANCEL", Vector2(100, 34))
	cancel.pressed.connect(_cancel)
	row.add_child(cancel)
	var save := UIKit.button("SAVE", Vector2(100, 34), true)
	save.pressed.connect(_save_and_close)
	row.add_child(save)

	var side := UIKit.panel(self, Vector2(320, 0))
	side.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	side.offset_left = -330
	side.offset_top = 66
	side.offset_right = -10
	side.offset_bottom = 66 + 470
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	side.add_child(box)

	_selected_label = UIKit.label("ELEMENT", 17, UIKit.ACCENT)
	box.add_child(_selected_label)
	_visibility_box = CheckBox.new()
	_visibility_box.text = "Visible"
	_visibility_box.toggled.connect(_on_visibility_changed)
	box.add_child(_visibility_box)

	_opacity_slider = _slider_row(box, "Opacity", 0.15, 1.0, 0.05, _on_opacity_changed)
	_size_slider = _slider_row(box, "Size", 0.5, 2.0, 0.05, _on_size_changed)

	box.add_child(UIKit.section_title("ELEMENTS"))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, 240)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 2)
	scroll.add_child(_list_box)
	_rebuild_list()

	_status = UIKit.label("Drag to move · wheel or Size slider to resize · SAVE stores 3 layouts", 12, UIKit.TEXT_DIM)
	add_child(_status)
	_status.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_status.offset_top = -30
	_status.offset_left = 12
	_status.offset_bottom = -8


func _slider_row(parent: VBoxContainer, title: String, from: float, to: float,
		step: float, callback: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := UIKit.label(title, 14, UIKit.TEXT_DIM)
	label.custom_minimum_size = Vector2(64, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = from
	slider.max_value = to
	slider.step = step
	slider.custom_minimum_size = Vector2(140, 24)
	slider.value_changed.connect(callback)
	row.add_child(slider)
	parent.add_child(row)
	return slider


func _rebuild_list() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	for id in DRAW_ORDER:
		if not _elements.has(id) or id == "look_area":
			continue
		var entry: Dictionary = _elements[id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var visible_box := CheckBox.new()
		visible_box.button_pressed = bool(entry.get("visible", true))
		visible_box.toggled.connect(func(value: bool) -> void:
			HudLayouts.set_element(id, {"visible": value})
			_elements = HudLayouts.active_elements()
			apply_all())
		row.add_child(visible_box)
		var pick := UIKit.button(str(id).replace("_", " ").to_upper(), Vector2(230, 30))
		pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.pressed.connect(func() -> void: _select(id))
		row.add_child(pick)
		_list_box.add_child(row)


func _switch_slot(index: int) -> void:
	HudLayouts.set_active(index)
	_elements = HudLayouts.active_elements()
	_sync_controls()
	apply_all()
	_status.text = "Editing layout %d" % (index + 1)


func _apply_preset(preset_name: String) -> void:
	if not HudLayouts.apply_preset(preset_name):
		return
	_elements = HudLayouts.active_elements()
	_rebuild_list()
	_sync_controls()
	apply_all()
	_status.text = "Applied the %s preset to this slot (SAVE to keep it)" % preset_name.replace("_", "-")


func _reset_layout() -> void:
	HudLayouts.layout_defs[HudLayouts.active_index] = HudLayouts.default_layout(
		"Layout %d" % (HudLayouts.active_index + 1))
	HudLayouts.validate_all()
	_elements = HudLayouts.active_elements()
	_rebuild_list()
	_sync_controls()
	apply_all()
	_status.text = "Reset this slot to the default layout"


func _cancel() -> void:
	HudLayouts.load_all()
	closed.emit()
	queue_free()


func _save_and_close() -> void:
	var ok := HudLayouts.save()
	_status.text = "Saved" if ok else "Could not save the layout"
	closed.emit()
	queue_free()


func _select(id: String) -> void:
	if not _elements.has(id):
		return
	_selected = id
	_sync_controls()
	queue_redraw()


func _sync_controls() -> void:
	var entry: Dictionary = _elements.get(_selected, {})
	_slot_label.text = "SLOT %d" % (HudLayouts.active_index + 1)
	if entry.is_empty():
		return
	_selected_label.text = str(_selected).replace("_", " ").to_upper()
	_visibility_box.set_pressed_no_signal(bool(entry.get("visible", true)))
	_opacity_slider.set_value_no_signal(float(entry.get("opacity", 1.0)))
	var base: Dictionary = HudLayouts.defaults.get(_selected, entry)
	var base_w := maxf(float(base.get("w", 0.1)), 0.001)
	_size_slider.set_value_no_signal(clampf(float(entry.get("w", 0.1)) / base_w, 0.5, 2.0))


func _on_visibility_changed(value: bool) -> void:
	if _selected == "":
		return
	HudLayouts.set_element(_selected, {"visible": value})
	_elements = HudLayouts.active_elements()
	_rebuild_list()
	apply_all()


func _on_opacity_changed(value: float) -> void:
	if _selected == "":
		return
	HudLayouts.set_element(_selected, {"opacity": value})
	_elements = HudLayouts.active_elements()
	apply_all()


func _on_size_changed(value: float) -> void:
	if _selected == "":
		return
	var base: Dictionary = HudLayouts.defaults.get(_selected, {})
	if base.is_empty():
		return
	HudLayouts.set_element(_selected, {
		"w": float(base.get("w", 0.1)) * value,
		"h": float(base.get("h", 0.1)) * value,
	})
	_elements = HudLayouts.active_elements()
	apply_all()


# --- drag / resize input ----------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin_drag(event.position)
		else:
			_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		_drag_to(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_nudge_size(0.05)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_nudge_size(-0.05)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_begin_drag(event.position)
		else:
			_dragging = false
	elif event is InputEventScreenDrag and _dragging:
		_drag_to(event.position)


func _begin_drag(point: Vector2) -> void:
	var id := _element_at(point)
	if id == "":
		_dragging = false
		return
	_select(id)
	_dragging = true
	_drag_offset = point - _pixel_rect(id).position


func _drag_to(point: Vector2) -> void:
	if _selected == "":
		return
	var rect := _pixel_rect(_selected)
	var position := point - _drag_offset
	var x := clampf(position.x / maxf(size.x, 1.0), 0.0, 1.0)
	var y := clampf(position.y / maxf(size.y, 1.0), 0.0, 1.0)
	if _snap:
		x = HudLayouts.snap_value(x)
		y = HudLayouts.snap_value(y)
	var viewport_size := Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))
	HudLayouts.set_element_rect(_selected, Rect2(Vector2(x, y), rect.size / viewport_size))
	_elements = HudLayouts.active_elements()
	_sync_controls()
	apply_all()


func _nudge_size(delta: float) -> void:
	if _selected == "":
		return
	var entry: Dictionary = _elements.get(_selected, {})
	var factor := 1.0 + delta
	HudLayouts.set_element(_selected, {
		"w": float(entry.get("w", 0.1)) * factor,
		"h": float(entry.get("h", 0.1)) * factor,
	})
	_elements = HudLayouts.active_elements()
	_sync_controls()
	apply_all()


func _element_at(point: Vector2) -> String:
	for i in range(DRAW_ORDER.size() - 1, -1, -1):
		var id: String = DRAW_ORDER[i]
		if not _elements.has(id) or id == "look_area":
			continue
		if _pixel_rect(id).has_point(point):
			return id
	return ""


func _pixel_rect(id: String) -> Rect2:
	if not _elements.has(id):
		return Rect2()
	return HudLayouts.to_rect(_elements[id], size)


# --- drawing ----------------------------------------------------------------

func _draw() -> void:
	if _show_grid:
		for i in range(1, 16):
			var x := size.x * float(i) / 16.0
			var y := size.y * float(i) / 16.0
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.06), 1.0)
			draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.06), 1.0)
	for id in DRAW_ORDER:
		if not _elements.has(id) or id == "look_area":
			continue
		var entry: Dictionary = _elements[id]
		var rect := _pixel_rect(id)
		var selected: bool = id == _selected
		var alpha := 0.9 if bool(entry.get("visible", true)) else 0.35
		var color := Color(0.25, 0.66, 0.96, alpha) if selected else Color(1, 1, 1, 0.35 * alpha)
		if not bool(entry.get("visible", true)):
			color = Color(1, 0.55, 0.35, 0.6)
		draw_rect(rect, Color(color.r, color.g, color.b, 0.10), true)
		draw_rect(rect, color, false, 2.0 if selected else 1.0)
		var label := str(id).replace("_", " ").to_upper()
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 16), label,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 12, color)
