class_name BlobShadow
extends MeshInstance3D
## Cheap ground shadow for characters (M10). Directional shadows stay off on
## low-end devices, so each character carries one unshaded quad on the floor.
## The quad and its radial gradient are shared statics; only the ray query and
## material alpha are per character, so this allocates nothing per frame.

const RADIUS := 1.25
const UPDATE_INTERVAL := 0.08
const RAY_START_HEIGHT := 0.2
const RAY_LENGTH := 6.0
const MAX_HEIGHT := 3.0

static var _quad: QuadMesh
static var _texture: GradientTexture2D

var _target: Node3D
var _focus: Node3D
var _timer := 0.0
var _material: StandardMaterial3D
var _base_alpha := 0.4
var _query := PhysicsRayQueryParameters3D.new()


## Attaches a shadow to a character body. Returns null when blob shadows are
## disabled in settings, so callers can ignore the result.
static func attach(target: Node3D, alpha: float = 0.4) -> BlobShadow:
	if target == null:
		return null
	var shadow := BlobShadow.new()
	shadow.name = "BlobShadow"
	shadow._target = target
	shadow._base_alpha = alpha
	target.add_child(shadow)
	return shadow


static func shadows_enabled() -> bool:
	return str(SettingsStore.get_value("graphics", "shadows", "blob")) == "blob"


static func shared_texture() -> GradientTexture2D:
	if _texture != null:
		return _texture
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.62, Color(1, 1, 1, 0.55))
	_texture = GradientTexture2D.new()
	_texture.gradient = gradient
	_texture.fill = GradientTexture2D.FILL_RADIAL
	_texture.fill_from = Vector2(0.5, 0.5)
	_texture.fill_to = Vector2(1.0, 0.5)
	_texture.width = 64
	_texture.height = 64
	return _texture


static func shared_quad() -> QuadMesh:
	if _quad != null:
		return _quad
	_quad = QuadMesh.new()
	_quad.size = Vector2(RADIUS * 2.0, RADIUS * 2.0)
	_quad.orientation = PlaneMesh.FACE_Y
	return _quad


func _ready() -> void:
	mesh = shared_quad()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_texture = shared_texture()
	_material.albedo_color = Color(0.02, 0.025, 0.03, _base_alpha)
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.disable_receive_shadows = true
	_material.render_priority = 1
	material_override = _material
	visible = false
	_update_shadow()


## The visual body can be rebuilt on respawn / team change; keep the shadow
## anchored to the physics body instead of the visual node.
func set_focus(node: Node3D) -> void:
	_focus = node


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = UPDATE_INTERVAL
	_update_shadow()


func _update_shadow() -> void:
	if _target == null or not is_instance_valid(_target):
		visible = false
		return
	if not shadows_enabled() or not _target.visible:
		visible = false
		return
	if _target is CollisionObject3D:
		_query.exclude = [_target.get_rid()]
	var alive_value = _target.get("alive")
	if alive_value != null and not bool(alive_value):
		visible = false
		return

	var space := get_world_3d().direct_space_state
	if space == null:
		visible = false
		return
	var origin := _target.global_position + Vector3.UP * RAY_START_HEIGHT
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		origin, origin + Vector3.DOWN * RAY_LENGTH, 1, _query.exclude))
	if hit.is_empty():
		visible = false
		return
	var ground: Vector3 = hit["position"]
	var height := clampf(origin.y - ground.y, 0.0, MAX_HEIGHT)
	global_position = ground + Vector3.UP * 0.02
	var grow := clampf(1.0 - height * 0.16, 0.6, 1.0)
	scale = Vector3(grow, 1.0, grow)
	_material.albedo_color.a = _base_alpha * clampf(1.0 - height * 0.22, 0.25, 1.0)
	visible = true
