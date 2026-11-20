class_name Bot
extends CharacterBody3D
## Medium-difficulty bot (M3). Data-driven from Data/bots_medium.json.
## FSM: HUNT (patrol / seek a sound) -> ENGAGE (close in and fire) ->
## STRAFE (lateral fire while holding range) -> COVER (break line of sight when
## hurt) -> RELOAD -> RETREAT (low health) -> DEAD (match respawns it).
## Uses NavigationAgent3D when the arena navmesh baked, direct steering otherwise.
## Runs on the host only; networked clients render replicated bots.

signal died(victim: Node, attacker: Node)
signal respawn_requested(bot: Node)
signal fired_shot
signal grenade_requested(grenade_data: GrenadeData, origin: Vector3, direction: Vector3, fuse_s: float)

const MAX_HEALTH := 100.0
const STAND_HEIGHT := 1.8
const EYE_HEIGHT := 1.45
const BASE_SPEED := 4.2
const RESPAWN_DELAY := 3.0
const SPAWN_PROTECTION := 1.5
const STUCK_RADIUS := 0.25
const STUCK_SECONDS := 2.0

enum State { HUNT, ENGAGE, STRAFE, COVER, RELOAD, RETREAT, DEAD }

var team := 1
var display_name := "Bot"
var health := MAX_HEALTH
var alive := true
var kills := 0
var deaths := 0
var damage_dealt := 0.0
var state := State.HUNT
var spawn_protection := 0.0
var patrol_points: Array = []
var config: Dictionary = {}
var sprinting := false
var grenades := 0
## Exponential moving average of the AI think cost, for the capacity system.
var ai_cost_ms := 0.0

var _nav: NavigationAgent3D
var _weapon: WeaponRuntime
var _grenade: GrenadeData
var _visual: Node3D
var _collision: CollisionShape3D
var _target: Node3D = null
var _last_seen := Vector3.ZERO
var _has_last_seen := false
var _heard_recently := false
var _goal := Vector3.ZERO
var _has_goal := false
var _cover_point := Vector3.ZERO
var _has_cover := false
var _cover_left := 0.0
var _think_left := 0.0
var _reaction_left := 0.0
var _burst_left := 0
var _burst_pause := 0.0
var _yaw := 0.0
var _patrol_index := 0
var _respawn_left := 0.0
var _respawn_sent := false
var _stuck_time := 0.0
var _last_progress := Vector3.ZERO
var _strafe_sign := 1.0
var _strafe_left := 0.0
var _grenade_cd := 0.0
var _gravity := 14.0


func _ready() -> void:
	add_to_group("damageable")
	add_to_group("bot")
	config = DataStore.bots_medium()
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 14.0))
	_build_body()
	_build_weapon()
	_build_navigation_agent()
	_refill_grenades()
	_build_visual()
	BlobShadow.attach(self, 0.38)


func setup(team_id: int, name_text: String, overrides: Dictionary = {}) -> void:
	team = team_id
	display_name = name_text
	if not overrides.is_empty():
		config = BotConfig.merge(config, overrides)
	_build_visual()


# --- building ---------------------------------------------------------------

func _build_body() -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = STAND_HEIGHT
	_collision = CollisionShape3D.new()
	_collision.shape = capsule
	_collision.position = Vector3(0, STAND_HEIGHT * 0.5, 0)
	add_child(_collision)
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.3


func _build_weapon() -> void:
	var weapon_id := str(config.get("weapon", "ar2"))
	var data := DataStore.get_weapon(weapon_id)
	if data == null:
		data = DataStore.get_weapon("ar1")
	if data != null:
		_weapon = WeaponRuntime.new(data)


func _build_navigation_agent() -> void:
	_nav = NavigationAgent3D.new()
	_nav.radius = 0.45
	_nav.height = 1.7
	_nav.path_desired_distance = 0.8
	_nav.target_desired_distance = 1.2
	_nav.avoidance_enabled = false
	add_child(_nav)


func _build_visual() -> void:
	if _visual != null:
		_visual.queue_free()
	var outfit := {
		"primary": "#7a3b36" if team == Game.TEAM_RED else "#35506b",
		"secondary": "#4d2622" if team == Game.TEAM_RED else "#243648",
		"hat": "#2f1a17" if team == Game.TEAM_RED else "#1c2a38",
	}
	_visual = CharacterVisual.build(outfit, Color("#dcae86"), Game.team_color(team))
	add_child(_visual)
	_visual.add_child(CharacterVisual.name_tag(display_name, Game.team_color(team).lightened(0.2)))


func _refill_grenades() -> void:
	_grenade = DataStore.get_grenade("frag")
	grenades = int(config.get("grenades_per_life", 1)) if _grenade != null else 0


func get_ai_cost_ms() -> float:
	return ai_cost_ms


func weapon_id() -> String:
	return _weapon.data.id if _weapon != null else ""


# --- simulation -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not alive:
		_respawn_left -= delta
		if _respawn_left <= 0.0 and not _respawn_sent:
			_respawn_sent = true
			respawn_requested.emit(self)
		return

	spawn_protection = maxf(0.0, spawn_protection - delta)
	_reaction_left = maxf(0.0, _reaction_left - delta)
	_grenade_cd = maxf(0.0, _grenade_cd - delta)
	_strafe_left = maxf(0.0, _strafe_left - delta)
	_cover_left = maxf(0.0, _cover_left - delta)
	if _weapon != null:
		_weapon.advance(delta)
	if _burst_pause > 0.0:
		_burst_pause = maxf(0.0, _burst_pause - delta)

	var tick := 1.0 / maxf(float(config.get("ai_tick_hz", 10.0)), 1.0)
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = tick
		var started := Time.get_ticks_usec()
		_think(tick)
		var cost := float(Time.get_ticks_usec() - started) / 1000.0
		ai_cost_ms = cost if ai_cost_ms <= 0.0 else lerpf(ai_cost_ms, cost, 0.2)

	_update_shooting(delta)
	_update_movement(delta)


func _think(tick: float) -> void:
	var enemy := _find_visible_enemy()
	if enemy != null:
		if _target != enemy:
			_reaction_left = float(config.get("reaction_time_s", 0.45))
		_target = enemy
		_last_seen = enemy.global_position
		_has_last_seen = true
		_heard_recently = false
	else:
		_target = null
		_hear_footsteps()

	var health_ratio := health / MAX_HEALTH
	if _target != null:
		var distance := global_position.distance_to(_target.global_position)
		var retreat_at := float(config.get("retreat_hp_threshold", 0.25))
		var cover_at := float(config.get("cover_hp_threshold", 0.5))
		if _weapon != null and _weapon.mag <= 0 and _weapon.reserve > 0:
			state = State.RELOAD
			_goal = _cover_from(_target.global_position)
			_has_goal = true
		elif health_ratio <= retreat_at:
			state = State.RETREAT
			sprinting = true
			_goal = _cover_from(_target.global_position)
			_has_goal = true
		elif health_ratio <= cover_at and distance < 32.0:
			state = State.COVER
			if not _has_cover or _cover_left <= 0.0:
				_cover_point = _find_cover_point(_target.global_position)
				_has_cover = true
				_cover_left = 2.0
			_goal = _cover_point
			_has_goal = true
		elif distance > 24.0:
			state = State.ENGAGE
			_goal = _target.global_position
			_has_goal = true
		else:
			state = State.STRAFE
			_goal = _target.global_position
			_has_goal = true
			if _strafe_left <= 0.0:
				_strafe_left = randf_range(0.8, 1.6)
				_strafe_sign = 1.0 if randf() < 0.5 else -1.0
		if state != State.RETREAT and state != State.COVER:
			sprinting = false
		_maybe_throw_grenade()
	elif _has_last_seen and _heard_recently:
		state = State.HUNT
		_goal = _last_seen
		_has_goal = true
	elif _has_last_seen:
		state = State.HUNT
		_goal = _last_seen
		_has_goal = true
		if global_position.distance_to(_goal) < 2.5:
			_has_last_seen = false
	else:
		state = State.HUNT
		sprinting = false
		if not _has_goal or global_position.distance_to(_goal) < 2.0:
			_goal = _next_patrol_point()
			_has_goal = true

	_track_progress(tick)
	if _nav != null and _has_goal:
		_nav.target_position = _goal


## A gunshot is audible through walls; it only updates where the bot thinks the
## shooter is, never lets it shoot through geometry.
func hear_noise(world_position: Vector3) -> void:
	if not alive:
		return
	var range_m := float(config.get("hearing_range_shot_m", 50.0))
	if global_position.distance_to(world_position) > range_m:
		return
	if _target == null:
		_last_seen = world_position
		_has_last_seen = true
		_heard_recently = true


func _hear_footsteps() -> void:
	if _target != null:
		return
	var sprint_range := float(config.get("hearing_range_sprint_m", 20.0))
	var walk_range := float(config.get("hearing_range_walk_m", 10.0))
	for node in get_tree().get_nodes_in_group("damageable"):
		if node == self or not is_instance_valid(node) or not (node is Node3D):
			continue
		if int(node.get("team")) == team or not bool(node.get("alive")):
			continue
		var distance := global_position.distance_to((node as Node3D).global_position)
		var sprint := bool(node.get("sprinting"))
		if distance <= (sprint_range if sprint else walk_range):
			_last_seen = (node as Node3D).global_position
			_has_last_seen = true
			_heard_recently = true
			return


func _track_progress(tick: float) -> void:
	if state != State.HUNT:
		_stuck_time = 0.0
		_last_progress = global_position
		return
	if global_position.distance_to(_last_progress) < STUCK_RADIUS:
		_stuck_time += tick
	else:
		_stuck_time = 0.0
		_last_progress = global_position
	if _stuck_time > STUCK_SECONDS:
		_stuck_time = 0.0
		_has_last_seen = false
		_goal = _next_patrol_point()


func _next_patrol_point() -> Vector3:
	if patrol_points.is_empty():
		return global_position
	_patrol_index = (_patrol_index + 1) % patrol_points.size()
	return patrol_points[_patrol_index]


func _find_visible_enemy() -> Node3D:
	var best: Node3D = null
	var best_distance := float(config.get("view_range_m", 40.0))
	var eye := global_position + Vector3.UP * EYE_HEIGHT
	var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var space := get_world_3d().direct_space_state
	for node in get_tree().get_nodes_in_group("damageable"):
		if node == self or not is_instance_valid(node) or not (node is Node3D):
			continue
		if int(node.get("team")) == team or not bool(node.get("alive")):
			continue
		var aim_point: Vector3 = (node as Node3D).global_position + Vector3.UP * 0.95
		var to_target := aim_point - eye
		var distance := to_target.length()
		if distance > best_distance:
			continue
		if not BotConfig.is_in_fov(forward, to_target, float(config.get("fov_deg", 110.0))):
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, aim_point, 1))
		if not hit.is_empty():
			continue
		best = node
		best_distance = distance
	return best


# --- cover ------------------------------------------------------------------

## Runs away from the threat, preferring a spot that breaks line of sight.
func _cover_from(threat: Vector3) -> Vector3:
	if not _has_cover or _cover_left <= 0.0:
		_cover_point = _find_cover_point(threat)
		_has_cover = true
		_cover_left = 2.0
	return _cover_point


func _find_cover_point(threat: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var best := global_position
	var best_score := -INF
	var eye_offset := Vector3.UP * EYE_HEIGHT
	for i in 8:
		var angle := TAU * float(i) / 8.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		for distance_value in [4.0, 7.0]:
			var distance := float(distance_value)
			var candidate: Vector3 = global_position + direction * distance
			var eye: Vector3 = candidate + eye_offset
			var blocked := not space.intersect_ray(
				PhysicsRayQueryParameters3D.create(eye, threat + Vector3.UP * 1.0, 1)).is_empty()
			var separation: float = candidate.distance_to(threat)
			var score: float = (14.0 if blocked else 0.0) + separation
			if score > best_score:
				best_score = score
				best = candidate
	return best


# --- grenades ---------------------------------------------------------------

func _maybe_throw_grenade() -> void:
	if _grenade == null or grenades <= 0 or _grenade_cd > 0.0 or _target == null:
		return
	var chance := float(config.get("grenade_chance", 0.04))
	if randf() > chance:
		return
	var chest: Vector3 = _target.global_position + Vector3.UP * 0.95
	var origin := global_position + Vector3.UP * 1.25
	var distance := origin.distance_to(chest)
	var min_range := float(config.get("grenade_min_range_m", 8.0))
	var max_range := float(config.get("grenade_max_range_m", 22.0))
	if distance < min_range or distance > max_range:
		return
	var space := get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, chest, 1)).is_empty():
		return
	grenades -= 1
	_grenade_cd = float(config.get("grenade_cooldown_s", 10.0))
	grenade_requested.emit(_grenade, origin, (chest - origin).normalized(), _grenade.fuse_s)


# --- shooting ---------------------------------------------------------------

func _update_shooting(delta: float) -> void:
	if _weapon == null:
		return
	if _target == null or not is_instance_valid(_target) or not bool(_target.get("alive")):
		_weapon.try_fire(false, false)
		return
	var eye := global_position + Vector3.UP * EYE_HEIGHT
	var aim_distance := eye.distance_to(_target.global_position)
	var ads := aim_distance > 12.0
	_face(eye, _target.global_position + Vector3.UP * 1.0, delta)
	if _reaction_left > 0.0 or aim_distance > _weapon.data.range_m:
		_weapon.try_fire(false, ads)
		return
	if state == State.RETREAT or state == State.RELOAD:
		_weapon.try_fire(false, ads)
		return
	if _burst_pause > 0.0:
		_weapon.try_fire(false, ads)
		return
	if _burst_left <= 0:
		_burst_left = randi_range(int(config.get("fire_burst_min", 3)),
			maxi(int(config.get("fire_burst_max", 6)), 1))
		_weapon.try_fire(false, ads)
		return
	var result := _weapon.try_fire(true, ads)
	if not bool(result["fired"]):
		return
	_burst_left -= 1
	_fire_at(eye, _target.global_position + Vector3.UP * _aim_height(), aim_distance, ads)
	if _burst_left <= 0:
		_burst_pause = randf_range(float(config.get("burst_pause_min_s", 0.3)),
			float(config.get("burst_pause_max_s", 0.7)))
	if _weapon.mag <= 0:
		_weapon.start_reload()


func _aim_height() -> float:
	var chance := float(config.get("headshot_chance", 0.1))
	return 1.45 if randf() < chance else 0.95


func _face(from: Vector3, point: Vector3, delta: float) -> void:
	var to := point - from
	if Vector2(to.x, to.z).length() < 0.01:
		return
	var desired := atan2(-to.x, -to.z)
	var turn := deg_to_rad(float(config.get("aim_turn_deg_per_s", 120.0))) * delta
	_yaw = rotate_toward(_yaw, desired, turn)
	if _visual != null:
		_visual.rotation.y = _yaw


func _fire_at(eye: Vector3, point: Vector3, distance: float, ads: bool) -> void:
	var direction := (point - eye).normalized()
	var accuracy := float(config.get("accuracy_ads" if ads else "accuracy_hip", 0.4))
	var spread := BotConfig.aim_spread_deg(distance,
		float(config.get("error_over_distance", 0.012)), accuracy,
		float(config.get("max_spread_deg", 6.0)))
	direction = _apply_spread(direction, spread)
	var to := eye + direction * _weapon.data.range_m
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(eye, to, 1 | 2, [get_rid()]))
	if hit.is_empty():
		return
	var body: Object = hit.get("collider")
	if body == self or not body.has_method("apply_damage") or not body.has_method("hit_zone_at"):
		return
	var zone := str(body.hit_zone_at(hit["position"]))
	var resolved := DamageModel.resolve(_weapon.data, zone, eye.distance_to(hit["position"]))
	if body.apply_damage(int(resolved["damage"]), team, self, zone, _weapon.data.id):
		damage_dealt += float(resolved["damage"])
		fired_shot.emit()
		if not bool(body.get("alive")):
			kills += 1


func _apply_spread(direction: Vector3, spread_deg: float) -> Vector3:
	if spread_deg <= 0.01:
		return direction
	var radians := deg_to_rad(spread_deg)
	var reference := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var right := direction.cross(reference).normalized()
	var up := right.cross(direction).normalized()
	var offset := right * randf_range(-radians, radians) + up * randf_range(-radians, radians)
	return (direction + offset).normalized()


# --- movement ---------------------------------------------------------------

func _update_movement(delta: float) -> void:
	var speed := BASE_SPEED * float(config.get("move_speed_mult", 0.95))
	var desired := Vector3.ZERO
	match state:
		State.RETREAT:
			desired = _flat_toward(_goal)
			speed *= 1.15
		State.COVER:
			desired = _flat_toward(_goal)
		State.RELOAD:
			if _target != null:
				desired = (global_position - _target.global_position)
				desired.y = 0.0
				desired = desired.normalized()
			speed *= 0.6
		State.STRAFE:
			if _target != null:
				var to_target := _target.global_position - global_position
				to_target.y = 0.0
				var lateral := Vector3(-to_target.z, 0.0, to_target.x).normalized() * _strafe_sign
				var approach := 0.0
				if to_target.length() > 18.0:
					approach = 0.5
				elif to_target.length() < 7.0:
					approach = -0.6
				desired = (lateral + to_target.normalized() * approach).normalized()
			else:
				desired = _path_direction()
		State.ENGAGE:
			if _target != null and global_position.distance_to(_target.global_position) < 12.0:
				desired = Vector3.ZERO
			else:
				desired = _path_direction()
		_:
			desired = _path_direction()

	if desired.length() > 0.05 and _target == null:
		_face_toward_motion(desired, delta)

	desired.y = 0.0
	if desired.length() > 1.0:
		desired = desired.normalized()
	var target_velocity := desired * speed
	velocity.x = move_toward(velocity.x, target_velocity.x, 14.0 * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, 14.0 * delta)
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()


func _flat_toward(goal: Vector3) -> Vector3:
	var step := goal - global_position
	step.y = 0.0
	if step.length() < 0.6:
		return Vector3.ZERO
	return step.normalized()


func _face_toward_motion(direction: Vector3, delta: float) -> void:
	var desired := atan2(-direction.x, -direction.z)
	var turn := deg_to_rad(float(config.get("aim_turn_deg_per_s", 120.0))) * delta * 1.6
	_yaw = rotate_toward(_yaw, desired, turn)
	if _visual != null:
		_visual.rotation.y = _yaw


func _path_direction() -> Vector3:
	if not _has_goal:
		return Vector3.ZERO
	if _nav != null:
		var path := _nav.get_current_navigation_path()
		if path.size() > 1:
			var next: Vector3 = path[1]
			var step := next - global_position
			step.y = 0.0
			if step.length() > 0.2:
				return step.normalized()
	return _direct_direction(_goal)


func _direct_direction(goal: Vector3) -> Vector3:
	var to_goal := goal - global_position
	to_goal.y = 0.0
	if to_goal.length() < 0.6:
		return Vector3.ZERO
	var direction := to_goal.normalized()
	var space := get_world_3d().direct_space_state
	var probe_from := global_position + Vector3.UP * 0.9
	for angle in [0.0, 35.0, -35.0, 70.0, -70.0]:
		var probe := direction.rotated(Vector3.UP, deg_to_rad(angle))
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(probe_from, probe_from + probe * 1.4, 1))
		if hit.is_empty():
			return probe
	return -direction


# --- damage API -------------------------------------------------------------

func hit_zone_at(world_point: Vector3) -> String:
	return DamageModel.zone_for_local_y(to_local(world_point).y)


func apply_damage(amount: int, from_team: int, attacker: Node, _zone: String = "body",
		_weapon_id: String = "") -> bool:
	if not alive or spawn_protection > 0.0:
		return false
	if from_team == team and not bool(Game.match_config.get("friendly_fire", false)):
		return false
	health -= float(amount)
	if attacker is Node3D and _target == null:
		# Being shot tells the bot roughly where the shooter is, not where it is now.
		_last_seen = (attacker as Node3D).global_position
		_has_last_seen = true
		_heard_recently = true
	if health <= 0.0:
		_die(attacker)
	return true


func apply_self_damage(amount: int, attacker: Node = null) -> bool:
	if not alive or spawn_protection > 0.0 or amount <= 0:
		return false
	health -= float(amount)
	if health <= 0.0:
		_die(attacker)
	return true


func apply_knockback(impulse: Vector3) -> void:
	if not alive:
		return
	velocity.x += impulse.x
	velocity.z += impulse.z


func _die(attacker: Node) -> void:
	if not alive:
		return
	alive = false
	health = 0.0
	deaths += 1
	state = State.DEAD
	velocity = Vector3.ZERO
	sprinting = false
	_target = null
	_has_last_seen = false
	_has_goal = false
	_has_cover = false
	_burst_left = 0
	_burst_pause = 0.0
	_respawn_left = RESPAWN_DELAY
	_respawn_sent = false
	if _visual != null:
		_visual.visible = false
	_collision.set_deferred("disabled", true)
	died.emit(self, attacker)


func respawn_at(spawn_position: Vector3, look_yaw: float = 0.0) -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	health = MAX_HEALTH
	alive = true
	spawn_protection = SPAWN_PROTECTION
	state = State.HUNT
	_yaw = look_yaw
	_target = null
	_has_last_seen = false
	_heard_recently = false
	_has_goal = false
	_has_cover = false
	_respawn_sent = false
	_stuck_time = 0.0
	_last_progress = spawn_position
	_burst_left = 0
	_burst_pause = 0.0
	_grenade_cd = float(config.get("grenade_cooldown_s", 10.0))
	sprinting = false
	if _weapon != null:
		_weapon.refill()
	_refill_grenades()
	if _visual != null:
		_visual.visible = true
		_visual.rotation.y = _yaw
	_collision.set_deferred("disabled", false)
