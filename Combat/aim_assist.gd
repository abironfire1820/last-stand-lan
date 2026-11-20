class_name AimAssist
extends RefCounted
## Touch aim assist maths (blueprint 5.1). Pure so it can be unit tested.
## Callers must pass only enemies they have line of sight to; this class never
## invents information (no target through a wall or on the same team).

## Sensitivity multiplier while a valid target is near the crosshair.
static func look_scale(has_target: bool, ads: bool, cfg: Dictionary, strength: float) -> float:
	if not has_target or strength <= 0.0:
		return 1.0
	var base := float(cfg.get("ads_slowdown", 0.55)) if ads else float(cfg.get("slowdown", 0.7))
	var applied := lerpf(1.0, clampf(base, 0.1, 1.0), clampf(strength, 0.0, 1.0))
	return clampf(applied, 0.1, 1.0)


## Maximum rotation toward the target per shot, scaled by the strength slider.
static func snap_deg(cfg: Dictionary, strength: float) -> float:
	return maxf(float(cfg.get("snap_deg_per_shot", 1.2)), 0.0) * clampf(strength, 0.0, 1.0)


## Picks the closest-to-crosshair acceptable candidate.
## Candidate: {node, point, angle_deg, distance, los}
static func pick_target(candidates: Array, cfg: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var max_angle := float(cfg.get("max_angle_deg", 6.0))
	var max_distance := float(cfg.get("radius_m", 22.0))
	var min_distance := float(cfg.get("min_distance_m", 1.5))
	for candidate in candidates:
		if typeof(candidate) != TYPE_DICTIONARY:
			continue
		if not bool(candidate.get("los", true)):
			continue
		var distance := float(candidate.get("distance", 1e9))
		if distance > max_distance or distance < min_distance:
			continue
		var angle := float(candidate.get("angle_deg", 999.0))
		if angle > max_angle:
			continue
		if best.is_empty() or angle < float(best.get("angle_deg", 999.0)):
			best = candidate.duplicate()
	if best.is_empty():
		return {"found": false}
	best["found"] = true
	return best


## Angle between two unit directions in degrees.
static func angle_deg_between(a: Vector3, b: Vector3) -> float:
	if a.length() < 0.001 or b.length() < 0.001:
		return 0.0
	return rad_to_deg(a.normalized().angle_to(b.normalized()))


## Steps `current` toward `desired` by at most `max_deg`.
static func step_toward(current: Vector3, desired: Vector3, max_deg: float) -> Vector3:
	if current.length() < 0.001 or desired.length() < 0.001:
		return desired
	var c := current.normalized()
	var d := desired.normalized()
	var angle := rad_to_deg(c.angle_to(d))
	if angle <= max_deg:
		return d
	if angle < 0.0001:
		return d
	return c.slerp(d, max_deg / angle).normalized()
