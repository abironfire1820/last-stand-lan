class_name LagComp
extends RefCounted
## Short hitbox history for lag-compensated hit validation (blueprint 8.4).
## The host records every damageable body each physics tick (30 Hz) and resolves
## a shooter's ray against the positions the shooter actually saw, up to 200 ms
## in the past.

const MAX_TICKS := 16
const CHEST_RATIO := 0.55
const CHEST_RADIUS := 0.42
const HEAD_RADIUS := 0.24

var _history: Dictionary = {}
var _current_tick := 0


func record_tick(tick: int, entries: Array) -> void:
	_current_tick = tick
	for entry in entries:
		var id := int(entry.get("id", 0))
		var list: Array = _history.get(id, [])
		list.append({
			"tick": tick,
			"pos": entry.get("pos", Vector3.ZERO),
			"height": float(entry.get("height", 1.8)),
			"radius": float(entry.get("radius", 0.4)),
		})
		while list.size() > MAX_TICKS:
			list.pop_front()
		_history[id] = list


func clear() -> void:
	_history.clear()
	_current_tick = 0


func tick() -> int:
	return _current_tick


func tracked() -> int:
	return _history.size()


## Ray against rewound chest/head spheres. Returns {hit, id, point, zone, distance}.
func raycast(origin: Vector3, direction: Vector3, max_distance: float,
		rewind_ticks: int) -> Dictionary:
	var target_tick := _current_tick - maxi(rewind_ticks, 0)
	var best_distance := max_distance
	var best: Dictionary = {}
	for id in _history.keys():
		var sample := _sample_at(id, target_tick)
		if sample.is_empty():
			continue
		var base: Vector3 = sample["pos"]
		var height: float = sample["height"]
		var radius: float = sample["radius"]
		var chest := base + Vector3.UP * height * CHEST_RATIO
		var chest_hit := _ray_sphere(origin, direction, chest, maxf(radius, CHEST_RADIUS))
		if chest_hit >= 0.0 and chest_hit < best_distance:
			best_distance = chest_hit
			best = {"hit": true, "id": id, "point": origin + direction * chest_hit,
				"zone": "body", "distance": chest_hit}
		var head := base + Vector3.UP * (height - HEAD_RADIUS)
		var head_hit := _ray_sphere(origin, direction, head, HEAD_RADIUS)
		if head_hit >= 0.0 and head_hit < best_distance:
			best_distance = head_hit
			best = {"hit": true, "id": id, "point": origin + direction * head_hit,
				"zone": "head", "distance": head_hit}
	if best.is_empty():
		return {"hit": false}
	return best


func _sample_at(id: int, target_tick: int) -> Dictionary:
	var list: Array = _history.get(id, [])
	if list.is_empty():
		return {}
	for i in range(list.size() - 1, -1, -1):
		if int(list[i]["tick"]) <= target_tick:
			return list[i]
	return list[0]


## Returns the hit distance along the unit ray, or -1.
static func _ray_sphere(origin: Vector3, direction: Vector3, center: Vector3, radius: float) -> float:
	var to_center := center - origin
	var projected := to_center.dot(direction)
	if projected < 0.0:
		return -1.0
	var closest := origin + direction * projected
	var distance_sq := closest.distance_squared_to(center)
	var radius_sq := radius * radius
	if distance_sq > radius_sq:
		return -1.0
	return projected - sqrt(maxf(radius_sq - distance_sq, 0.0))
