class_name CapacityModel
extends RefCounted
## Host-phone capacity estimation, blueprint section 8.5.
## Pure math so it can be unit tested; the probe that feeds it lives in Net/.

static func compute(device: Dictionary, costs: Dictionary, cfg: Dictionary) -> Dictionary:
	var budget := float(cfg.get("host_sim_budget_ms", 20.0))
	var margin := clampf(float(cfg.get("safety_margin", 0.8)), 0.1, 1.0)
	var base_cost := float(device.get("base_cost_ms", costs.get("default_base_cost_ms", 3.0)))
	var per_human := float(device.get("cost_per_human_ms", costs.get("default_cost_per_human_ms", 1.8)))
	var per_bot := float(device.get("cost_per_bot_ms", costs.get("default_cost_per_bot_ms", 1.2)))
	var avg_entity := maxf((per_human + per_bot) * 0.5, 0.25)

	var usable := budget * margin - base_cost
	var cpu_capacity := int(floor(maxf(usable, 0.0) / avg_entity))

	var ram_reserve := float(cfg.get("ram_reserve_mb", 320.0))
	var ram_per_entity := maxf(float(cfg.get("ram_per_entity_mb", 55.0)), 1.0)
	var ram_capacity := int(floor(maxf(float(device.get("ram_mb", 2048)) - ram_reserve, 0.0) / ram_per_entity))

	var network_capacity := 9999
	if device.has("uplink_kbps"):
		var bytes_per_client := maxf(float(cfg.get("bytes_per_client_per_sec", 15000.0)), 1000.0)
		network_capacity = int(floor(float(device["uplink_kbps"]) * 1000.0 / bytes_per_client))

	var ceiling := int(cfg.get("protocol_peer_ceiling", 32))
	var min_capacity := int(cfg.get("min_capacity", 2))
	var final_capacity := mini(mini(cpu_capacity, ram_capacity), mini(network_capacity, ceiling))
	final_capacity = clampi(final_capacity, min_capacity, ceiling)

	return {
		"capacity": final_capacity,
		"cpu_capacity": mini(cpu_capacity, ceiling),
		"ram_capacity": mini(ram_capacity, ceiling),
		"network_capacity": mini(network_capacity, ceiling),
		"ceiling": ceiling,
		"limited_by": _limiting_factor(cpu_capacity, ram_capacity, network_capacity, ceiling),
	}


static func _limiting_factor(cpu: int, ram: int, network: int, ceiling: int) -> String:
	if cpu <= ram and cpu <= network and cpu <= ceiling:
		return "cpu"
	if ram <= network and ram <= ceiling:
		return "ram"
	if network <= ceiling:
		return "network"
	return "protocol_ceiling"
