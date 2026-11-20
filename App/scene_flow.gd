extends Node
## Scene transitions with a short fade (autoload: SceneFlow).

const SPLASH := "res://App/splash.tscn"
const LOBBY := "res://Lobby/lobby.tscn"
const MATCH := "res://Match/match.tscn"

var _fade: ColorRect
var _layer: CanvasLayer
var _busy := false


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 100
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.04, 0.05, 0.07, 1.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.modulate.a = 0.0
	_layer.add_child(_fade)


func goto(scene_path: String) -> void:
	if _busy:
		return
	_busy = true
	await _fade_to(1.0, 0.12)
	get_tree().paused = false
	var err := get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("SceneFlow: could not load %s (error %d)" % [scene_path, err])
	await get_tree().process_frame
	await _fade_to(0.0, 0.16)
	_busy = false


func goto_splash() -> void:
	await goto(SPLASH)


func goto_lobby() -> void:
	await goto(LOBBY)


func goto_match() -> void:
	await goto(MATCH)


func _fade_to(alpha: float, duration: float) -> void:
	if _fade == null:
		return
	var tween := create_tween()
	tween.tween_property(_fade, "modulate:a", alpha, duration)
	await tween.finished
