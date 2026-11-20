extends Node
## Headless scene smoke test (M2/M3 acceptance slice). Run with:
##   godot --headless --path . res://Tests/smoke_scenes.tscn
## Verifies: data loads (weapons, grenades, bots), lobby builds, match builds with
## bots and a navmesh, a real hitscan shot damages a bot, a kill scores Blue,
## a bot respawns, bots shoot the player, and a frag grenade damages a bot.

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _fail(message: String) -> void:
	_failures += 1
	printerr("FAIL: " + message)


func _wait_frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	print("autoloads: Game=%s, weapons=%d, grenades=%d, avatars=%d" % [
		str(Game != null), DataStore.weapons().size(), DataStore.grenades().size(),
		DataStore.avatars().size()])
	if DataStore.weapons().is_empty():
		_fail("weapons did not load from Data/weapons.json")
	if DataStore.grenades().is_empty():
		_fail("grenades did not load from Data/grenades.json")
	if DataStore.bots_medium().is_empty():
		_fail("bots did not load from Data/bots_medium.json")
	if DataStore.avatars().size() < 12:
		_fail("avatars did not load (blueprint 3.1 requires ~12-20)")

	var lobby := (load("res://Lobby/lobby.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	if lobby.get_child_count() == 0:
		_fail("lobby built no nodes")
	print("lobby ok (%d children)" % lobby.get_child_count())
	lobby.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	Game.make_match_config("bot_tdm")
	var match_node := (load("res://Match/match.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(match_node)
	await _wait_frames(6)

	var player: Player = match_node.player
	if player == null:
		_fail("match did not spawn a local player")
		_finish()
		return
	var red_count := 0
	var blue_count := 0
	for entry in match_node._bots:
		if entry.team == Game.TEAM_RED:
			red_count += 1
		else:
			blue_count += 1
	if red_count != 4 or blue_count != 3:
		_fail("expected 4 Red and 3 Blue bots, got %d Red / %d Blue" % [red_count, blue_count])
	print("match ok: player=%s, red bots=%d, blue bots=%d, patrol_points=%d" % [
		player.display_name, red_count, blue_count,
		match_node._bots[0].patrol_points.size()])
	print("match perf: %s" % str(match_node.perf_report()))

	var nav_region := match_node.get_node_or_null("Navigation") as NavigationRegion3D
	if nav_region == null:
		_fail("match built no NavigationRegion3D")
	else:
		print("navmesh polygons: %d" % nav_region.navigation_mesh.get_polygon_count())

	# --- bots shoot the player ------------------------------------------------
	var red_bots: Array = []
	for entry in match_node._bots:
		if entry.team == Game.TEAM_RED:
			red_bots.append(entry)
	var bot: Bot = red_bots[0] if red_bots.size() > 0 else null
	if bot == null:
		_fail("no Red bot to test against")
		_finish()
		return
	player.global_position = Vector3(0, 0.1, 12)
	player.spawn_protection = 0.0
	bot.global_position = Vector3(0, 0.1, 6)
	bot._yaw = PI
	bot._visual.rotation.y = PI
	await _wait_frames(4)
	var health_before := player.health
	var bot_landed_hit := false
	for i in 150:
		await get_tree().physics_frame
		if player.health < health_before:
			bot_landed_hit = true
			break
	if not bot_landed_hit:
		_fail("bot never damaged the player (health %.0f)" % player.health)
	else:
		print("bot AI ok: player health %.0f -> %.0f" % [health_before, player.health])

	# --- player shoots a bot --------------------------------------------------
	player.respawn_at(Vector3(0, 0.1, 12), 0.0)
	player.spawn_protection = 0.0
	player.camera_rig.yaw = 0.0
	player.camera_rig.pitch = 0.0
	bot.respawn_at(Vector3(0, 0.1, 8), PI)
	bot.spawn_protection = 0.0
	await _wait_frames(4)
	var bot_health_before := bot.health
	var blue_before := int(match_node.score[Game.TEAM_BLUE])
	player.set_fire(true)
	await _wait_frames(30)
	player.set_fire(false)
	if bot.health >= bot_health_before:
		_fail("shooting did not damage the bot (health %.0f -> %.0f)" % [bot_health_before, bot.health])
	else:
		print("hitscan ok: bot health %.0f -> %.0f" % [bot_health_before, bot.health])

	# --- kill scores for Blue and the bot respawns ----------------------------
	if bot.alive:
		bot.apply_damage(500, Game.TEAM_BLUE, player, "body", "ar1")
	await _wait_frames(2)
	if int(match_node.score[Game.TEAM_BLUE]) <= blue_before:
		_fail("bot kill did not increment the Blue score (score=%s)" % str(match_node.score))
	else:
		print("scoring ok: blue=%d red=%d" % [
			match_node.score[Game.TEAM_BLUE], match_node.score[Game.TEAM_RED]])
	if bot.alive:
		_fail("killed bot is still alive")
	if player.kills < 1:
		_fail("player kills were not credited for the bot kill")

	# Respawn is a 3 s delay, handled by the match controller.
	await _wait_frames(100)
	if not bot.alive:
		_fail("bot did not respawn after its delay")
	else:
		print("bot respawn ok at %s" % str(bot.global_position))

	# --- frag grenade blast ---------------------------------------------------
	bot.set_physics_process(false)
	bot.global_position = Vector3(0, 0.1, 6)
	bot.spawn_protection = 0.0
	var grenade_health := bot.health
	var grenade := Grenade.new()
	match_node.add_child(grenade)
	grenade.global_position = bot.global_position + Vector3(0.6, 0.6, 0)
	grenade.setup(DataStore.get_grenade("frag"), player, Game.TEAM_BLUE, Vector3.ZERO)
	await _wait_frames(140)
	bot.set_physics_process(true)
	if bot.health >= grenade_health:
		_fail("frag grenade did not damage the bot (health %.0f -> %.0f)" % [grenade_health, bot.health])
	else:
		print("grenade ok: bot health %.0f -> %.0f" % [grenade_health, bot.health])
	if is_instance_valid(grenade):
		_fail("grenade did not free itself after exploding")

	# --- grenade cooking + trajectory preview --------------------------------
	player.respawn_at(Vector3(-26, 0.1, 18), 0.0)
	player.spawn_protection = 0.0
	player.grenades = player.grenade.max_carry
	await _wait_frames(2)
	if not player.begin_grenade_cook():
		_fail("could not start cooking a grenade")
	var fuse_before := player.cook_remaining()
	await _wait_frames(9)
	if not player.cooking:
		_fail("cooking stopped unexpectedly")
	var cook_left := player.cook_remaining()
	if cook_left >= fuse_before:
		_fail("cook timer did not advance")
	var points := player.throw_preview_points()
	if points.size() < 2:
		_fail("trajectory preview produced %d points" % points.size())
	else:
		print("grenade preview ok: %d points, fuse %.2f" % [points.size(), cook_left])
	var grenades_before: Array = []
	for child in match_node.get_children():
		if child is Grenade:
			grenades_before.append(child)
	var count_before := player.grenades
	player.release_grenade()
	if player.cooking:
		_fail("releasing did not end the cook")
	if player.grenades != count_before - 1:
		_fail("throwing did not consume a grenade (%d -> %d)" % [count_before, player.grenades])
	var thrown: Grenade = null
	for child in match_node.get_children():
		if child is Grenade and not (child in grenades_before):
			thrown = child
			break
	if thrown == null:
		_fail("match did not spawn the thrown grenade")
	elif absf(thrown.fuse_left() - cook_left) > 0.3:
		_fail("thrown fuse %.2f does not match the cook remainder %.2f" % [thrown.fuse_left(), cook_left])
	await _wait_frames(120)
	if is_instance_valid(thrown):
		_fail("thrown grenade never exploded")

	# --- grenade count resets on respawn -------------------------------------
	player.grenades = 0
	player.respawn_at(Vector3(-26, 0.1, 18), 0.0)
	if player.grenades != player.grenade.max_carry:
		_fail("grenades not refilled on respawn (%d)" % player.grenades)

	# --- self damage is reduced by the data multiplier -----------------------
	player.spawn_protection = 0.0
	var self_before := player.health
	var self_grenade := Grenade.new()
	match_node.add_child(self_grenade)
	self_grenade.global_position = player.global_position + Vector3(0.5, 0.3, 0)
	self_grenade.setup(DataStore.get_grenade("frag"), player, player.team, Vector3.ZERO, 0.05)
	await _wait_frames(3)
	var frag := DataStore.get_grenade("frag")
	var expected_self := int(round(frag.damage * frag.self_damage_mult))
	var self_lost := int(round(self_before - player.health))
	if absi(self_lost - expected_self) > 2:
		_fail("self blast did %d damage, expected about %d" % [self_lost, expected_self])
	else:
		print("grenade self-damage ok: %d (full %.0f)" % [self_lost, frag.damage])

	# --- a wall blocks blast damage ------------------------------------------
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector3(-24, 1.0, 22)
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(0.6, 2.0, 4.0)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	match_node.add_child(wall)
	bot.set_physics_process(false)
	bot.respawn_at(Vector3(-22.5, 0.1, 22), 0.0)
	bot.spawn_protection = 0.0
	var wall_health := bot.health
	var wall_grenade := Grenade.new()
	match_node.add_child(wall_grenade)
	wall_grenade.global_position = Vector3(-25.5, 0.6, 22)
	wall_grenade.setup(DataStore.get_grenade("frag"), player, Game.TEAM_BLUE, Vector3.ZERO, 0.05)
	await _wait_frames(4)
	if bot.health < wall_health:
		_fail("blast damaged a bot through a wall (%.0f -> %.0f)" % [wall_health, bot.health])
	else:
		print("blast LOS ok: wall blocked the damage")

	# --- aim assist: acquisition, snap, disable ------------------------------
	for other in red_bots:
		if other != bot:
			other.set_physics_process(false)
			other.global_position = Vector3(34, 0.1, -34)
	player.respawn_at(Vector3(0, 0.1, 14), 0.0)
	player.spawn_protection = 0.0
	player.camera_rig.yaw = 0.0
	player.camera_rig.pitch = 0.0
	bot.respawn_at(Vector3(0.5, 0.1, 8), PI)
	bot.spawn_protection = 0.0
	SettingsStore.set_value("controls", "aim_assist", true, false)
	SettingsStore.set_value("controls", "aim_assist_strength", 1.0, false)
	await _wait_frames(6)
	if player.aim_assist_target() != bot:
		_fail("aim assist did not acquire the bot in front of the player")
	else:
		var aim_point := bot.global_position + Vector3.UP * 0.95
		var before_angle := AimAssist.angle_deg_between(player.camera_rig.aim_direction(),
			aim_point - player.camera_rig.aim_origin())
		player._apply_aim_assist_snap()
		var after_angle := AimAssist.angle_deg_between(player.camera_rig.aim_direction(),
			aim_point - player.camera_rig.aim_origin())
		if after_angle >= before_angle:
			_fail("aim assist snap did not reduce the aim error (%.2f -> %.2f)" % [before_angle, after_angle])
		else:
			print("aim assist ok: aim error %.2f -> %.2f degrees" % [before_angle, after_angle])
	SettingsStore.set_value("controls", "aim_assist", false, false)
	await _wait_frames(4)
	if player.aim_assist_target() != null:
		_fail("aim assist kept a target after being disabled")
	SettingsStore.set_value("controls", "aim_assist", true, false)
	SettingsStore.set_value("controls", "aim_assist_strength", 0.35, false)

	# --- no assist through a wall --------------------------------------------
	player.respawn_at(Vector3(-26.2, 0.1, 22), 0.0)
	player.spawn_protection = 0.0
	player.camera_rig.yaw = -PI * 0.5
	player.camera_rig.pitch = 0.0
	bot.respawn_at(Vector3(-22.5, 0.1, 22), -PI)
	bot.spawn_protection = 0.0
	await _wait_frames(6)
	if player.aim_assist_target() != null:
		_fail("aim assist acquired a target through a wall")

	# --- M10: audio bank, blob shadows, navmesh cache, tutorial overlay ------ -
	if Sfx == null:
		_fail("Sfx autoload is missing")
	else:
		if Sfx.sound_ids().size() < 15:
			_fail("sfx bank loaded %d sounds" % Sfx.sound_ids().size())
		else:
			print("sfx ok: %d sounds, ar1 -> %s" % [Sfx.sound_ids().size(), Sfx.weapon_sound_id("ar1")])
		Sfx.play_weapon("ar1", player.global_position)
		Sfx.play_ui("hit")

	await _wait_frames(4)
	var player_shadow := player.get_node_or_null("BlobShadow")
	if player_shadow == null:
		_fail("player has no blob shadow")
	elif not player_shadow.visible:
		_fail("player blob shadow is not visible on flat ground")
	else:
		print("blob shadow ok: player quad visible at %s" % str(player_shadow.global_position))
	if bot.get_node_or_null("BlobShadow") == null:
		_fail("bot has no blob shadow")

	var wrapper := Node3D.new()
	get_tree().root.add_child(wrapper)
	TestMap.build(wrapper, "yard")
	NavSetup.clear_cache()
	var first_region := NavSetup.build(wrapper, "yard", TestMap.GEOMETRY_VERSION)
	var first_polys := first_region.navigation_mesh.get_polygon_count()
	var first_bake_ms := NavSetup.last_bake_ms
	if NavSetup.last_used_cache:
		_fail("first navmesh build reported a cache hit")
	if first_polys == 0:
		_fail("cached navmesh build produced no polygons")
	first_region.queue_free()
	var second_region := NavSetup.build(wrapper, "yard", TestMap.GEOMETRY_VERSION)
	if not NavSetup.last_used_cache:
		_fail("second navmesh build did not use the cache")
	if second_region.navigation_mesh.get_polygon_count() != first_polys:
		_fail("cached navmesh polygons differ (%d vs %d)" % [
			second_region.navigation_mesh.get_polygon_count(), first_polys])
	print("navmesh cache ok: %d polys, first bake %.1f ms, second build cached" % [first_polys, first_bake_ms])
	wrapper.queue_free()

	var overlay := TutorialOverlay.new()
	match_node._hud.add_child(overlay)
	overlay.setup(player)
	if overlay._hint_label == null or overlay._hint_label.text == "":
		_fail("tutorial overlay showed no first hint")
	else:
		print("tutorial overlay ok: '%s'" % overlay._hint_label.text)
	overlay.queue_free()

	if not Game.last_result.is_empty():
		_fail("a result was produced before the kill limit")
	_finish()


func _finish() -> void:
	print("smoke test complete, %d failure(s)" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)
