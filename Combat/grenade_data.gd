class_name GrenadeData
extends Resource
## Data-driven grenade definition, loaded from res://Data/grenades.json.
## Pure logic so blast mathematics and the throw arc can be unit tested headless.

var id := "frag"
var display_name := "Frag"
var damage := 100.0
var radius_m := 6.0
var inner_radius_m := 1.5
## Total fuse time, counted from the moment cooking starts (so holding longer
## means a shorter air time, and cooking past the end explodes in hand).
var fuse_s := 3.5
var throw_speed := 13.0
var throw_lift := 0.18
var max_carry := 2
var self_damage_mult := 0.5
var knockback_impulse := 3.5
var trajectory_step_s := 0.05
var trajectory_points := 36


static func from_dict(d: Dictionary) -> GrenadeData:
	var g := GrenadeData.new()
	g.id = str(d.get("id", g.id))
	g.display_name = str(d.get("display_name", g.id))
	g.damage = float(d.get("damage", g.damage))
	g.radius_m = float(d.get("radius_m", g.radius_m))
	g.inner_radius_m = float(d.get("inner_radius_m", g.inner_radius_m))
	g.fuse_s = maxf(float(d.get("fuse_s", g.fuse_s)), 0.1)
	g.throw_speed = float(d.get("throw_speed", g.throw_speed))
	g.throw_lift = float(d.get("throw_lift", g.throw_lift))
	g.max_carry = int(d.get("max_carry", g.max_carry))
	g.self_damage_mult = clampf(float(d.get("self_damage_mult", g.self_damage_mult)), 0.0, 1.0)
	g.knockback_impulse = maxf(float(d.get("knockback_impulse", g.knockback_impulse)), 0.0)
	g.trajectory_step_s = clampf(float(d.get("trajectory_step_s", g.trajectory_step_s)), 0.01, 0.2)
	g.trajectory_points = clampi(int(d.get("trajectory_points", g.trajectory_points)), 4, 120)
	return g


## Full damage inside the inner radius, linear falloff to zero at the outer radius.
func damage_at(distance: float) -> int:
	if distance <= inner_radius_m:
		return int(round(damage))
	if distance >= radius_m:
		return 0
	var span := maxf(radius_m - inner_radius_m, 0.001)
	var falloff := 1.0 - clampf((distance - inner_radius_m) / span, 0.0, 1.0)
	return int(round(damage * falloff))


## Launch velocity for an aim direction; a small upward lift makes the arc readable.
func throw_velocity(aim: Vector3) -> Vector3:
	var direction := aim
	if direction.length() < 0.001:
		direction = Vector3.FORWARD
	return (direction.normalized() + Vector3.UP * throw_lift).normalized() * throw_speed


## Fuse remaining when the grenade leaves the hand after `cook_elapsed` seconds.
## Zero means it detonates in hand at release.
func fuse_after_cook(cook_elapsed: float) -> float:
	return maxf(fuse_s - maxf(cook_elapsed, 0.0), 0.0)


## Sampled ballistic arc (no collision). Deterministic so the preview and the
## real throw follow the same curve.
func trajectory(origin: Vector3, velocity: Vector3, gravity: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.append(origin)
	var position := origin
	var vel := velocity
	var step := trajectory_step_s
	for i in range(1, trajectory_points):
		position += vel * step
		vel.y -= gravity * step
		points.append(position)
	return points
