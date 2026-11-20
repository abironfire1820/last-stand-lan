class_name ExplosionFx
extends Node3D
## Pooled explosion flash. Explosions reuse a small set of meshes instead of
## spawning and freeing nodes (low-end Android target: no per-blast allocation).
## Purely visual; it never deals damage.

const POOL_MAX := 4

static var _pool: Array[Node3D] = []

var _life := 0.0
var _duration := 0.32
var _radius := 2.0
var _mesh: MeshInstance3D
var _busy := false


static func spawn(parent: Node, at: Vector3, radius: float) -> Node3D:
	if parent == null:
		return null
	var node: ExplosionFx = null
	while _pool.size() > 0:
		var candidate = _pool.pop_back()
		if is_instance_valid(candidate) and candidate.get_parent() != null:
			node = candidate
			break
	if node == null:
		node = ExplosionFx.new()
		parent.add_child(node)
	node.global_position = at
	node._play(radius)
	return node


func _play(radius: float) -> void:
	_radius = maxf(radius, 0.5)
	_life = _duration
	_busy = true
	visible = true
	scale = Vector3.ONE * 0.35
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 8
		sphere.rings = 4
		_mesh.mesh = sphere
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(1.0, 0.72, 0.32, 0.9)
		material.no_depth_test = true
		_mesh.material_override = material
		add_child(_mesh)
	set_process(true)


func _process(delta: float) -> void:
	if not _busy:
		return
	_life -= delta
	var t := clampf(1.0 - _life / _duration, 0.0, 1.0)
	scale = Vector3.ONE * lerpf(0.35, _radius * 2.0, t)
	if _mesh != null:
		var material := _mesh.material_override as StandardMaterial3D
		if material != null:
			material.albedo_color.a = lerpf(0.9, 0.0, t)
	if _life <= 0.0:
		_release()


func _release() -> void:
	_busy = false
	visible = false
	set_process(false)
	if _pool.size() < POOL_MAX:
		_pool.append(self)
	else:
		queue_free()
