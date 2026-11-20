extends Control
## Splash -> Lobby (blueprint section 2). Doubles as the first-launch warm-up.

var _started := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()


func _build() -> void:
	var background := ColorRect.new()
	background.color = Color(0.05, 0.07, 0.09)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := UIKit.label("LAST STAND", 56, UIKit.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var subtitle := UIKit.label("LAN TEAM DEATHMATCH  ·  FIRST TO 40 KILLS", 17, UIKit.ACCENT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)

	box.add_child(UIKit.spacer(26))

	var play := UIKit.button("PLAY", Vector2(260, 64), true)
	play.pressed.connect(_continue)
	box.add_child(play)

	box.add_child(UIKit.spacer(10))
	var hint := UIKit.label("No internet. No accounts. Same Wi-Fi or a phone hotspot.", 14, UIKit.TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	var version := UIKit.label("v%s  ·  Godot %s" % [
		str(ProjectSettings.get_setting("application/config/version", "0.1.0")),
		Engine.get_version_info().get("string", "")], 12, UIKit.TEXT_DIM)
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(version)
	version.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	version.offset_top = -30
	version.offset_bottom = -10


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_continue()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ENTER:
		_continue()
	elif event is InputEventScreenTouch and event.pressed:
		_continue()


func _continue() -> void:
	if _started:
		return
	_started = true
	SceneFlow.goto_lobby()
