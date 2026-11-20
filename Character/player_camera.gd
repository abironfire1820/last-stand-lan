class_name PlayerCamera
extends Node3D
## Local camera rig: yaw, pitch, TPP/FPP, ADS zoom and recoil.
## The parent Player owns this node's RID exclusion from the spring arm.

@export var base_fov := 75.0
@export var tpp_distance := 2.9
@export var tpp_shoulder := 0.32
@export var eye_height := 1.5
@export var crouch_eye_height := 1.02

@onready var pitch_node: Node3D = $Pitch
@onready var spring: SpringArm3D = $Pitch/SpringArm
@onready var camera: Camera3D = $Pitch/SpringArm/Camera3D

var yaw := 0.0
var pitch := 0.0
var perspective := "tpp"
var ads := false
var ads_zoom := 1.3

var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _target_eye := eye_height
var _target_spring := tpp_distance
var _invert_y := false
var _base_sensitivity := 1.0
var _ads_sensitivity := 0.75


func _ready() -> void:
	perspective = str(SettingsStore.get_value("display", "perspective", "tpp"))
	base_fov = float(SettingsStore.get_value("display", "fov", 75.0))
	_invert_y = bool(SettingsStore.get_value("controls", "invert_y", false))
	_base_sensitivity = float(SettingsStore.get_value("controls", "camera_sensitivity", 1.0))
	_ads_sensitivity = float(SettingsStore.get_value("controls", "ads_sensitivity", 0.75))
	camera.fov = base_fov
	spring.collision_mask = 1
	_apply_perspective()


func set_owner_body(rid: RID) -> void:
	spring.add_excluded_object(rid)


func _process(delta: float) -> void:
	_recoil_pitch = lerpf(_recoil_pitch, 0.0, clampf(delta * 7.0, 0.0, 1.0))
	_recoil_yaw = lerpf(_recoil_yaw, 0.0, clampf(delta * 7.0, 0.0, 1.0))
	rotation.y = yaw + _recoil_yaw
	pitch_node.rotation.x = clampf(pitch + _recoil_pitch, -1.35, 1.2)

	var target_fov := base_fov / (ads_zoom if ads else 1.0)
	if absf(camera.fov - target_fov) > 0.05:
		camera.fov = lerpf(camera.fov, target_fov, clampf(delta * 12.0, 0.0, 1.0))

	position.y = lerpf(position.y, _target_eye, clampf(delta * 10.0, 0.0, 1.0))
	spring.spring_length = lerpf(spring.spring_length, _target_spring, clampf(delta * 12.0, 0.0, 1.0))


## delta_px is a screen-space drag delta (mouse or touch).
func apply_look(delta_px: Vector2, sensitivity_scale: float = 1.0) -> void:
	var deg_per_px := 0.11 * _base_sensitivity * sensitivity_scale
	if ads:
		deg_per_px *= _ads_sensitivity
	yaw -= delta_px.x * deg_per_px
	var vertical := delta_px.y * deg_per_px
	pitch += -vertical if _invert_y else vertical
	pitch = clampf(pitch, -1.25, 1.05)


## Immediate aim change (aim assist). Applies the rotation in the same frame so
## a shot fired right after the snap uses the new direction.
func set_aim(yaw_value: float, pitch_value: float) -> void:
	yaw = yaw_value
	pitch = clampf(pitch_value, -1.25, 1.05)
	rotation.y = yaw + _recoil_yaw
	pitch_node.rotation.x = clampf(pitch + _recoil_pitch, -1.35, 1.2)
	force_update_transform()
	pitch_node.force_update_transform()
	camera.force_update_transform()


func add_recoil(kick: Vector2) -> void:
	_recoil_pitch -= deg_to_rad(kick.y)
	_recoil_yaw += deg_to_rad(kick.x)


func set_ads(enabled: bool, zoom: float = 1.3) -> void:
	ads = enabled
	ads_zoom = maxf(zoom, 1.0)
	if perspective == "fpp":
		_target_spring = 0.0
	elif enabled:
		_target_spring = 1.1
	else:
		_target_spring = tpp_distance
	camera.fov = base_fov / (ads_zoom if ads else 1.0)


func set_perspective(mode: String) -> void:
	perspective = "fpp" if mode == "fpp" else "tpp"
	_apply_perspective()


func toggle_perspective() -> String:
	set_perspective("tpp" if perspective == "fpp" else "fpp")
	return perspective


func set_crouched(crouched: bool) -> void:
	_target_eye = crouch_eye_height if crouched else eye_height


func aim_origin() -> Vector3:
	return camera.global_position


func aim_direction() -> Vector3:
	return -camera.global_transform.basis.z


func _apply_perspective() -> void:
	if perspective == "fpp":
		spring.spring_length = 0.0
		_target_spring = 0.0
		spring.position = Vector3.ZERO
	else:
		spring.spring_length = tpp_distance
		_target_spring = 1.1 if ads else tpp_distance
		spring.position = Vector3(tpp_shoulder, 0.05, 0)
	if ads:
		camera.fov = base_fov / ads_zoom
	else:
		camera.fov = base_fov
