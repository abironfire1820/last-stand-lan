class_name BotConfig
extends RefCounted
## Pure helpers for medium bot tuning (Data/bots_medium.json).
## Kept node-free so the maths can be unit tested headless.

## Spread cone in degrees: grows with distance, shrinks with accuracy, capped
## by the difficulty's max_spread_deg so long shots stay plausible.
static func aim_spread_deg(distance: float, error_over_distance: float, accuracy: float,
		max_spread_deg: float) -> float:
	var raw := rad_to_deg(maxf(distance, 0.0) * error_over_distance)
	raw *= 1.0 - clampf(accuracy, 0.0, 1.0)
	raw *= 2.0
	return clampf(raw, 0.4, maxf(max_spread_deg, 0.4))


## Half-angle FOV test flattened to the horizontal plane.
static func is_in_fov(forward: Vector3, to_target: Vector3, fov_deg: float) -> bool:
	var flat_forward := Vector3(forward.x, 0.0, forward.z)
	var flat_target := Vector3(to_target.x, 0.0, to_target.z)
	if flat_forward.length() < 0.001 or flat_target.length() < 0.001:
		return true
	var angle := rad_to_deg(flat_forward.angle_to(flat_target))
	return angle <= clampf(fov_deg, 10.0, 360.0) * 0.5


static func merge(base: Dictionary, overrides: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	for key in overrides.keys():
		out[key] = overrides[key]
	return out
