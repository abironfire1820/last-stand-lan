class_name CharacterVisual
extends RefCounted
## Builds the shared low-poly character (body + head + team ring) used by the
## player and the lobby party table. No textures: flat vertex-style colors only.

const BODY_HEIGHT := 1.15
const HEAD_RADIUS := 0.22


static func build(outfit: Dictionary, skin_color: Color, team_color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Visual"

	var primary := Color(str(outfit.get("primary", "#5b6472")))
	var secondary := Color(str(outfit.get("secondary", "#3b434f")))
	var hat := Color(str(outfit.get("hat", "#2b3139")))

	var torso := MeshInstance3D.new()
	var torso_mesh := BoxMesh.new()
	torso_mesh.size = Vector3(0.62, 0.72, 0.36)
	torso.mesh = torso_mesh
	torso.position = Vector3(0, 0.92, 0)
	torso.material_override = _material(primary)
	root.add_child(torso)

	var legs := MeshInstance3D.new()
	var legs_mesh := BoxMesh.new()
	legs_mesh.size = Vector3(0.5, 0.56, 0.32)
	legs.mesh = legs_mesh
	legs.position = Vector3(0, 0.28, 0)
	legs.material_override = _material(secondary)
	root.add_child(legs)

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = HEAD_RADIUS
	head_mesh.height = HEAD_RADIUS * 2.0
	head_mesh.radial_segments = 12
	head_mesh.rings = 6
	head.mesh = head_mesh
	head.position = Vector3(0, 1.47, 0)
	head.material_override = _material(skin_color)
	root.add_child(head)

	var helmet := MeshInstance3D.new()
	var helmet_mesh := SphereMesh.new()
	helmet_mesh.radius = HEAD_RADIUS + 0.03
	helmet_mesh.height = HEAD_RADIUS * 1.3
	helmet_mesh.radial_segments = 12
	helmet_mesh.rings = 4
	helmet.mesh = helmet_mesh
	helmet.position = Vector3(0, 1.58, 0)
	helmet.material_override = _material(hat)
	root.add_child(helmet)

	var ring := MeshInstance3D.new()
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 0.34
	ring_mesh.bottom_radius = 0.34
	ring_mesh.height = 0.03
	ring_mesh.radial_segments = 20
	ring.mesh = ring_mesh
	ring.position = Vector3(0, 0.02, 0)
	ring.material_override = _material(team_color)
	root.add_child(ring)

	return root


static func name_tag(text: String, color: Color = Color(0.95, 0.97, 1.0)) -> Label3D:
	var tag := Label3D.new()
	tag.text = text
	tag.position = Vector3(0, 1.95, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = false
	tag.font_size = 44
	tag.outline_size = 10
	tag.modulate = color
	tag.pixel_size = 0.006
	return tag


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	material.metallic = 0.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return material
