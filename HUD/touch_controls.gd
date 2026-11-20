class_name TouchControls
extends Control
## On-screen controls (blueprint section 9). The Custom HUD editor (M9) will
## allow moving/resizing these; positions here are the default 2-finger layout.

signal pause_requested

var player: Player = null

var _joystick: VirtualJoystick
var _look_pad: LookPad
var _fire_button: Button
var _ads_button: Button
var _jump_button: Button
var _crouch_button: Button
var _reload_button: Button
var _swap_button: Button
var _grenade_button: Button
var _sprint_button: Button
var _perspective_button: Button
var _pause_button: Button
var _left_fire: Button

var _hud_scale := 1.0
var _ads_toggle := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hud_scale = clampf(float(SettingsStore.get_value("display", "hud_scale", 1.0)), 0.7, 1.4)
	_ads_toggle = bool(SettingsStore.get_value("controls", "ads_toggle", false))
	_build()


func setup(target: Player) -> void:
	player = target


func _process(_delta: float) -> void:
	if player == null or not player.is_local:
		return
	if OS.has_feature("mobile"):
		return
	# Desktop fallback so the M1 build can be profiled without a phone.
	var axis := Vector2(
		Input.get_axis("move_left", "move_right"),
		Input.get_axis("move_back", "move_forward"))
	if _joystick.value.length() < 0.05:
		player.set_move_input(axis)
	if Input.is_action_just_pressed("jump"):
		player.request_jump()
	if Input.is_action_just_pressed("crouch"):
		player.toggle_crouch()
	if Input.is_action_just_pressed("reload"):
		player.reload()
	if Input.is_action_just_pressed("throw_grenade"):
		player.begin_grenade_cook()
	if Input.is_action_just_released("throw_grenade"):
		player.release_grenade()
	if Input.is_action_just_pressed("toggle_perspective"):
		player.toggle_perspective()
	if Input.is_action_just_pressed("pause_menu"):
		pause_requested.emit()


func _build() -> void:
	_look_pad = LookPad.new()
	_look_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_look_pad)
	_look_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	_look_pad.dragged.connect(func(relative: Vector2) -> void:
		if player != null:
			player.add_look(relative))

	_joystick = VirtualJoystick.new()
	_joystick.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_joystick)
	_place(_joystick, Vector2(0, 1), Vector2(28, -28 - 300 * _hud_scale), Vector2(300, 300) * _hud_scale)
	_joystick.moved.connect(func(axis: Vector2) -> void:
		if player != null:
			player.set_move_input(axis))

	_fire_button = _action_button("FIRE", Vector2(150, 150), true)
	_place(_fire_button, Vector2(1, 1), Vector2(-196, -196), Vector2(150, 150) * _hud_scale)
	_bind_hold(_fire_button, func(pressed: bool) -> void:
		if player != null:
			player.set_fire(pressed))

	_ads_button = _action_button("ADS", Vector2(84, 84), false)
	_place(_ads_button, Vector2(1, 1), Vector2(-300, -132), Vector2(84, 84) * _hud_scale)
	if _ads_toggle:
		_ads_button.pressed.connect(func() -> void:
			if player != null:
				player.toggle_ads())
	else:
		_bind_hold(_ads_button, func(pressed: bool) -> void:
			if player != null:
				player.set_ads(pressed))

	_jump_button = _action_button("JUMP", Vector2(84, 84), false)
	_place(_jump_button, Vector2(1, 1), Vector2(-112, -318), Vector2(84, 84) * _hud_scale)
	_jump_button.pressed.connect(func() -> void:
		if player != null:
			player.request_jump())

	_crouch_button = _action_button("CROUCH", Vector2(84, 84), false)
	_place(_crouch_button, Vector2(1, 1), Vector2(-300, -232), Vector2(84, 84) * _hud_scale)
	_crouch_button.pressed.connect(func() -> void:
		if player != null:
			player.toggle_crouch())

	_reload_button = _action_button("RELOAD", Vector2(84, 84), false)
	_place(_reload_button, Vector2(1, 1), Vector2(-206, -318), Vector2(84, 84) * _hud_scale)
	_reload_button.pressed.connect(func() -> void:
		if player != null:
			player.reload())

	_swap_button = _action_button("SWAP", Vector2(76, 76), false)
	_place(_swap_button, Vector2(1, 1), Vector2(-396, -108), Vector2(76, 76) * _hud_scale)
	_swap_button.pressed.connect(func() -> void:
		if player != null:
			player.next_weapon())

	_grenade_button = _action_button("NADE", Vector2(76, 76), false)
	_place(_grenade_button, Vector2(1, 1), Vector2(-396, -196), Vector2(76, 76) * _hud_scale)
	# Hold to cook, release to throw (fuse runs from the press).
	_grenade_button.button_down.connect(func() -> void:
		if player != null:
			player.begin_grenade_cook())
	_grenade_button.button_up.connect(func() -> void:
		if player != null:
			player.release_grenade())

	_sprint_button = _action_button("SPRINT", Vector2(92, 68), false)
	_place(_sprint_button, Vector2(0, 1), Vector2(40, -352), Vector2(92, 68) * _hud_scale)
	_sprint_button.pressed.connect(func() -> void:
		if player != null:
			player.toggle_sprint())

	_perspective_button = _action_button("TPP", Vector2(76, 56), false)
	_place(_perspective_button, Vector2(0, 0), Vector2(28, 90), Vector2(76, 56) * _hud_scale)
	_perspective_button.pressed.connect(func() -> void:
		if player != null:
			player.toggle_perspective()
			_perspective_button.text = "FPP" if player.camera_rig.perspective == "fpp" else "TPP")

	_pause_button = _action_button("II", Vector2(64, 48), false)
	_place(_pause_button, Vector2(0, 0), Vector2(28, 28), Vector2(64, 48) * _hud_scale)
	_pause_button.pressed.connect(func() -> void: pause_requested.emit())

	if bool(SettingsStore.get_value("controls", "left_fire_button", false)):
		_left_fire = _action_button("FIRE", Vector2(96, 96), false)
		_place(_left_fire, Vector2(0, 1), Vector2(40, -470), Vector2(96, 96) * _hud_scale)
		_bind_hold(_left_fire, func(pressed: bool) -> void:
			if player != null:
				player.set_fire(pressed))

	apply_hud_layout(HudLayouts.active_elements())


## Element registry used by the HUD editor: id -> live Controls.
func layout_nodes() -> Dictionary:
	var nodes := {
		"look_area": [_look_pad],
		"move_stick": [_joystick],
		"fire": [_fire_button],
		"ads": [_ads_button],
		"jump": [_jump_button],
		"crouch": [_crouch_button],
		"reload": [_reload_button],
		"weapon_swap": [_swap_button],
		"grenade": [_grenade_button],
		"sprint": [_sprint_button],
		"perspective": [_perspective_button],
		"pause": [_pause_button],
	}
	if _left_fire != null:
		nodes["fire_left"] = [_left_fire]
	return nodes


func apply_hud_layout(layout: Dictionary) -> void:
	var viewport_size := get_viewport_rect().size
	if size.x > 4.0 and size.y > 4.0:
		viewport_size = size
	var nodes := layout_nodes()
	for id in layout.keys():
		var entry: Dictionary = layout[id]
		for control in nodes.get(id, []):
			if control != null and is_instance_valid(control):
				HudLayouts.apply_to_control(control, entry, viewport_size)


func _action_button(text: String, min_size: Vector2, accent: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 18)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.25, 0.66, 0.96, 0.35) if accent else Color(0.12, 0.16, 0.2, 0.5)
	normal.set_corner_radius_all(999)
	normal.border_color = Color(1, 1, 1, 0.18)
	normal.set_border_width_all(2)
	button.add_theme_stylebox_override("normal", normal)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.25, 0.66, 0.96, 0.65) if accent else Color(0.16, 0.22, 0.28, 0.75)
	button.add_theme_stylebox_override("pressed", pressed)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.25, 0.66, 0.96, 0.45) if accent else Color(0.15, 0.2, 0.25, 0.6)
	button.add_theme_stylebox_override("hover", hover)
	button.custom_minimum_size = min_size
	add_child(button)
	return button


func _bind_hold(button: Button, callback: Callable) -> void:
	button.button_down.connect(func() -> void: callback.call(true))
	button.button_up.connect(func() -> void: callback.call(false))


func _place(node: Control, anchor: Vector2, offset: Vector2, node_size: Vector2) -> void:
	node.anchor_left = anchor.x
	node.anchor_right = anchor.x
	node.anchor_top = anchor.y
	node.anchor_bottom = anchor.y
	node.offset_left = offset.x
	node.offset_top = offset.y
	node.offset_right = offset.x + node_size.x
	node.offset_bottom = offset.y + node_size.y


class LookPad extends Control:
	signal dragged(relative: Vector2)

	var _active := false
	var _touch_index := -1

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _touch_index == -1:
				_touch_index = event.index
				_active = true
			elif not event.pressed and event.index == _touch_index:
				_touch_index = -1
				_active = false
		elif event is InputEventScreenDrag and event.index == _touch_index:
			dragged.emit(event.relative)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_active = event.pressed
		elif event is InputEventMouseMotion and _active:
			dragged.emit(event.relative)


class VirtualJoystick extends Control:
	signal moved(axis: Vector2)

	const BASE_RADIUS := 118.0
	const KNOB_RADIUS := 44.0
	const DEADZONE := 0.12

	var value := Vector2.ZERO

	var _touch_index := -1
	var _dragging := false
	var _knob := Vector2.ZERO

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _touch_index == -1:
				_touch_index = event.index
				_dragging = true
				_update(event.position)
			elif not event.pressed and event.index == _touch_index:
				_touch_index = -1
				_release()
		elif event is InputEventScreenDrag and event.index == _touch_index:
			_update(event.position)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			if event.pressed:
				_update(event.position)
			else:
				_release()
		elif event is InputEventMouseMotion and _dragging:
			_update(event.position)

	func _release() -> void:
		_dragging = false
		value = Vector2.ZERO
		_knob = Vector2.ZERO
		moved.emit(Vector2.ZERO)
		queue_redraw()

	func _update(local_position: Vector2) -> void:
		var center := size * 0.5
		var offset := local_position - center
		var radius := BASE_RADIUS * (size.x / 300.0)
		if offset.length() > radius:
			offset = offset.normalized() * radius
		_knob = offset
		var axis := offset / radius
		if axis.length() < DEADZONE:
			axis = Vector2.ZERO
		else:
			axis = axis.normalized() * ((axis.length() - DEADZONE) / (1.0 - DEADZONE))
		value = axis
		moved.emit(Vector2(axis.x, -axis.y))
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var radius := BASE_RADIUS * (size.x / 300.0)
		draw_circle(center, radius, Color(1, 1, 1, 0.07))
		draw_arc(center, radius, 0.0, TAU, 40, Color(1, 1, 1, 0.16), 2.0)
		draw_circle(center + _knob, KNOB_RADIUS * (size.x / 300.0), Color(1, 1, 1, 0.22))
