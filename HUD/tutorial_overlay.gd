class_name TutorialOverlay
extends Control
## First-match hint banner (M10). Purely informational: it never captures input
## and disappears once every hint is cleared or the player taps Skip. Completion
## is stored in settings so it only appears on a fresh install.

signal finished

var _state := TutorialState.new()
var _player: Player
var _panel: PanelContainer
var _hint_label: Label
var _progress_label: Label
var _last_position := Vector3.ZERO
var _tracking := false


func setup(player: Player) -> void:
	_player = player
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -280.0
	offset_right = 280.0
	offset_top = 92.0
	offset_bottom = 170.0
	_build()
	if _player != null:
		_last_position = _player.global_position
		_tracking = true
		_player.spawned_shot.connect(_on_player_fired)
		_player.grenade_thrown.connect(_on_grenade_thrown)
	_refresh()


func _build() -> void:
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.09, 0.82)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	style.border_color = Color(0.25, 0.66, 0.96, 0.45)
	style.set_border_width_all(1)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_panel.add_child(row)

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_box)
	_hint_label = UIKit.label("", 18, UIKit.TEXT)
	text_box.add_child(_hint_label)
	_progress_label = UIKit.label("", 12, UIKit.TEXT_DIM)
	text_box.add_child(_progress_label)

	var skip := UIKit.button("Skip", Vector2(86, 44))
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(_finish)
	row.add_child(skip)


func _process(delta: float) -> void:
	if not _tracking or _player == null or not is_instance_valid(_player):
		return
	if _state.is_done():
		return
	var position := _player.global_position
	if _player.alive:
		var flat := Vector2(position.x - _last_position.x, position.z - _last_position.z).length()
		# Ignore respawn teleports; only real walking counts.
		if flat < 3.0 and _state.note_moved(flat):
			_refresh()
	_last_position = position
	if _state.note_ads(_player.ads):
		_refresh()


func _on_player_fired() -> void:
	if _state.note_fired():
		_refresh()


func _on_grenade_thrown(_data: GrenadeData, _origin: Vector3, _direction: Vector3, _fuse: float) -> void:
	if _state.note_grenade():
		_refresh()


func _refresh() -> void:
	if _state.is_done():
		_finish()
		return
	_hint_label.text = _state.hint_text()
	_progress_label.text = "TIP %d / %d" % [_state.index + 1, TutorialState.STEPS.size()]


func _finish() -> void:
	if not is_instance_valid(self) or is_queued_for_deletion():
		return
	SettingsStore.set_value("display", "tutorial_done", true)
	_tracking = false
	finished.emit()
	queue_free()
