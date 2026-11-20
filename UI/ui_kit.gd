class_name UIKit
extends RefCounted
## Tiny code-built UI kit so screens stay consistent without theme assets.

const BG := Color(0.05, 0.07, 0.09, 0.88)
const PANEL := Color(0.09, 0.12, 0.16, 0.96)
const PANEL_SOFT := Color(0.13, 0.17, 0.22, 0.94)
const ACCENT := Color(0.25, 0.66, 0.96)
const DANGER := Color(0.92, 0.33, 0.30)
const TEXT := Color(0.92, 0.95, 0.97)
const TEXT_DIM := Color(0.65, 0.71, 0.78)


static func panel(parent: Node, min_size: Vector2 = Vector2.ZERO) -> PanelContainer:
	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	style.border_color = Color(1, 1, 1, 0.06)
	style.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", style)
	frame.custom_minimum_size = min_size
	parent.add_child(frame)
	return frame


static func label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	return node


static func button(text: String, size: Vector2 = Vector2(170, 52), accent := false) -> Button:
	var node := Button.new()
	node.text = text
	node.custom_minimum_size = size
	node.add_theme_font_size_override("font_size", 17)
	var normal := StyleBoxFlat.new()
	normal.bg_color = ACCENT.darkened(0.25) if accent else PANEL_SOFT
	normal.set_corner_radius_all(8)
	normal.set_content_margin_all(10)
	node.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate()
	hover.bg_color = ACCENT.darkened(0.1) if accent else PANEL_SOFT.lightened(0.08)
	node.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate()
	pressed.bg_color = ACCENT.darkened(0.42) if accent else PANEL_SOFT.darkened(0.2)
	node.add_theme_stylebox_override("pressed", pressed)
	var disabled := normal.duplicate()
	disabled.bg_color = Color(0.14, 0.15, 0.17, 0.8)
	node.add_theme_stylebox_override("disabled", disabled)
	node.add_theme_color_override("font_color", TEXT)
	node.add_theme_color_override("font_disabled_color", TEXT_DIM)
	node.pressed.connect(func() -> void: Sfx.play_ui("ui_click"))
	return node


static func slider_row(label_text: String, from: float, to: float, step: float,
		value: float, on_change: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name_label := label(label_text, 15, TEXT_DIM)
	name_label.custom_minimum_size = Vector2(190, 0)
	row.add_child(name_label)
	var slider := HSlider.new()
	slider.min_value = from
	slider.max_value = to
	slider.step = step
	slider.value = value
	slider.custom_minimum_size = Vector2(220, 28)
	row.add_child(slider)
	var value_label := label("%.2f" % value, 14, TEXT_DIM)
	value_label.custom_minimum_size = Vector2(58, 0)
	row.add_child(value_label)
	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = "%.2f" % v
		on_change.call(v))
	return row


static func toggle_row(label_text: String, value: bool, on_change: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name_label := label(label_text, 15, TEXT_DIM)
	name_label.custom_minimum_size = Vector2(220, 0)
	row.add_child(name_label)
	var toggle := CheckButton.new()
	toggle.button_pressed = value
	toggle.toggled.connect(on_change)
	row.add_child(toggle)
	return row


static func section_title(text: String) -> Label:
	var node := label(text, 18, ACCENT)
	return node


static func spacer(height: int = 8) -> Control:
	var node := Control.new()
	node.custom_minimum_size = Vector2(0, height)
	return node
