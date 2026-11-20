class_name SettingsPanel
extends Control
## Settings (blueprint section 10). Tabs are data-driven rows; every change is
## applied instantly and saved when the panel closes.

signal closed


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func open() -> void:
	visible = true
	call_deferred("_rebuild")


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.04, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)

	var frame := UIKit.panel(center, Vector2(820, 560))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	frame.add_child(box)

	var title := UIKit.label("SETTINGS", 26, UIKit.TEXT)
	box.add_child(title)

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(780, 420)
	box.add_child(tabs)
	tabs.add_child(_sound_tab())
	tabs.add_child(_controls_tab())
	tabs.add_child(_graphics_tab())
	tabs.add_child(_display_tab())

	var close := UIKit.button("CLOSE", Vector2(150, 48), true)
	close.pressed.connect(func() -> void:
		SettingsStore.save_settings()
		visible = false
		closed.emit())
	box.add_child(close)


func _tab_page(title: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = title
	page.add_theme_constant_override("separation", 10)
	return page


func _sound_tab() -> Control:
	var page := _tab_page("Sound")
	page.add_child(UIKit.section_title("MIXER"))
	for entry in [["master", "Master volume"], ["music", "Music"], ["sfx", "Effects"], ["ui", "Interface"]]:
		var key := str(entry[0])
		page.add_child(UIKit.slider_row(str(entry[1]), 0.0, 1.0, 0.01,
			float(SettingsStore.get_value("sound", key, 0.8)),
			func(value: float) -> void: _store("sound", key, value, false)))
	page.add_child(UIKit.toggle_row("Mute all", bool(SettingsStore.get_value("sound", "mute", false)),
		func(value: bool) -> void: _store("sound", "mute", value)))
	page.add_child(_reset_button("sound"))
	return _wrap("Sound", page)


func _controls_tab() -> Control:
	var page := _tab_page("Controls")
	page.add_child(UIKit.section_title("SENSITIVITY"))
	page.add_child(UIKit.slider_row("Camera", 0.2, 3.0, 0.05,
		float(SettingsStore.get_value("controls", "camera_sensitivity", 1.0)),
		func(value: float) -> void: _store("controls", "camera_sensitivity", value, false)))
	page.add_child(UIKit.slider_row("ADS", 0.2, 2.0, 0.05,
		float(SettingsStore.get_value("controls", "ads_sensitivity", 0.75)),
		func(value: float) -> void: _store("controls", "ads_sensitivity", value, false)))
	page.add_child(UIKit.slider_row("Gyro", 0.2, 3.0, 0.05,
		float(SettingsStore.get_value("controls", "gyro_sensitivity", 1.0)),
		func(value: float) -> void: _store("controls", "gyro_sensitivity", value, false)))
	page.add_child(UIKit.toggle_row("Invert Y", bool(SettingsStore.get_value("controls", "invert_y", false)),
		func(value: bool) -> void: _store("controls", "invert_y", value)))
	page.add_child(UIKit.section_title("BEHAVIOUR"))
	page.add_child(UIKit.toggle_row("Hold to fire (off = tap)", bool(SettingsStore.get_value("controls", "hold_to_fire", true)),
		func(value: bool) -> void: _store("controls", "hold_to_fire", value)))
	page.add_child(UIKit.toggle_row("ADS is a toggle", bool(SettingsStore.get_value("controls", "ads_toggle", false)),
		func(value: bool) -> void: _store("controls", "ads_toggle", value)))
	page.add_child(UIKit.toggle_row("Auto reload when empty", bool(SettingsStore.get_value("controls", "auto_reload", true)),
		func(value: bool) -> void: _store("controls", "auto_reload", value)))
	page.add_child(UIKit.toggle_row("Aim assist", bool(SettingsStore.get_value("controls", "aim_assist", true)),
		func(value: bool) -> void: _store("controls", "aim_assist", value)))
	page.add_child(UIKit.toggle_row("Left-side fire button", bool(SettingsStore.get_value("controls", "left_fire_button", false)),
		func(value: bool) -> void: _store("controls", "left_fire_button", value)))
	page.add_child(_reset_button("controls"))
	return _wrap("Controls", page)


func _graphics_tab() -> Control:
	var page := _tab_page("Graphics")
	page.add_child(UIKit.section_title("PERFORMANCE"))
	var fps_row := HBoxContainer.new()
	fps_row.add_theme_constant_override("separation", 10)
	fps_row.add_child(UIKit.label("Frame rate cap", 15, UIKit.TEXT_DIM))
	var fps := OptionButton.new()
	for option in [30, 45, 60]:
		fps.add_item(str(option), option)
	fps.select(_option_index(fps, int(SettingsStore.get_value("graphics", "fps_cap", 30))))
	fps.item_selected.connect(func(index: int) -> void:
		_store("graphics", "fps_cap", fps.get_item_id(index)))
	fps_row.add_child(fps)
	page.add_child(fps_row)
	page.add_child(UIKit.slider_row("Resolution scale", 0.5, 1.0, 0.05,
		float(SettingsStore.get_value("graphics", "resolution_scale", 0.85)),
		func(value: float) -> void: _store("graphics", "resolution_scale", value, false)))
	page.add_child(UIKit.toggle_row("Battery saver", bool(SettingsStore.get_value("graphics", "battery_saver", false)),
		func(value: bool) -> void: _store("graphics", "battery_saver", value)))
	page.add_child(UIKit.toggle_row("Show FPS", bool(SettingsStore.get_value("graphics", "show_fps", false)),
		func(value: bool) -> void: _store("graphics", "show_fps", value)))
	page.add_child(UIKit.toggle_row("Blob shadows", str(SettingsStore.get_value("graphics", "shadows", "blob")) == "blob",
		func(value: bool) -> void: _store("graphics", "shadows", "blob" if value else "off")))
	page.add_child(UIKit.label("Blob shadows are one flat quad per character; directional shadows stay off on low-end devices.", 13, UIKit.TEXT_DIM))
	page.add_child(_reset_button("graphics"))
	return _wrap("Graphics", page)


func _display_tab() -> Control:
	var page := _tab_page("Display")
	page.add_child(UIKit.section_title("CAMERA"))
	page.add_child(UIKit.slider_row("Field of view", 60.0, 100.0, 1.0,
		float(SettingsStore.get_value("display", "fov", 75.0)),
		func(value: float) -> void: _store("display", "fov", value, false)))
	var perspective := HBoxContainer.new()
	perspective.add_theme_constant_override("separation", 10)
	perspective.add_child(UIKit.label("Default perspective", 15, UIKit.TEXT_DIM))
	var picker := OptionButton.new()
	picker.add_item("Third person", 0)
	picker.add_item("First person", 1)
	picker.select(0 if str(SettingsStore.get_value("display", "perspective", "tpp")) == "tpp" else 1)
	picker.item_selected.connect(func(index: int) -> void:
		_store("display", "perspective", "tpp" if index == 0 else "fpp"))
	perspective.add_child(picker)
	page.add_child(perspective)
	page.add_child(UIKit.slider_row("HUD scale", 0.7, 1.4, 0.05,
		float(SettingsStore.get_value("display", "hud_scale", 1.0)),
		func(value: float) -> void: _store("display", "hud_scale", value, false)))
	page.add_child(UIKit.toggle_row("Damage numbers", bool(SettingsStore.get_value("display", "damage_numbers", true)),
		func(value: bool) -> void: _store("display", "damage_numbers", value)))
	page.add_child(UIKit.section_title("HUD"))
	var hud_button := UIKit.button("CUSTOM HUD EDITOR", Vector2(240, 44))
	hud_button.pressed.connect(func() -> void: SceneFlow.goto("res://HUD/hud_editor_preview.tscn"))
	page.add_child(hud_button)
	page.add_child(UIKit.label("3 saved layouts, 2/3/4-finger presets, drag/resize/opacity.", 13, UIKit.TEXT_DIM))
	page.add_child(_reset_button("display"))
	return _wrap("Display", page)


func _wrap(tab_title: String, page: VBoxContainer) -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = tab_title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 10)
	inner.add_child(page)
	scroll.add_child(inner)
	return scroll


func _reset_button(section: String) -> Button:
	var button := UIKit.button("RESET %s" % section.to_upper(), Vector2(190, 40))
	button.pressed.connect(func() -> void:
		SettingsStore.reset_section(section)
		_rebuild.call_deferred())
	return button


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_build()


func _store(section: String, key: String, value: Variant, persist := true) -> void:
	SettingsStore.set_value(section, key, value, persist)


func _option_index(option: OptionButton, value: int) -> int:
	for i in option.item_count:
		if option.get_item_id(i) == value:
			return i
	return 0
