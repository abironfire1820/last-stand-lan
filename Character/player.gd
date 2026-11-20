class_name Player
extends CharacterBody3D
## Local player: movement, stance, health, weapons and hitscan shooting (M1).

signal died(victim: Player, attacker: Node)
signal respawned
signal health_changed(current: float, maximum: float)
signal weapon_changed(slot_index: int, weapon_name: String, ammo_text: String, reloading: bool)
signal hit_confirmed(zone: String, damage: int)
signal damaged_by(attacker: Node, amount: int, from_direction: Vector3)
signal spawned_shot
signal grenade_thrown(grenade_data: GrenadeData, origin: Vector3, direction: Vector3, fuse_s: float)
signal grenade_cooked_off(grenade_data: GrenadeData, origin: Vector3, direction: Vector3)
signal grenades_changed(current: int)

const WALK_SPEED := 4.2
const SPRINT_SPEED := 6.3
const CROUCH_SPEED := 2.0
const ADS_SPEED_MULT := 0.55
const ACCELERATION := 18.0
const JUMP_VELOCITY := 5.0
const MAX_HEALTH := 100.0
const REGEN_DELAY := 5.0
const REGEN_PER_SEC := 12.0
const SPAWN_PROTECTION := 2.0
const STAND_HEIGHT := 1.7
const CROUCH_HEIGHT := 1.05
const STAND_EYE := 1.5
const CROUCH_EYE := 1.02

@export var team: int = 0
@export var is_local: bool = false

var health := MAX_HEALTH
var display_name := "Player"
var alive := true
var spawn_protection := 0.0
var kills := 0
var deaths := 0
var damage_dealt := 0.0

var move_input := Vector2.ZERO   # x = strafe right, y = forward
var look_delta := Vector2.ZERO
var sprinting := false
var crouched := false
var ads := false
var fire_held := false
var jump_requested := false

var slots: Array[WeaponRuntime] = []
var slot_index := 0
var grenade: GrenadeData = null
var grenades := 0
var cooking := false
var cook_elapsed := 0.0
var appearance: Dictionary = {}
## Client-side input capture for the host (M6).
var network_capture := false
var net_actions: Array[String] = []
## Optional lag-compensated hit resolver supplied by the host controller.
var hit_resolver: Callable = Callable()
## Set on a network client: the local body still predicts movement, but the
## host owns damage, so shots are not resolved here.
var shots_authoritative := true

var _since_damage := 99.0
var _assist_target: Node3D = null
var _assist_point := Vector3.ZERO
var _assist_cache := 0.0
var _assist_has_target := false
var _capsule: CapsuleShape3D
var _visual: Node3D
var _shadow: BlobShadow = null
var _step_left := 0.0
var _gravity := 14.0

@onready var collision: CollisionShape3D = $Collision
@onready var camera_rig: PlayerCamera = $CameraRig


func _ready() -> void:
	add_to_group("damageable")
	add_to_group("player")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 14.0))
	_build_collision()
	_build_visual()
	_shadow = BlobShadow.attach(self, 0.42)
	_load_loadout()
	camera_rig.set_owner_body(get_rid())
	camera_rig.set_crouched(false)
	camera_rig.visible = is_local
	camera_rig.camera.current = is_local
	if is_local:
		camera_rig.set_perspective(str(SettingsStore.get_value("display", "perspective", "tpp")))
		emit_weapon_changed()
		health_changed.emit(health, MAX_HEALTH)


func setup(team_id: int, local: bool, name_text: String, new_appearance: Dictionary) -> void:
	team = team_id
	is_local = local
	display_name = name_text
	appearance = new_appearance.duplicate(true) if typeof(new_appearance) == TYPE_DICTIONARY else {}
	if _visual != null:
		_visual.queue_free()
		_visual = null
	_build_visual(name_text, appearance)


## Used when the host assigns a different team after the welcome message.
func set_team(new_team: int) -> void:
	if team == new_team:
		return
	team = new_team
	if _visual != null:
		_visual.queue_free()
		_visual = null
	_build_visual(display_name, appearance)


func _build_collision() -> void:
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.35
	_capsule.height = STAND_HEIGHT
	collision.shape = _capsule
	collision.position = Vector3(0, STAND_HEIGHT * 0.5, 0)
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.3


func _build_visual(name_text: String = "", appearance: Dictionary = {}) -> void:
	if _visual != null:
		_visual.queue_free()
	var outfit := DataStore.get_outfit(str(appearance.get("outfitId", ProfileStore.profile.get("appearance", {}).get("outfitId", "of_01"))))
	if outfit.is_empty():
		outfit = {"primary": "#5b6472", "secondary": "#3b434f", "hat": "#2b3139"}
	var skin := Color(str(appearance.get("skinColor", ProfileStore.profile.get("appearance", {}).get("skinColor", "#d9a273"))))
	_visual = CharacterVisual.build(outfit, skin, Game.team_color(team))
	add_child(_visual)
	if name_text != "":
		_visual.add_child(CharacterVisual.name_tag(name_text, Game.team_color(team)))


func _load_loadout() -> void:
	slots.clear()
	var loadout := DataStore.get_loadout(str(Game.default_loadout_id()))
	var primary := DataStore.get_weapon(str(loadout.get("primary", "ar1")))
	var sidearm := DataStore.get_weapon(str(loadout.get("sidearm", "pistol")))
	if primary != null:
		slots.append(WeaponRuntime.new(primary))
	if sidearm != null:
		slots.append(WeaponRuntime.new(sidearm))
	slot_index = 0
	ads = false
	grenade = DataStore.get_grenade("frag")
	_refill_grenades()


func _refill_grenades() -> void:
	grenades = grenade.max_carry if grenade != null else 0
	grenades_changed.emit(grenades)


func current_weapon() -> WeaponRuntime:
	if slots.is_empty():
		return null
	return slots[clampi(slot_index, 0, slots.size() - 1)]


# --- input API (called by TouchControls / desktop fallback) -----------------

func set_move_input(axis: Vector2) -> void:
	move_input = axis.limit_length(1.0)


func add_look(delta_px: Vector2) -> void:
	look_delta += delta_px


func set_sprint(enabled: bool) -> void:
	if ads:  # no sprint while aiming down sights
		enabled = false
	sprinting = enabled


func toggle_sprint() -> void:
	set_sprint(not sprinting)


func set_crouched(enabled: bool) -> void:
	if not alive:
		return
	crouched = enabled
	_capsule.height = CROUCH_HEIGHT if crouched else STAND_HEIGHT
	collision.position = Vector3(0, _capsule.height * 0.5, 0)
	camera_rig.set_crouched(crouched)


func toggle_crouch() -> void:
	set_crouched(not crouched)


func request_jump() -> void:
	jump_requested = true
	_capture_net_action("jump")


func set_ads(enabled: bool) -> void:
	ads = enabled
	if ads:
		sprinting = false
	var weapon := current_weapon()
	camera_rig.set_ads(ads, weapon.data.ads_zoom if weapon != null else 1.3)


func toggle_ads() -> void:
	set_ads(not ads)


func set_fire(held: bool) -> void:
	fire_held = held


## Hold-to-cook: the fuse runs from the moment the cook starts. Releasing sends
## the grenade with whatever fuse is left; holding too long detonates in hand.
func begin_grenade_cook() -> bool:
	if not alive or grenade == null or grenades <= 0 or cooking:
		return false
	cooking = true
	cook_elapsed = 0.0
	_capture_net_action("cook")
	return true


func release_grenade() -> bool:
	if not cooking:
		return false
	cooking = false
	if not alive or grenade == null or grenades <= 0:
		cook_elapsed = 0.0
		return false
	grenades -= 1
	var fuse_left := grenade.fuse_after_cook(cook_elapsed)
	cook_elapsed = 0.0
	grenade_thrown.emit(grenade, _muzzle_position(), camera_rig.aim_direction(), fuse_left)
	grenades_changed.emit(grenades)
	spawn_protection = 0.0
	_capture_net_action("release")
	return true


## Quick throw with the full fuse (used by the desktop fallback and tests).
func throw_grenade() -> bool:
	if not begin_grenade_cook():
		return false
	return release_grenade()


func cancel_grenade_cook() -> void:
	cooking = false
	cook_elapsed = 0.0


func cook_remaining() -> float:
	if not cooking or grenade == null:
		return 0.0
	return grenade.fuse_after_cook(cook_elapsed)


func _tick_grenade_cook(delta: float) -> void:
	if not cooking:
		return
	if not alive:
		cancel_grenade_cook()
		return
	cook_elapsed += delta
	if grenade != null and cook_elapsed >= grenade.fuse_s:
		cooking = false
		cook_elapsed = 0.0
		if grenades > 0:
			grenades -= 1
			grenades_changed.emit(grenades)
		spawn_protection = 0.0
		grenade_cooked_off.emit(grenade, _muzzle_position(), camera_rig.aim_direction())


func reload() -> void:
	_capture_net_action("reload")
	var weapon := current_weapon()
	if weapon == null:
		return
	if weapon.start_reload():
		emit_weapon_changed()
		Sfx.play_3d("reload", global_position)


func next_weapon() -> void:
	_capture_net_action("swap")
	if slots.size() <= 1:
		return
	slot_index = (slot_index + 1) % slots.size()
	ads = false
	camera_rig.set_ads(false, 1.0)
	emit_weapon_changed()


func toggle_perspective() -> void:
	var mode := camera_rig.toggle_perspective()
	if _visual != null:
		_visual.visible = mode != "fpp"


func emit_weapon_changed() -> void:
	var weapon := current_weapon()
	if weapon == null:
		return
	weapon_changed.emit(slot_index, weapon.data.display_name, weapon.ammo_text(), weapon.reloading)


# --- simulation -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not alive:
		velocity = Vector3.ZERO
		return

	spawn_protection = maxf(0.0, spawn_protection - delta)
	_since_damage += delta
	_regen(delta)
	_tick_grenade_cook(delta)
	_refresh_aim_assist(delta)

	for weapon in slots:
		weapon.advance(delta)

	if look_delta != Vector2.ZERO:
		camera_rig.apply_look(look_delta, _assist_look_scale())
		look_delta = Vector2.ZERO

	_update_shooting()
	_update_ads_state()
	_update_movement(delta)
	_update_footsteps(delta)
	_update_weapon_hud()


func _update_ads_state() -> void:
	if not ads:
		return
	var weapon := current_weapon()
	if weapon != null:
		camera_rig.set_ads(true, weapon.data.ads_zoom)


func _update_movement(delta: float) -> void:
	var speed := WALK_SPEED
	if crouched:
		speed = CROUCH_SPEED
	elif sprinting and move_input.length() > 0.6:
		speed = SPRINT_SPEED
	if ads:
		speed *= ADS_SPEED_MULT

	var direction := Vector3(move_input.x, 0.0, -move_input.y)
	if direction.length() > 1.0:
		direction = direction.normalized()
	direction = direction.rotated(Vector3.UP, camera_rig.rotation.y)
	var target := direction * speed

	velocity.x = move_toward(velocity.x, target.x, ACCELERATION * delta)
	velocity.z = move_toward(velocity.z, target.z, ACCELERATION * delta)

	if is_on_floor():
		if jump_requested and not crouched:
			velocity.y = JUMP_VELOCITY
		else:
			velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	jump_requested = false

	move_and_slide()


func _update_footsteps(delta: float) -> void:
	_step_left -= delta
	if not is_on_floor() or move_input.length() < 0.2 or cooking:
		return
	if _step_left > 0.0:
		return
	_step_left = 0.32 if sprinting else 0.46
	Sfx.play_3d("footstep", global_position, -4.0)


func _update_shooting() -> void:
	var weapon := current_weapon()
	if weapon == null:
		return
	var result := weapon.try_fire(fire_held, ads)
	if bool(result["empty"]):
		Sfx.play_3d("empty", global_position)
		if bool(SettingsStore.get_value("controls", "auto_reload", true)):
			reload()
	if not bool(result["fired"]):
		return
	spawn_protection = 0.0
	_apply_aim_assist_snap()
	camera_rig.add_recoil(result["recoil"])
	var spread: float = float(result["spread_deg"])
	var pellets := int(result["pellets"])
	for i in pellets:
		_fire_pellet(weapon, spread)
	spawned_shot.emit()


func _fire_pellet(weapon: WeaponRuntime, spread_deg: float) -> void:
	if not shots_authoritative:
		return
	var direction := _shoot_direction()
	direction = _apply_spread(direction, spread_deg)
	var from := _muzzle_position()
	var to := from + direction * weapon.data.range_m
	var collider: Object = null
	var hit_position := Vector3.ZERO
	# Host: try the target's rewound hitbox first (lag compensation), then the
	# current physics world so close-range shots are never lost.
	if hit_resolver.is_valid():
		var lag: Dictionary = hit_resolver.call(from, direction, weapon.data.range_m, team)
		if bool(lag.get("hit", false)):
			collider = lag.get("body")
			hit_position = lag.get("point", to)
	if collider == null:
		var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, [get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return
		collider = hit.get("collider")
		hit_position = hit["position"]
	if collider == null or not collider.has_method("apply_damage"):
		return
	if not collider.has_method("hit_zone_at"):
		return
	var zone: String = str(collider.hit_zone_at(hit_position))
	var distance := from.distance_to(hit_position)
	var resolved := DamageModel.resolve(weapon.data, zone, distance)
	if collider.apply_damage(int(resolved["damage"]), team, self, zone, weapon.data.id):
		damage_dealt += float(resolved["damage"])
		hit_confirmed.emit(zone, int(resolved["damage"]))


func _shoot_direction() -> Vector3:
	var aim_point := _aim_point()
	var muzzle := _muzzle_position()
	var direction := (aim_point - muzzle)
	if direction.length() < 0.05:
		return camera_rig.aim_direction()
	return direction.normalized()


func _aim_point() -> Vector3:
	var from := camera_rig.aim_origin()
	var to := from + camera_rig.aim_direction() * 300.0
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return to
	return hit["position"]


func _muzzle_position() -> Vector3:
	var height := 1.1 if crouched else 1.35
	return global_position + Vector3.UP * height


## Ballistic arc used by the cooking preview. Stops at the first world hit and
## follows exactly the same samples as the launch velocity.
func throw_preview_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	if grenade == null or not is_inside_tree():
		return points
	var origin := _muzzle_position()
	var samples := grenade.trajectory(origin, grenade.throw_velocity(camera_rig.aim_direction()), _gravity)
	if samples.is_empty():
		return points
	var space := get_world_3d().direct_space_state
	points.append(samples[0])
	for i in range(1, samples.size()):
		var a := samples[i - 1]
		var b := samples[i]
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1, [get_rid()]))
		if not hit.is_empty():
			points.append(hit["position"])
			return points
		points.append(b)
	return points


# --- aim assist (touch) -----------------------------------------------------

func aim_assist_enabled() -> bool:
	if not bool(SettingsStore.get_value("controls", "aim_assist", true)):
		return false
	return aim_assist_strength() > 0.0


func aim_assist_strength() -> float:
	var cfg := DataStore.aim_assist_config()
	var fallback := float(cfg.get("default_strength", 0.35))
	return clampf(float(SettingsStore.get_value("controls", "aim_assist_strength", fallback)), 0.0, 1.0)


func aim_assist_target() -> Node3D:
	return _assist_target


## Cached (10 Hz) so assist never costs a per-frame scan.
func _refresh_aim_assist(delta: float) -> void:
	_assist_cache -= delta
	if _assist_cache > 0.0:
		return
	_assist_cache = 0.1
	_assist_has_target = false
	_assist_target = null
	if not alive or not aim_assist_enabled() or not is_inside_tree():
		return
	var cfg := DataStore.aim_assist_config()
	var origin := camera_rig.aim_origin()
	var forward := camera_rig.aim_direction()
	var space := get_world_3d().direct_space_state
	var candidates: Array = []
	for node in get_tree().get_nodes_in_group("damageable"):
		if node == self or not is_instance_valid(node) or not (node is Node3D):
			continue
		if not bool(node.get("alive")) or int(node.get("team")) == team:
			continue
		var point: Vector3 = (node as Node3D).global_position + Vector3.UP * 0.95
		var to_target := point - origin
		var distance := to_target.length()
		if distance < 0.1:
			continue
		var angle := AimAssist.angle_deg_between(forward, to_target)
		if angle > float(cfg.get("max_angle_deg", 6.0)):
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, point, 1))
		candidates.append({
			"node": node,
			"point": point,
			"distance": distance,
			"angle_deg": angle,
			"los": hit.is_empty(),
		})
	var picked := AimAssist.pick_target(candidates, cfg)
	if not bool(picked.get("found", false)):
		return
	_assist_target = picked["node"]
	_assist_point = picked["point"]
	_assist_has_target = true


func _assist_look_scale() -> float:
	return AimAssist.look_scale(_assist_has_target, ads, DataStore.aim_assist_config(), aim_assist_strength())


func _apply_aim_assist_snap() -> void:
	if not _assist_has_target or not is_instance_valid(_assist_target):
		return
	if not aim_assist_enabled():
		return
	var origin := camera_rig.aim_origin()
	if not _clear_world_line(origin, _assist_point):
		return
	var cfg := DataStore.aim_assist_config()
	var desired := AimAssist.step_toward(camera_rig.aim_direction(), _assist_point - origin,
		AimAssist.snap_deg(cfg, aim_assist_strength()))
	if desired.length() < 0.001:
		return
	camera_rig.set_aim(atan2(-desired.x, -desired.z), asin(clampf(desired.y, -1.0, 1.0)))


func _clear_world_line(from: Vector3, to: Vector3) -> bool:
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, 1))
	return hit.is_empty()


func _capture_net_action(action: String) -> void:
	if network_capture:
		net_actions.append(action)


func _apply_spread(direction: Vector3, spread_deg: float) -> Vector3:
	if spread_deg <= 0.01:
		return direction
	var radians := deg_to_rad(spread_deg)
	var reference := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var right := direction.cross(reference).normalized()
	var up := right.cross(direction).normalized()
	var offset := right * randf_range(-radians, radians) + up * randf_range(-radians, radians)
	return (direction + offset).normalized()


func _regen(delta: float) -> void:
	if _since_damage < REGEN_DELAY or health >= MAX_HEALTH:
		return
	health = minf(MAX_HEALTH, health + REGEN_PER_SEC * delta)
	health_changed.emit(health, MAX_HEALTH)


func _update_weapon_hud() -> void:
	var weapon := current_weapon()
	if weapon == null:
		return
	weapon_changed.emit(slot_index, weapon.data.display_name, weapon.ammo_text(), weapon.reloading)


# --- damage API -------------------------------------------------------------

func hit_zone_at(world_point: Vector3) -> String:
	var local_point := to_local(world_point)
	return DamageModel.zone_for_local_y(local_point.y)


## Blast self-damage (grenade in hand / own explosion). Ignores the friendly-fire
## rule but still respects spawn protection.
func apply_self_damage(amount: int, attacker: Node = null) -> bool:
	if not alive or spawn_protection > 0.0 or amount <= 0:
		return false
	health -= float(amount)
	_since_damage = 0.0
	health_changed.emit(maxf(health, 0.0), MAX_HEALTH)
	if attacker is Node3D:
		damaged_by.emit(attacker, amount, (attacker.global_position - global_position).normalized())
	if health <= 0.0:
		_die(attacker)
	return true


func apply_knockback(impulse: Vector3) -> void:
	if not alive:
		return
	velocity.x += impulse.x
	velocity.z += impulse.z
	if impulse.y > 0.0:
		velocity.y += impulse.y


func apply_damage(amount: int, from_team: int, attacker: Node, zone: String = "body",
		_weapon_id: String = "") -> bool:
	if not alive or spawn_protection > 0.0:
		return false
	if from_team == team and not bool(Game.match_config.get("friendly_fire", false)):
		return false
	health -= float(amount)
	_since_damage = 0.0
	health_changed.emit(maxf(health, 0.0), MAX_HEALTH)
	if attacker is Node3D:
		damaged_by.emit(attacker, amount, (attacker.global_position - global_position).normalized())
	if health <= 0.0:
		_die(attacker)
	return true


func _die(attacker: Node) -> void:
	if not alive:
		return
	alive = false
	deaths += 1
	health = 0.0
	fire_held = false
	ads = false
	sprinting = false
	cancel_grenade_cook()
	velocity = Vector3.ZERO
	if _visual != null:
		_visual.visible = false
	collision.set_deferred("disabled", true)
	health_changed.emit(0.0, MAX_HEALTH)
	if attacker is Player:
		attacker.kills += 1
	died.emit(self, attacker)


func respawn_at(spawn_position: Vector3, look_yaw: float = 0.0) -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	health = MAX_HEALTH
	alive = true
	spawn_protection = SPAWN_PROTECTION
	_since_damage = 99.0
	crouched = false
	_capsule.height = STAND_HEIGHT
	collision.position = Vector3(0, STAND_HEIGHT * 0.5, 0)
	collision.set_deferred("disabled", false)
	camera_rig.set_crouched(false)
	camera_rig.yaw = look_yaw
	if _visual != null:
		_visual.visible = true
	if is_local:
		camera_rig.visible = true
	for weapon in slots:
		weapon.refill()
	cancel_grenade_cook()
	_refill_grenades()
	ads = false
	health_changed.emit(health, MAX_HEALTH)
	emit_weapon_changed()
	respawned.emit()
