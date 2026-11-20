class_name TestMap
extends RefCounted
## Procedural low-poly test arena (~80x80 m) for M1.
## Three lanes, symmetric cover, baked-lighting-friendly flat materials.
## Real authored maps (Data/maps.json builders) arrive with M7/M10 polish.

const SIZE := 80.0
## Bump when the arena geometry changes so the cached navmesh is rebuilt.
const GEOMETRY_VERSION := 1


static func build(root: Node3D, map_id: String) -> Dictionary:
	var map_data := DataStore.get_map(map_id)
	if map_data.is_empty():
		map_data = DataStore.get_map("yard")

	_add_box(root, Vector3(0, -0.5, 0), Vector3(SIZE, 1.0, SIZE), Color("#3a4038"))
	_add_box(root, Vector3(0, -0.1, 0), Vector3(SIZE * 0.98, 0.2, SIZE * 0.98), Color("#4a5148"))

	# Perimeter walls.
	var wall_height := 7.0
	_add_box(root, Vector3(0, wall_height * 0.5, -SIZE * 0.5), Vector3(SIZE, wall_height, 1.0), Color("#5a5f55"))
	_add_box(root, Vector3(0, wall_height * 0.5, SIZE * 0.5), Vector3(SIZE, wall_height, 1.0), Color("#5a5f55"))
	_add_box(root, Vector3(-SIZE * 0.5, wall_height * 0.5, 0), Vector3(1.0, wall_height, SIZE), Color("#5a5f55"))
	_add_box(root, Vector3(SIZE * 0.5, wall_height * 0.5, 0), Vector3(1.0, wall_height, SIZE), Color("#5a5f55"))

	# Team floor patches mark the spawn sides.
	_add_flat(root, Vector3(-30, 0.02, 8), Vector3(16, 0.02, 26), Color(0.22, 0.45, 0.75, 0.35))
	_add_flat(root, Vector3(30, 0.02, 8), Vector3(16, 0.02, 26), Color(0.75, 0.28, 0.26, 0.35))

	# Central two-storey block with a walkable roof ramp (verticality).
	_add_box(root, Vector3(0, 1.5, 0), Vector3(10, 3.0, 8), Color("#6b6257"))
	_add_box(root, Vector3(-6.4, 0.9, 0), Vector3(5.0, 1.8, 5.6), Color("#7a7164"))
	_add_box(root, Vector3(6.4, 0.9, 0), Vector3(5.0, 1.8, 5.6), Color("#7a7164"))

	# Mirrored cover (crates and low walls) across three lanes.
	var lane_z := [-24.0, 0.0, 24.0]
	for z in lane_z:
		_add_box(root, Vector3(-14, 0.6, z + 4), Vector3(3.2, 1.2, 3.2), Color("#8a8358"))
		_add_box(root, Vector3(14, 0.6, z + 4), Vector3(3.2, 1.2, 3.2), Color("#8a8358"))
		_add_box(root, Vector3(-8, 0.5, z - 6), Vector3(5.0, 1.0, 0.8), Color("#7f8560"))
		_add_box(root, Vector3(8, 0.5, z - 6), Vector3(5.0, 1.0, 0.8), Color("#7f8560"))
		_add_box(root, Vector3(0, 1.1, z * 0.65), Vector3(1.4, 2.2, 1.4), Color("#6f7a5c"))
		_add_box(root, Vector3(-22, 1.0, z * 0.6), Vector3(2.0, 2.0, 6.0), Color("#5d6455"))
		_add_box(root, Vector3(22, 1.0, z * 0.6), Vector3(2.0, 2.0, 6.0), Color("#5d6455"))

	var spawns_blue: Array[Vector3] = []
	for entry in map_data.get("spawns_blue", []):
		spawns_blue.append(_to_vec3(entry))
	var spawns_red: Array[Vector3] = []
	for entry in map_data.get("spawns_red", []):
		spawns_red.append(_to_vec3(entry))
	if spawns_blue.is_empty():
		spawns_blue.append(Vector3(-26, 0.1, 18))
	if spawns_red.is_empty():
		spawns_red.append(Vector3(26, 0.1, 18))

	return {
		"spawns_blue": spawns_blue,
		"spawns_red": spawns_red,
		"name": str(map_data.get("name", "Depot Yard")),
	}


static func _add_box(root: Node3D, position: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(NavSetup.NAV_SOURCE_GROUP)
	body.position = position
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color)
	body.add_child(mesh_instance)
	root.add_child(body)
	return body


static func _add_flat(root: Node3D, position: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.position = position
	var material := _material(color)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_instance.material_override = material
	root.add_child(mesh_instance)
	return mesh_instance


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	material.metallic = 0.0
	return material


static func _to_vec3(entry: Variant) -> Vector3:
	if entry is Array and entry.size() >= 3:
		return Vector3(float(entry[0]), float(entry[1]), float(entry[2]))
	return Vector3.ZERO
