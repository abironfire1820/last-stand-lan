class_name CapacityMonitor
extends RefCounted
## Host-phone capacity probe + live monitoring (blueprint 8.5).
## The probe measures idle frame cost for a couple of seconds, feeds it to
## CapacityModel, and live monitoring raises warnings as p95 frame time grows.
## It never auto-kicks a human; the room UI blocks new joins when critical.

const SAMPLE_WINDOW := 90

var capacity := 8
var p95_ms := 0.0
var base_cost_ms := 2.0
var warning := false
var critical := false
var probe_done := false

var _samples: Array = []
var _probe_samples: Array = []
var _probe_left := 0.0
var _probe_seconds := 2.5
var _config: Dictionary = {}
var _warn_ms := 28.0
var _critical_ms := 32.0
var _cost_per_human := 1.8
var _cost_per_bot := 1.2
var _ram_mb := 2048


func configure(cfg: Dictionary) -> void:
	_config = cfg.duplicate(true)
	_probe_seconds = float(cfg.get("probe_duration_s", 2.5))
	_warn_ms = float(cfg.get("warning_frame_p95_ms", 28.0))
	_critical_ms = float(cfg.get("critical_frame_p95_ms", 32.0))
	_cost_per_human = float(cfg.get("default_cost_per_human_ms", 1.8))
	_cost_per_bot = float(cfg.get("default_cost_per_bot_ms", 1.2))
	var info := OS.get_memory_info()
	if typeof(info) == TYPE_DICTIONARY and info.has("physical"):
		_ram_mb = int(float(info["physical"]) / 1048576.0)


func start_probe() -> void:
	_probe_left = _probe_seconds
	_probe_samples.clear()
	probe_done = false


func tick(delta_ms: float) -> void:
	if _probe_left > 0.0:
		_probe_left -= delta_ms / 1000.0
		_probe_samples.append(delta_ms)
		if _probe_left <= 0.0:
			_finish_probe()
	_samples.append(delta_ms)
	while _samples.size() > SAMPLE_WINDOW:
		_samples.pop_front()
	if _samples.size() >= 20:
		p95_ms = _percentile(_samples, 0.95)
		warning = p95_ms >= _warn_ms
		critical = p95_ms >= _critical_ms


func _finish_probe() -> void:
	probe_done = true
	base_cost_ms = _percentile(_probe_samples, 0.9)
	_refresh_capacity()


func _refresh_capacity() -> void:
	var result := CapacityModel.compute(
		{
			"ram_mb": _ram_mb,
			"base_cost_ms": base_cost_ms,
			"cost_per_human_ms": _cost_per_human,
			"cost_per_bot_ms": _cost_per_bot,
		},
		{},
		_config)
	capacity = int(result.get("capacity", 8))


func refresh_capacity() -> void:
	_refresh_capacity()


func status() -> Dictionary:
	return {
		"capacity": capacity,
		"p95_ms": p95_ms,
		"base_cost_ms": base_cost_ms,
		"ram_mb": _ram_mb,
		"probe_done": probe_done,
		"warning": warning,
		"critical": critical,
	}


func _percentile(values: Array, fraction: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var index := clampi(int(round(float(sorted.size() - 1) * fraction)), 0, sorted.size() - 1)
	return float(sorted[index])
