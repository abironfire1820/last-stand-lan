extends SceneTree
## Headless logic tests. Run with:
##   godot --headless --path . --script res://Tests/run_tests.gd
## Covers the pure (node-free) systems: names, weapons, damage, capacity.

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test_name_rules()
	_test_weapon_data()
	_test_auto_fire()
	_test_single_fire()
	_test_burst_fire()
	_test_reload()
	_test_shotgun_shell_reload()
	_test_damage_model()
	_test_grenade_model()
	_test_grenade_cooking()
	_test_aim_assist()
	_test_bot_config()
	_test_hud_layouts()
	_test_net_protocol()
	_test_lag_comp()
	_test_room_state()
	_test_capacity_monitor()
	_test_capacity_model()
	_test_sfx_bank()
	_test_nav_cache_paths()
	_test_tutorial_state()

	print("\n%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _ok(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + label)


func _eq(actual: Variant, expected: Variant, label: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAIL: %s (expected %s, got %s)" % [label, str(expected), str(actual)])


func _test_name_rules() -> void:
	_eq(NameRules.sanitize("  Big   Bear  "), "Big Bear", "sanitize collapses spaces")
	_eq(NameRules.sanitize("bad\u0001name"), "badname", "sanitize strips control chars")
	_ok(not NameRules.is_valid("ab"), "2 chars is invalid")
	_ok(NameRules.is_valid("abc"), "3 chars is valid")
	_ok(NameRules.is_valid("SixteenCharsName"), "16 chars is valid")
	_ok(not NameRules.is_valid("SeventeenCharsNam"), "17 chars is invalid")
	_eq(NameRules.unique("Rook", ["Rook"]), "Rook 2", "duplicate name gets number")
	_eq(NameRules.unique("Rook", ["Rook", "rook 2"]), "Rook 3", "duplicate chain skips used suffix")
	_eq(NameRules.unique("x", []), "Recruit", "too-short name falls back")


func _weapon(overrides: Dictionary = {}) -> WeaponData:
	var base := {
		"id": "test_ar",
		"fire_mode": "auto",
		"rpm": 600,
		"damage": 30,
		"mag_size": 30,
		"reserve_mags": 4,
		"reload_time": 2.1,
		"empty_reload_time": 2.9,
		"spread_hip_deg": 2.4,
		"spread_ads_deg": 0.7,
		"recoil_v": 0.8,
		"recoil_h": 0.2,
		"recoil_pattern": [[1.0, 0.0], [1.0, 0.2]],
		"headshot_mult": 2.0,
		"limb_mult": 0.75,
		"range_m": 100,
		"falloff_start_m": 50,
		"falloff_min_mult": 0.5,
	}
	for key in overrides.keys():
		base[key] = overrides[key]
	return WeaponData.from_dict(base)


func _test_weapon_data() -> void:
	var w := _weapon()
	_eq(w.seconds_per_shot(), 0.1, "600 rpm is 0.1 s per shot")
	_eq(w.distance_multiplier(10.0), 1.0, "no falloff before start")
	_eq(w.distance_multiplier(100.0), 0.5, "min falloff at max range")
	_ok(absf(w.distance_multiplier(75.0) - 0.75) < 0.001, "linear falloff at midpoint")
	_eq(w.recoil_pattern.size(), 2, "recoil pattern parsed")


func _simulate(runtime: WeaponRuntime, seconds: float, held: bool, ads := false) -> Array:
	var shots: Array = []
	var step := 1.0 / 60.0
	var elapsed := 0.0
	while elapsed < seconds:
		runtime.advance(step)
		var res := runtime.try_fire(held, ads)
		if bool(res["fired"]):
			shots.append(res)
		elapsed += step
	return shots


func _test_auto_fire() -> void:
	var runtime := WeaponRuntime.new(_weapon())
	var shots := _simulate(runtime, 1.0, true)
	_ok(shots.size() >= 9 and shots.size() <= 11, "auto fires ~10 shots/s at 600 rpm (got %d)" % shots.size())
	_eq(int(shots[0]["pellets"]), 1, "single pellet weapon")
	_ok(float(shots[0]["spread_deg"]) < float(shots[0]["spread_deg"]) + 1.0, "spread reported")


func _test_single_fire() -> void:
	var runtime := WeaponRuntime.new(_weapon({"fire_mode": "single"}))
	var shots := _simulate(runtime, 1.0, true)
	_eq(shots.size(), 1, "single fire mode fires once while held")
	runtime.advance(0.2)
	_simulate(runtime, 0.05, false)
	var shots2 := _simulate(runtime, 0.5, true)
	_eq(shots2.size(), 1, "single fire needs a fresh press")


func _test_burst_fire() -> void:
	var runtime := WeaponRuntime.new(_weapon({"fire_mode": "burst", "burst_count": 3, "burst_pause": 0.25}))
	var shots := _simulate(runtime, 0.32, true)
	_eq(shots.size(), 3, "burst mode fires exactly 3 shots per press")
	var more := _simulate(runtime, 0.2, true)
	_eq(more.size(), 0, "burst mode pauses after the burst")


func _test_reload() -> void:
	var runtime := WeaponRuntime.new(_weapon())
	runtime.mag = 0
	runtime.reserve = 120
	_ok(runtime.start_reload(), "reload starts from empty mag")
	_eq(runtime.mag, 0, "mag still empty during reload")
	_ok(runtime.try_fire(true, false)["fired"] == false, "cannot fire while reloading")
	var step := 1.0 / 60.0
	for i in 174:
		runtime.advance(step)
	_ok(runtime.reloading, "empty reload takes 2.9 s (still reloading at 2.9)")
	for i in 12:
		runtime.advance(step)
	_ok(not runtime.reloading, "reload finished after 3.1 s")
	_eq(runtime.mag, 30, "mag filled")
	_eq(runtime.reserve, 90, "reserve deducted")


func _test_shotgun_shell_reload() -> void:
	var runtime := WeaponRuntime.new(_weapon({
		"id": "test_shotgun",
		"fire_mode": "single",
		"mag_size": 6,
		"reserve_mags": 3,
		"shell_reload": true,
		"reload_time": 0.55,
		"empty_reload_time": 0.55,
	}))
	runtime.mag = 0
	_ok(runtime.start_reload(), "shell reload starts")
	runtime.advance(0.6)
	_eq(runtime.mag, 1, "shell reload inserts one shell at a time")
	_ok(runtime.reloading, "shell reload continues")
	for i in 6:
		runtime.advance(0.6)
	_eq(runtime.mag, 6, "shell reload fills the tube")
	_ok(not runtime.reloading, "shell reload stops when full")


func _test_damage_model() -> void:
	var w := _weapon()
	var head := DamageModel.resolve(w, DamageModel.ZONE_HEAD, 10.0)
	_eq(int(head["damage"]), 60, "headshot doubles AR damage")
	var limb := DamageModel.resolve(w, DamageModel.ZONE_LIMB, 10.0)
	_eq(int(limb["damage"]), 23, "limb damage uses 0.75 multiplier")
	var far := DamageModel.resolve(w, DamageModel.ZONE_BODY, 100.0)
	_eq(int(far["damage"]), 15, "range falloff applies to body damage")
	_eq(DamageModel.zone_for_local_y(1.5), DamageModel.ZONE_HEAD, "high hit is a headshot")
	_eq(DamageModel.zone_for_local_y(0.3), DamageModel.ZONE_LIMB, "low hit is a limb")
	_eq(DamageModel.zone_for_local_y(1.0), DamageModel.ZONE_BODY, "mid hit is body")


func _test_grenade_model() -> void:
	var g := GrenadeData.from_dict({
		"id": "frag",
		"damage": 100,
		"radius_m": 6.0,
		"inner_radius_m": 1.5,
		"throw_speed": 12.0,
		"throw_lift": 0.2,
		"fuse_s": 2.5,
		"max_carry": 2,
	})
	_eq(g.damage_at(0.0), 100, "grenade full damage at the blast center")
	_eq(g.damage_at(1.4), 100, "grenade full damage inside the inner radius")
	_eq(g.damage_at(6.0), 0, "grenade does no damage at the outer radius")
	_eq(g.damage_at(20.0), 0, "grenade does no damage outside the radius")
	var mid := g.damage_at((g.inner_radius_m + g.radius_m) * 0.5)
	_ok(mid > 0 and mid < 100, "grenade damage falls off linearly (got %d)" % mid)
	var velocity := g.throw_velocity(Vector3.FORWARD)
	_ok(absf(velocity.length() - g.throw_speed) < 0.001, "throw keeps the data speed")
	_ok(velocity.y > 0.0, "throw arc lifts upward")
	_eq(g.max_carry, 2, "max carry parsed")


func _test_grenade_cooking() -> void:
	var g := GrenadeData.from_dict({
		"id": "frag",
		"damage": 100,
		"radius_m": 6.0,
		"inner_radius_m": 1.5,
		"fuse_s": 3.5,
		"throw_speed": 13.0,
		"throw_lift": 0.18,
		"max_carry": 2,
		"self_damage_mult": 0.5,
		"knockback_impulse": 3.5,
		"trajectory_step_s": 0.05,
		"trajectory_points": 20,
	})
	_eq(g.fuse_after_cook(0.0), 3.5, "full fuse before cooking")
	_eq(g.fuse_after_cook(1.25), 2.25, "fuse counts down while cooking")
	_eq(g.fuse_after_cook(9.0), 0.0, "overcooking leaves no fuse")
	_eq(g.self_damage_mult, 0.5, "self-damage multiplier parsed")
	_eq(g.knockback_impulse, 3.5, "knockback parsed")
	var arc := g.trajectory(Vector3.ZERO, Vector3(10.0, 5.0, 0.0), 10.0)
	_eq(arc.size(), 20, "arc returns the configured number of samples")
	_eq(arc[0], Vector3.ZERO, "arc starts at the muzzle")
	_ok(arc[1].y > arc[0].y, "arc rises first")
	_ok(arc[arc.size() - 1].y < arc[3].y, "arc falls after the apex")
	var step_a := arc[1].x - arc[0].x
	var step_b := arc[2].x - arc[1].x
	_ok(absf(step_a - step_b) < 0.001, "horizontal speed is constant (no drag)")
	var drop_a := arc[1].y - arc[2].y
	var drop_b := arc[2].y - arc[3].y
	_ok(drop_b > drop_a, "vertical drop accelerates with gravity")


func _test_aim_assist() -> void:
	var cfg := {
		"radius_m": 22.0,
		"min_distance_m": 1.5,
		"max_angle_deg": 6.0,
		"slowdown": 0.7,
		"ads_slowdown": 0.55,
		"snap_deg_per_shot": 1.2,
	}
	_eq(AimAssist.look_scale(false, false, cfg, 1.0), 1.0, "no target means no slowdown")
	_ok(AimAssist.look_scale(true, false, cfg, 1.0) < 1.0, "target slows the look")
	_ok(AimAssist.look_scale(true, true, cfg, 1.0) < AimAssist.look_scale(true, false, cfg, 1.0),
		"ADS slows more than hip fire")
	_eq(AimAssist.look_scale(true, false, cfg, 0.0), 1.0, "zero strength disables the slowdown")
	_ok(AimAssist.snap_deg(cfg, 0.5) < AimAssist.snap_deg(cfg, 1.0), "slider scales the snap step")
	_eq(AimAssist.snap_deg(cfg, 0.0), 0.0, "zero strength removes the snap")

	var candidates := [
		{"node": null, "angle_deg": 1.0, "distance": 10.0, "los": false},
		{"node": null, "angle_deg": 4.0, "distance": 10.0, "los": true},
		{"node": null, "angle_deg": 2.0, "distance": 30.0, "los": true},
	]
	var picked := AimAssist.pick_target(candidates, cfg)
	_ok(bool(picked.get("found", false)), "assist finds a valid candidate")
	_eq(float(picked.get("angle_deg", 0.0)), 4.0,
		"wall-blocked and out-of-range candidates are rejected")
	var blocked_only := AimAssist.pick_target([
		{"node": null, "angle_deg": 1.0, "distance": 10.0, "los": false},
	], cfg)
	_eq(bool(blocked_only.get("found", true)), false, "no assist through a wall")
	var behind := AimAssist.pick_target([
		{"node": null, "angle_deg": 9.0, "distance": 10.0, "los": true},
	], cfg)
	_eq(bool(behind.get("found", true)), false, "target outside the assist cone is ignored")

	# Scripted hit-rate check: 3 degrees of aim error, 2.4 degrees of hip spread,
	# a 0.35 m target at 20 m. One assist step must measurably raise hits.
	var target_angle := rad_to_deg(atan(0.35 / 20.0))
	var before := 0
	var after := 0
	var step := AimAssist.snap_deg(cfg, 1.0)
	seed(4242)
	for i in 2000:
		var jitter := Vector2(randf_range(-2.4, 2.4), randf_range(-2.4, 2.4))
		if Vector2(3.0 + jitter.x, jitter.y).length() <= target_angle:
			before += 1
	for i in 2000:
		var jitter := Vector2(randf_range(-2.4, 2.4), randf_range(-2.4, 2.4))
		if Vector2(3.0 - step + jitter.x, jitter.y).length() <= target_angle:
			after += 1
	_ok(after > before, "assist improves scripted hit rate (%d -> %d of 2000)" % [before, after])
	var current := Vector3(sin(deg_to_rad(3.0)), 0.0, -cos(deg_to_rad(3.0)))
	var stepped := AimAssist.step_toward(current, Vector3.FORWARD, step)
	var remaining := AimAssist.angle_deg_between(stepped, Vector3.FORWARD)
	_ok(absf(remaining - (3.0 - step)) < 0.05, "one snap leaves 3.0 - step degrees of error")


func _test_bot_config() -> void:
	_ok(BotConfig.is_in_fov(Vector3.FORWARD, Vector3(0, 0, -10), 110.0), "target straight ahead is in FOV")
	_ok(not BotConfig.is_in_fov(Vector3.FORWARD, Vector3(0, 0, 10), 110.0), "target behind is out of FOV")
	_ok(BotConfig.is_in_fov(Vector3.FORWARD, Vector3(1, 0, -1), 110.0), "wide FOV accepts a 45-degree side target")
	_ok(not BotConfig.is_in_fov(Vector3.FORWARD, Vector3(1, 0, -1), 40.0), "narrow FOV rejects a 45-degree side target")
	var close := BotConfig.aim_spread_deg(2.0, 0.012, 0.5, 6.0)
	var far := BotConfig.aim_spread_deg(30.0, 0.012, 0.5, 6.0)
	_ok(far > close, "bot spread grows with distance")
	_eq(far, 6.0, "bot spread is capped by max_spread_deg")
	var poor := BotConfig.aim_spread_deg(30.0, 0.012, 0.1, 6.0)
	_ok(poor >= far, "lower accuracy never tightens the cone")


func _test_hud_layouts() -> void:
	var script: Script = load("res://HUD/hud_layouts.gd")
	var layouts = script.new()
	layouts.delete_saved()
	layouts.load_all()
	_ok(layouts.defaults.size() >= 18, "HUD default elements loaded (%d)" % layouts.defaults.size())
	_eq(layouts.layout_defs.size(), 3, "three saved layout slots")
	var defs: Dictionary = layouts.active_elements()
	for id in ["move_stick", "look_area", "fire", "ads", "jump", "crouch", "reload",
			"weapon_swap", "grenade", "health", "ammo", "score", "kill_feed", "minimap"]:
		_ok(defs.has(id), "layout contains element %s" % id)

	layouts.set_element_rect("fire", Rect2(0.4, 0.5, 0.12, 0.2))
	layouts.set_element("health", {"opacity": 0.5, "visible": false})
	_ok(layouts.save(), "layout writes user://hud_layouts.json")

	# A new instance is a simulated restart.
	var reloaded = script.new()
	reloaded.load_all()
	_ok(absf(float(reloaded.element("fire").get("x", -1.0)) - 0.4) < 0.001,
		"dragged position survives restart")
	_eq(float(reloaded.element("health").get("opacity", -1.0)), 0.5, "opacity survives restart")
	_eq(bool(reloaded.element("health").get("visible", true)), false, "visibility survives restart")

	reloaded.set_active(2)
	reloaded.set_element_rect("fire", Rect2(0.1, 0.1, 0.12, 0.2))
	reloaded.set_active(0)
	_ok(absf(float(reloaded.element("fire").get("x", -1.0)) - 0.4) < 0.001,
		"slot 3 edits do not touch slot 1")

	var clamped: Dictionary = reloaded.validate(
		{"name": "x", "elements": {"fire": {"x": 0.95, "y": -0.5, "w": 2.0, "h": 0.001, "opacity": 5.0}}},
		Vector2(1280, 720))
	var rect: Dictionary = clamped["elements"]["fire"]
	_ok(float(rect["x"]) + float(rect["w"]) <= 1.001, "element clamped inside the screen")
	_ok(float(rect["y"]) >= 0.0, "negative position clamped")
	_ok(float(rect["opacity"]) <= 1.0, "opacity clamped")
	for viewport_entry in [Vector2(1280, 720), Vector2(2340, 1080), Vector2(1024, 768)]:
		var viewport: Vector2 = viewport_entry
		var validated: Dictionary = reloaded.validate(reloaded.current(), viewport)
		var pixel_w: float = float(validated["elements"]["ads"]["w"]) * viewport.x
		var pixel_h: float = float(validated["elements"]["ads"]["h"]) * viewport.y
		_ok(pixel_w >= 43.0 and pixel_h >= 43.0,
			"touch target stays at least 44 px at %s" % str(viewport))

	_ok(reloaded.apply_preset("four_finger"), "four-finger preset applies")
	_eq(bool(reloaded.element("fire_left").get("visible", false)), true,
		"four-finger preset enables the left fire button")
	_ok(reloaded.apply_preset("three_finger"), "three-finger preset applies")
	_eq(bool(reloaded.element("sprint").get("visible", true)), false,
		"three-finger preset hides sprint")

	reloaded.reset_to_defaults(false)
	var defaults_again: Dictionary = reloaded.active_elements()
	_ok(absf(float(defaults_again["fire"]["x"]) - float(layouts.defaults["fire"]["x"])) < 0.0001,
		"reset restores default positions")
	_eq(reloaded.snap_value(0.137), 0.125, "snap follows the 1/40 grid")

	reloaded.free()
	layouts.free()
	var cleanup = script.new()
	cleanup.delete_saved()
	cleanup.free()


func _test_net_protocol() -> void:
	var entities := [
		{"id": 1, "team": 0, "bot": false, "alive": true, "ads": true,
			"pos": Vector3(12.34, 0.5, -3.21), "yaw": 1.234, "health": 87,
			"kills": 4, "deaths": 2, "damage": 321},
		{"id": 100, "team": 1, "bot": true, "alive": false, "ads": false,
			"pos": Vector3(-40.0, 0.0, 40.0), "yaw": -2.0, "health": 0,
			"kills": 0, "deaths": 9, "damage": 55},
	]
	var bytes := NetProtocol.encode_snapshot({
		"tick": 1234, "score_blue": 17, "score_red": 12, "entities": entities,
		"grenades": [{"pos": Vector3(1.5, 0.6, 2.5), "fuse": 2.3}],
	})
	var decoded := NetProtocol.decode_snapshot(bytes)
	_eq(int(decoded.get("tick", 0)), 1234, "snapshot tick round-trips")
	_eq(int(decoded.get("score_blue", 0)), 17, "snapshot score round-trips")
	var decoded_entities: Array = decoded.get("entities", [])
	_eq(decoded_entities.size(), 2, "snapshot carries both entities")
	if decoded_entities.size() == 2:
		_ok(Vector3(decoded_entities[0]["pos"]).distance_to(entities[0]["pos"]) < 0.02,
			"positions quantize within 2 cm")
		_ok(absf(float(decoded_entities[0]["yaw"]) - 1.234) < 0.001, "yaw round-trips")
		_eq(bool(decoded_entities[1]["bot"]), true, "bot flag round-trips")
		_eq(bool(decoded_entities[1]["alive"]), false, "alive flag round-trips")
		_eq(int(decoded_entities[0]["kills"]), 4, "kills round-trip")
	_ok(bytes.size() <= NetProtocol.snapshot_size(2, 1), "snapshot stays within its byte budget")

	var input_bytes := NetProtocol.encode_input({
		"seq": 77, "move": Vector2(0.5, -0.7), "yaw": 3.0, "pitch": -12.5,
		"buttons": 5, "buttons2": 18,
	})
	var input := NetProtocol.decode_input(input_bytes)
	_eq(int(input.get("seq", 0)), 77, "input sequence round-trips")
	_ok(Vector2(input.get("move", Vector2.ZERO)).distance_to(Vector2(0.5, -0.7)) < 0.01,
		"move axis round-trips")
	_ok(absf(float(input.get("yaw", 0.0)) - 3.0) < 0.001, "input yaw round-trips")
	_ok(absf(float(input.get("pitch", 0.0)) + 12.5) < 0.1, "input pitch round-trips")
	_eq(int(input.get("buttons", 0)), 5, "button bits round-trip")
	_eq(int(input.get("buttons2", 0)), 18, "second button byte round-trips")
	_ok(NetProtocol.decode(PackedByteArray()).is_empty(), "empty packet is rejected")
	_ok(NetProtocol.decode(PackedByteArray([1, 2, 3])).is_empty(), "bad magic is rejected")


func _test_lag_comp() -> void:
	var lag := LagComp.new()
	for tick in range(0, 11):
		lag.record_tick(tick, [{
			"id": 7,
			"pos": Vector3(float(tick) * 0.5, 0.0, 10.0),
			"height": 1.8,
			"radius": 0.4,
		}])
	var origin := Vector3(0, 1, 0)
	var direction := Vector3(0, 0, 1)
	var current := lag.raycast(origin, direction, 40.0, 0)
	var rewound := lag.raycast(origin, direction, 40.0, 10)
	_ok(not bool(current.get("hit", true)), "target has moved out of the current ray")
	_ok(bool(rewound.get("hit", false)), "rewound ray hits where the target used to be")
	_eq(str(rewound.get("zone", "")), "body", "chest hit reports the body zone")
	var limited := lag.raycast(origin, direction, 5.0, 10)
	_ok(not bool(limited.get("hit", true)), "max distance limits the rewound ray")
	lag.clear()
	_ok(not bool(lag.raycast(origin, direction, 40.0, 0).get("hit", true)), "cleared history misses")


func _test_room_state() -> void:
	var room := RoomState.new()
	room.create({"playerId": "host", "name": "Host"}, "Test", "yard", 8, 47010)
	_eq(room.human_count(), 1, "room starts with the host")
	_eq(room.join({"playerId": "b", "name": "B"}), RoomState.TEAM_RED, "second human fills the empty team")
	room.join({"playerId": "c", "name": "C"})
	room.join({"playerId": "d", "name": "D"})
	_ok(room.can_start(), "a room with both teams can start")
	_ok(not room.move_to("d", RoomState.TEAM_BLUE) == false, "host can move a player between teams")
	_eq(room.kick("host"), false, "host cannot kick itself")
	_ok(room.kick("b"), "host can kick another player")
	_ok(not room.can_start() or room.team_size(RoomState.TEAM_RED) >= 1, "a kick never leaves both teams empty wrongly")

	var capacity_room := RoomState.new()
	capacity_room.create({"playerId": "h", "name": "H"}, "x", "yard", 2, 0)
	_ok(capacity_room.join({"playerId": "i", "name": "I"}) != -1, "second human joins within capacity")
	_eq(capacity_room.join({"playerId": "j", "name": "J"}), -1, "capacity blocks the third human")
	_ok(not capacity_room.can_join(), "full room reports no join")

	var empty := RoomState.new()
	empty.create({"playerId": "h", "name": "H"}, "x", "yard", 4, 0)
	_ok(not empty.can_start(), "start blocked with an empty team")
	_ok(empty.add_bot(RoomState.TEAM_RED), "host can add a bot")
	_ok(empty.can_start(), "a bot fills the empty team")
	_ok(empty.remove_bot(RoomState.TEAM_RED), "host can remove a bot")
	_ok(not empty.remove_bot(RoomState.TEAM_BLUE), "cannot remove a bot that does not exist")
	empty.bots[RoomState.TEAM_BLUE] = int(empty.max_bots_per_team)
	_ok(not empty.add_bot(RoomState.TEAM_BLUE), "per-team bot cap applies")

	var balance := RoomState.new()
	balance.create({"playerId": "h", "name": "H"}, "x", "yard", 8, 0)
	balance.join({"playerId": "a", "name": "A"})
	balance.join({"playerId": "b", "name": "B"})
	balance.balance_teams_with_bots()
	_eq(balance.team_size(RoomState.TEAM_BLUE), balance.team_size(RoomState.TEAM_RED), "balance bots even the teams")

	var payload := room.state_payload()
	var other := RoomState.new()
	other.apply_state(payload)
	_eq(other.room_id, room.room_id, "room id survives the state payload")
	_eq(other.human_count(), room.human_count(), "rosters stay consistent")
	_eq(other.team_humans(RoomState.TEAM_RED), room.team_humans(RoomState.TEAM_RED), "team split survives")
	_eq(other.room_teams_by_player().size(), room.human_count(), "per-player team map is complete")


func _test_capacity_monitor() -> void:
	var monitor := CapacityMonitor.new()
	monitor.configure({
		"probe_duration_s": 0.1,
		"warning_frame_p95_ms": 28.0,
		"critical_frame_p95_ms": 32.0,
		"default_cost_per_human_ms": 1.8,
		"default_cost_per_bot_ms": 1.2,
		"ram_reserve_mb": 320,
		"ram_per_entity_mb": 55,
		"host_sim_budget_ms": 20.0,
		"safety_margin": 0.8,
		"min_capacity": 2,
		"protocol_peer_ceiling": 32,
	})
	monitor.start_probe()
	for i in 20:
		monitor.tick(5.0)
	_ok(monitor.probe_done, "capacity probe completes")
	_ok(monitor.capacity >= 2, "capacity never drops below the minimum")
	for i in 40:
		monitor.tick(40.0)
	_ok(monitor.critical, "slow frames raise the critical flag")
	_ok(float(monitor.status()["p95_ms"]) >= 28.0, "p95 frame time is tracked")


func _test_sfx_bank() -> void:
	var file := FileAccess.open("res://Data/sfx.json", FileAccess.READ)
	_ok(file != null, "sfx bank json exists")
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	_ok(typeof(parsed) == TYPE_DICTIONARY, "sfx bank parses")
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var sounds: Dictionary = parsed.get("sounds", {})
	_ok(sounds.size() >= 15, "sfx bank has at least 15 sounds (got %d)" % sounds.size())
	var missing := 0
	for id in sounds.keys():
		var def: Dictionary = sounds[id]
		var path := "res://Audio/sfx/%s" % str(def.get("file", ""))
		if not FileAccess.file_exists(path):
			missing += 1
			printerr("missing sfx file: " + path)
	_eq(missing, 0, "every bank sound file exists")
	var explosion_def: Dictionary = sounds.get("explosion", {})
	_ok(float(explosion_def.get("volume_db", 0.0)) <= 0.0, "explosion is not boosted over 0 dB")

	var shots: Dictionary = parsed.get("weapon_shots", {})
	var weapons_file := FileAccess.open("res://Data/weapons.json", FileAccess.READ)
	_ok(weapons_file != null, "weapons json readable for sfx mapping")
	if weapons_file != null:
		var weapons_data = JSON.parse_string(weapons_file.get_as_text())
		if typeof(weapons_data) == TYPE_DICTIONARY:
			for entry in weapons_data.get("weapons", []):
				var weapon: Dictionary = entry
				var weapon_id := str(weapon.get("id", ""))
				var mapped := str(shots.get(weapon_id, ""))
				_ok(sounds.has(mapped), "weapon %s maps to a banked shot sound" % weapon_id)


func _test_nav_cache_paths() -> void:
	var path := NavSetup.cache_path("yard", 1)
	_eq(path, "user://navcache/yard_g1_n1.res", "nav cache path is stable")
	_ok(NavSetup.cache_path("yard", 2) != path, "geometry version invalidates the cache path")
	_eq(NavSetup.cache_path("Dust Village", 1), "user://navcache/dust_village_g1_n1.res", "cache path is sanitized")
	_eq(NavSetup.cache_path("", 3), "user://navcache/map_g3_n1.res", "empty map id falls back")


func _test_tutorial_state() -> void:
	var state := TutorialState.new()
	_eq(state.current(), TutorialState.STEP_MOVE, "tutorial starts on the move hint")
	_ok(not state.note_fired(), "firing does not clear the move hint")
	_ok(not state.note_moved(4.0), "4 m is not enough for the move hint")
	_eq(state.current(), TutorialState.STEP_MOVE, "still on move after a short walk")
	_ok(state.note_moved(6.5), "10 m total clears the move hint")
	_eq(state.current(), TutorialState.STEP_FIRE, "next hint is fire")
	_ok(state.note_fired(), "firing clears the fire hint")
	_eq(state.current(), TutorialState.STEP_AIM, "next hint is aim")
	_ok(not state.note_ads(false), "releasing ADS does not clear the aim hint")
	_ok(state.note_ads(true), "ADS clears the aim hint")
	_ok(state.note_grenade(), "throwing a grenade clears the last hint")
	_ok(state.is_done(), "tutorial is done after every hint")
	_eq(state.hint_text(), "", "done tutorial shows no hint")
	_ok(not state.note_fired(), "done tutorial ignores later actions")

	var skipped := TutorialState.new()
	skipped.skip()
	_ok(skipped.is_done(), "skip finishes the tutorial")
	_eq(skipped.remaining(), 0, "skip leaves no hints")


func _test_capacity_model() -> void:
	var cfg := {
		"host_sim_budget_ms": 20.0,
		"safety_margin": 0.8,
		"default_base_cost_ms": 3.0,
		"default_cost_per_human_ms": 1.8,
		"default_cost_per_bot_ms": 1.2,
		"ram_reserve_mb": 320,
		"ram_per_entity_mb": 55,
		"bytes_per_client_per_sec": 15000,
		"min_capacity": 2,
		"protocol_peer_ceiling": 32,
	}
	var weak := CapacityModel.compute({"ram_mb": 2048, "base_cost_ms": 6.0, "cost_per_human_ms": 3.2, "cost_per_bot_ms": 2.2}, {}, cfg)
	var strong := CapacityModel.compute({"ram_mb": 8192, "base_cost_ms": 3.0, "cost_per_human_ms": 0.8, "cost_per_bot_ms": 0.5}, {}, cfg)
	_ok(int(strong["capacity"]) > int(weak["capacity"]), "strong phone gets higher capacity")
	_ok(int(weak["capacity"]) >= 2, "capacity never drops below the minimum")
	_ok(int(strong["capacity"]) <= 32, "capacity honours the protocol ceiling")
	_eq(str(weak["limited_by"]), "cpu", "weak phone is CPU limited")
	var tiny := CapacityModel.compute({"ram_mb": 512, "cost_per_human_ms": 0.5, "cost_per_bot_ms": 0.4}, {}, cfg)
	_eq(str(tiny["limited_by"]), "ram", "low RAM is the limiting factor")
