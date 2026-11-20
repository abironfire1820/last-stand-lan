class_name TrajectoryPreview
extends Node3D
## Grenade arc preview: an unshaded line strip following the same ballistic
## samples the real throw uses. Visible only while cooking.

var _mesh_instance: MeshInstance3D
var _mesh: ImmediateMesh
var _visible_path := false


func _ready() -> void:
	_mesh = ImmediateMesh.new()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = _mesh
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = false
	_mesh_instance.material_override = material
	add_child(_mesh_instance)
	visible = false


func show_path(points: PackedVector3Array) -> void:
	if points.size() < 2:
		hide_path()
		return
	_visible_path = true
	visible = true
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var count := points.size()
	for i in count:
		var t := float(i) / float(maxi(count - 1, 1))
		_mesh.surface_set_color(Color(1.0, 0.85, 0.35, lerpf(0.9, 0.25, t)))
		_mesh.surface_add_vertex(to_local(points[i]))
	_mesh.surface_end()
	# Impact marker at the last sampled point.
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var last := to_local(points[count - 1])
	var marker := 0.18
	for offset in [Vector3(marker, 0, 0), Vector3(0, marker, 0), Vector3(0, 0, marker)]:
		_mesh.surface_set_color(Color(1.0, 0.55, 0.25, 0.9))
		_mesh.surface_add_vertex(last - offset)
		_mesh.surface_set_color(Color(1.0, 0.55, 0.25, 0.9))
		_mesh.surface_add_vertex(last + offset)
	_mesh.surface_end()


func hide_path() -> void:
	_visible_path = false
	visible = false
	_mesh.clear_surfaces()


func is_showing() -> bool:
	return _visible_path
