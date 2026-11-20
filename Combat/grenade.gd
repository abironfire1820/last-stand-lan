class_name Grenade
extends RigidBody3D
## Frag grenade projectile (M2). Thrown by a player or bot, bounces on world
## geometry, then applies radial damage through the shared apply_damage() API.
## The fuse arrives from the thrower's cook timer, so a long cook is a short air
## time and overcooking detonates in hand. Host-authoritative by design: only an
## authoritative instance applies damage, clients just render it.

signal exploded(at_position: Vector3, radius: float)

var data: GrenadeData
var thrower: Node = null
var team := 0
## False on network clients: the instance still bounces and shows FX but never
## applies damage (the host owns damage).
var authoritative := true

var _fuse := 0.0
var _detonated := false


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	gravity_scale = 1.0
	continuous_cd = true
	mass = 0.4
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.12
	shape.shape = sphere
	add_child(shape)
	var physics := PhysicsMaterial.new()
	physics.bounce = 0.32
	physics.friction = 0.7
	physics_material_override = physics
	body_entered.connect(_on_body_entered)
	_build_visual()


## `fuse_override` < 0 keeps the full data fuse; 0 detonates immediately.
func setup(grenade_data: GrenadeData, thrower_node: Node, team_id: int,
		launch_velocity: Vector3, fuse_override: float = -1.0) -> void:
	data = grenade_data
	thrower = thrower_node
	team = team_id
	_fuse = data.fuse_s if fuse_override < 0.0 else maxf(fuse_override, 0.0)
	linear_velocity = launch_velocity


func fuse_left() -> float:
	return maxf(_fuse, 0.0)


## Client-side proxy update from an authoritative snapshot.
func sync_state(at_position: Vector3, fuse_seconds: float) -> void:
	global_position = at_position
	_fuse = maxf(fuse_seconds, 0.0)


func _physics_process(delta: float) -> void:
	if _detonated:
		return
	_fuse -= delta
	if _fuse <= 0.0:
		_explode()


func _build_visual() -> void:
	var mesh_instance := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#3d4a35")
	material.roughness = 1.0
	mesh_instance.material_override = material
	add_child(mesh_instance)


func _on_body_entered(_body: Node) -> void:
	if _detonated or linear_velocity.length() < 2.0:
		return
	Sfx.play_3d("grenade_bounce", global_position)


func _explode() -> void:
	if _detonated:
		return
	_detonated = true
	Sfx.play_3d("explosion", global_position)
	linear_velocity = Vector3.ZERO
	if not authoritative:
		exploded.emit(global_position, data.radius_m)
		queue_free()
		return
	var space := get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = data.radius_m
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis(), global_position)
	query.collision_mask = 2
	query.collide_with_bodies = true
	query.exclude = [get_rid()]
	var handled: Array = []
	for hit in space.intersect_shape(query, 32):
		var body: Object = hit.get("collider")
		if body == null or not (body is Node3D) or body in handled:
			continue
		handled.append(body)
		if not body.has_method("hit_zone_at"):
			continue
		var is_self := body == thrower
		if int(body.get("team")) == team and not is_self:
			continue
		var chest: Vector3 = (body as Node3D).global_position + Vector3.UP * 0.95
		var distance := global_position.distance_to(chest)
		var amount := data.damage_at(distance)
		if amount <= 0:
			continue
		if not _clear_line(chest):
			continue
		if is_self:
			_apply_self_damage(body, int(round(float(amount) * data.self_damage_mult)))
		elif body.has_method("apply_damage"):
			body.apply_damage(amount, team, thrower, "body", data.id)
		_apply_knockback(body, chest, distance)
	ExplosionFx.spawn(get_parent(), global_position, data.radius_m)
	exploded.emit(global_position, data.radius_m)
	queue_free()


func _apply_self_damage(body: Object, amount: int) -> void:
	if amount <= 0:
		return
	if body.has_method("apply_self_damage"):
		body.apply_self_damage(amount, thrower)
	elif body.has_method("apply_damage"):
		# Fallback for bodies without a self-damage entry point.
		body.apply_damage(amount, Game.enemy_of(int(body.get("team"))), thrower, "body", data.id)


func _apply_knockback(body: Object, chest: Vector3, distance: float) -> void:
	if data.knockback_impulse <= 0.0 or not body.has_method("apply_knockback"):
		return
	var span := maxf(data.radius_m, 0.001)
	var falloff := clampf(1.0 - distance / span, 0.0, 1.0)
	if falloff <= 0.0:
		return
	var flat := Vector3(chest.x - global_position.x, 0.0, chest.z - global_position.z)
	if flat.length() < 0.05:
		flat = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	body.apply_knockback(flat.normalized() * data.knockback_impulse * falloff)


## Walls block the blast: the explosion only hurts bodies it can see.
func _clear_line(target: Vector3) -> bool:
	var from := global_position + Vector3.UP * 0.2
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, target, 1))
	return hit.is_empty()
