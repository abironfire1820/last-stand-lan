class_name WeaponRuntime
extends RefCounted
## Per-weapon runtime state: ammo, cadence, fire modes, reload and recoil pattern.
## Pure logic (no nodes) so it can be unit tested headless.

var data: WeaponData
var mag: int = 0
var reserve: int = 0
var reloading: bool = false
var trigger_was_held: bool = false

var _cooldown: float = 0.0
var _reload_left: float = 0.0
var _burst_left: int = 0
var _burst_pause: float = 0.0
var _recoil_index: int = 0
var _since_shot: float = 99.0


func _init(weapon: WeaponData) -> void:
	data = weapon
	refill()


func refill() -> void:
	mag = data.mag_size
	reserve = data.mag_size * data.reserve_mags
	reloading = false
	_reload_left = 0.0
	_burst_left = 0
	_burst_pause = 0.0
	_cooldown = 0.0
	_recoil_index = 0
	_since_shot = 99.0
	trigger_was_held = false


func advance(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_burst_pause = maxf(0.0, _burst_pause - delta)
	_since_shot += delta
	if _since_shot > 0.3:
		_recoil_index = 0
	if reloading:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_finish_reload()


func is_busy() -> bool:
	return reloading or _cooldown > 0.0 or _burst_pause > 0.0


func can_fire() -> bool:
	return not reloading and _cooldown <= 0.0 and _burst_pause <= 0.0 and mag > 0


## Attempts to fire. `held` is the trigger state this frame, `ads` the aim state.
## Returns {fired, pellets, spread_deg, recoil, empty} without applying any damage.
func try_fire(held: bool, ads: bool) -> Dictionary:
	var pressed := held and not trigger_was_held
	trigger_was_held = held
	var result := {
		"fired": false,
		"pellets": 0,
		"spread_deg": 0.0,
		"recoil": Vector2.ZERO,
		"empty": false,
	}
	if reloading:
		return result
	if mag <= 0:
		result["empty"] = true
		return result
	if _cooldown > 0.0 or _burst_pause > 0.0:
		return result

	var wants_shot := false
	match data.fire_mode:
		"auto":
			wants_shot = held
		"single":
			wants_shot = pressed
		"burst":
			if pressed:
				_burst_left = data.burst_count
			wants_shot = _burst_left > 0
		_:
			wants_shot = pressed
	if not wants_shot:
		return result

	mag -= 1
	_cooldown = data.seconds_per_shot()
	_since_shot = 0.0
	if data.fire_mode == "burst":
		_burst_left = maxi(0, _burst_left - 1)
		if _burst_left == 0:
			_burst_pause = data.burst_pause
		if _burst_left == 0 and data.burst_pause <= 0.0:
			_cooldown = data.seconds_per_shot()

	result["fired"] = true
	result["pellets"] = data.pellets
	result["spread_deg"] = data.spread_ads_deg if ads else data.spread_hip_deg
	result["recoil"] = _next_recoil()
	return result


func start_reload() -> bool:
	if reloading or mag >= data.mag_size or reserve <= 0:
		return false
	reloading = true
	_reload_left = data.reload_seconds(mag == 0)
	_burst_left = 0
	_burst_pause = 0.0
	return true


func cancel_reload() -> void:
	reloading = false
	_reload_left = 0.0


func ammo_text() -> String:
	return "%d / %d" % [mag, reserve]


func _finish_reload() -> void:
	if data.shell_reload:
		if reserve > 0:
			mag += 1
			reserve -= 1
		if mag < data.mag_size and reserve > 0:
			_reload_left = data.reload_time
			reloading = true
			return
		reloading = false
		_reload_left = 0.0
		return
	var need := data.mag_size - mag
	var take := mini(need, reserve)
	mag += take
	reserve -= take
	reloading = false
	_reload_left = 0.0


func _next_recoil() -> Vector2:
	var vertical := data.recoil_v
	var horizontal := 0.0
	if data.recoil_pattern.size() > 0:
		var step: Vector2 = data.recoil_pattern[_recoil_index % data.recoil_pattern.size()]
		vertical = data.recoil_v * step.x
		horizontal = data.recoil_h * step.y
		_recoil_index += 1
	else:
		horizontal = randf_range(-data.recoil_h, data.recoil_h)
	return Vector2(horizontal, vertical)
