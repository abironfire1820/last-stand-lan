class_name Hud
extends Control
## In-match HUD (blueprint section 9). Built in code; the Custom HUD editor (M9)
## will move these nodes into saved layouts.

signal pause_pressed
signal leave_match_requested
signal rematch_requested
signal edit_hud_requested

const FEED_MAX_ROWS := 5

var _player: Player = null
var _score_label: Label
var _health_bar: ProgressBar
var _health_label: Label
var _ammo_label: Label
var _weapon_label: Label
var _grenade_label: Label
var _respawn_label: Label
var _fps_label: Label
var _kill_feed: VBoxContainer
var _crosshair: Crosshair
var _minimap: Minimap
var _net_status: Label
var _notice: Label
var _damage_flash: ColorRect
var _result_panel: Control
var _result_box: VBoxContainer
var _pause_panel: Control
var _touch: Control
var _last_weapon := ""
var _last_ammo := ""
var _last_reloading := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	apply_hud_layout(HudLayouts.active_elements())


func setup(player: Player) -> void:
	_player = player
	if _minimap != null:
		_minimap.player = player
	player.health_changed.connect(_on_health_changed)
	player.weapon_changed.connect(_on_weapon_changed)
	player.hit_confirmed.connect(_on_hit_confirmed)
	player.damaged_by.connect(_on_damaged)
	player.grenades_changed.connect(_on_grenades_changed)
	player.died.connect(_on_player_died)
	player.respawned.connect(_on_player_respawned)
	_on_health_changed(player.health, Player.MAX_HEALTH)
	_on_weapon_changed(0, "", "", false)
	_on_grenades_changed(player.grenades)
	_crosshair.visible = true
	_fps_label.visible = bool(SettingsStore.get_value("graphics", "show_fps", false))


## First-match hint banner. Only offline matches call this, and only until the
## player clears or skips every hint (stored in settings).
func enable_tutorial(enabled: bool) -> void:
	if not enabled or _player == null:
		return
	if bool(SettingsStore.get_value("display", "tutorial_done", false)):
		return
	var overlay := TutorialOverlay.new()
	add_child(overlay)
	overlay.setup(_player)


func attach_touch_controls(touch: Control) -> void:
	_touch = touch
	add_child(touch)
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Keep gameplay controls beneath the pause/result overlays.
	move_child(touch, 0)
	apply_hud_layout(HudLayouts.active_elements())


## Element registry used by the HUD editor: id -> live Controls.
func layout_nodes() -> Dictionary:
	var nodes := {
		"health": [_health_bar],
		"ammo": [_ammo_label],
		"weapon_name": [_weapon_label],
		"grenade_label": [_grenade_label],
		"score": [_score_label],
		"kill_feed": [_kill_feed],
		"minimap": [_minimap],
	}
	if _touch != null and _touch.has_method("layout_nodes"):
		var touch_nodes: Dictionary = _touch.layout_nodes()
		for key in touch_nodes.keys():
			nodes[key] = touch_nodes[key]
	return nodes


func apply_hud_layout(layout: Dictionary) -> void:
	var viewport_size := size
	if viewport_size.x < 4.0 or viewport_size.y < 4.0:
		viewport_size = get_viewport_rect().size
	var nodes := layout_nodes()
	for id in layout.keys():
		var entry: Dictionary = layout[id]
		for control in nodes.get(id, []):
			if control != null and is_instance_valid(control):
				HudLayouts.apply_to_control(control, entry, viewport_size)


func set_score(blue: int, red: int, limit: int) -> void:
	_score_label.text = "BLUE  %d          RED  %d" % [blue, red]
	_score_label.tooltip_text = "First team to %d kills wins" % limit


func add_kill_feed(killer: String, victim: String, killer_color: Color) -> void:
	var row := Label.new()
	row.text = "%s  ›  %s" % [killer, victim]
	row.add_theme_font_size_override("font_size", 15)
	row.add_theme_color_override("font_color", killer_color)
	row.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_kill_feed.add_child(row)
	while _kill_feed.get_child_count() > FEED_MAX_ROWS:
		var oldest := _kill_feed.get_child(0)
		_kill_feed.remove_child(oldest)
		oldest.queue_free()
	var tween := create_tween()
	tween.tween_interval(4.0)
	tween.tween_property(row, "modulate:a", 0.0, 0.6)
	tween.tween_callback(row.queue_free)


func show_respawn(seconds_left: float) -> void:
	_respawn_label.visible = true
	_respawn_label.text = "RESPAWNING IN %.0f" % maxf(ceilf(seconds_left), 0.0)


func hide_respawn() -> void:
	_respawn_label.visible = false


func show_result(result: Dictionary) -> void:
	_result_panel.visible = true
	for child in _result_box.get_children():
		child.queue_free()

	var local_team := int(result.get("local_team", 0))
	var winner := int(result.get("winner_team", 0))
	var victory := local_team == winner
	var banner := UIKit.label("VICTORY" if victory else "DEFEAT", 44,
		Game.team_color(winner).lightened(0.15))
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_box.add_child(banner)

	var score := UIKit.label(
		"Blue %d   —   Red %d" % [int(result.get("score_blue", 0)), int(result.get("score_red", 0))],
		22, UIKit.TEXT)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_box.add_child(score)
	_result_box.add_child(UIKit.spacer(10))

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 18)
	for title in ["PLAYER", "TEAM", "KILLS", "DEATHS", "DAMAGE"]:
		var cell := UIKit.label(title, 14, UIKit.TEXT_DIM)
		cell.custom_minimum_size = Vector2(150 if title == "PLAYER" else 80, 0)
		header.add_child(cell)
	_result_box.add_child(header)

	for entry in result.get("players", []):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		var mvp := str(entry.get("id", "")) == str(result.get("mvp_id", ""))
		var name_text := str(entry.get("name", "?"))
		if mvp:
			name_text = "★ " + name_text
		var cells := [
			[name_text, 150],
			["BOT" if bool(entry.get("bot", false)) else Game.team_name(int(entry.get("team", 0))), 80],
			[str(int(entry.get("kills", 0))), 80],
			[str(int(entry.get("deaths", 0))), 80],
			["%d" % int(entry.get("damage", 0)), 80],
		]
		for cell_data in cells:
			var cell := UIKit.label(str(cell_data[0]), 16,
				Game.team_color(int(entry.get("team", 0))) if cell_data[0] in ["Blue", "Red"] else UIKit.TEXT)
			cell.custom_minimum_size = Vector2(float(cell_data[1]), 0)
			row.add_child(cell)
		_result_box.add_child(row)

	_result_box.add_child(UIKit.spacer(14))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 14)
	var lobby_button := UIKit.button("BACK TO LOBBY", Vector2(200, 52), true)
	lobby_button.pressed.connect(func() -> void: leave_match_requested.emit())
	buttons.add_child(lobby_button)
	var rematch := UIKit.button("REMATCH", Vector2(170, 52))
	rematch.pressed.connect(func() -> void: rematch_requested.emit())
	buttons.add_child(rematch)
	_result_box.add_child(buttons)

	if _touch != null:
		_touch.visible = false
	_crosshair.visible = false


func toggle_pause() -> void:
	_pause_panel.visible = not _pause_panel.visible


func hide_pause() -> void:
	_pause_panel.visible = false


func show_pause() -> void:
	_pause_panel.visible = true


func is_paused() -> bool:
	return _pause_panel.visible


func _process(_delta: float) -> void:
	if _fps_label.visible:
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if _player != null and _player.cooking:
		_grenade_label.text = "COOKING  %.1f" % _player.cook_remaining()
		_grenade_label.add_theme_color_override("font_color", Color("#ffd166"))


func _on_health_changed(current: float, maximum: float) -> void:
	_health_bar.max_value = maximum
	_health_bar.value = current
	_health_label.text = "%d" % int(ceilf(maxf(current, 0.0)))
	var ratio := current / maxf(maximum, 1.0)
	var fill := _health_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill != null:
		fill.bg_color = Color("#5fbf6a").lerp(Color("#f5533f"), clampf(1.0 - ratio, 0.0, 1.0))


func _on_weapon_changed(_slot: int, weapon_name: String, ammo_text: String, reloading: bool) -> void:
	var shown_ammo := "RELOADING" if reloading else ammo_text
	if weapon_name == _last_weapon and shown_ammo == _last_ammo and reloading == _last_reloading:
		return
	_last_weapon = weapon_name
	_last_ammo = shown_ammo
	_last_reloading = reloading
	_weapon_label.text = weapon_name if weapon_name != "" else "—"
	_ammo_label.text = shown_ammo
	_ammo_label.add_theme_color_override("font_color", UIKit.TEXT_DIM if reloading else UIKit.TEXT)


func _on_grenades_changed(current: int) -> void:
	_grenade_label.text = "FRAG  ×  %d" % current
	_grenade_label.add_theme_color_override("font_color", UIKit.TEXT if current > 0 else UIKit.TEXT_DIM)


func _on_hit_confirmed(zone: String, damage: int) -> void:
	_crosshair.flash_hit(zone == DamageModel.ZONE_HEAD)
	Sfx.play_ui("headshot" if zone == DamageModel.ZONE_HEAD else "hit")
	if bool(SettingsStore.get_value("display", "damage_numbers", true)):
		_spawn_damage_number(damage, zone == DamageModel.ZONE_HEAD)


func _on_damaged(_attacker: Node, _amount: int, _direction: Vector3) -> void:
	_damage_flash.modulate.a = 0.35
	var tween := create_tween()
	tween.tween_property(_damage_flash, "modulate:a", 0.0, 0.45)


func _on_player_died(_victim: Player, _attacker: Node) -> void:
	_crosshair.visible = false


func _on_player_respawned() -> void:
	_crosshair.visible = true
	hide_respawn()


func _spawn_damage_number(damage: int, headshot: bool) -> void:
	var label := UIKit.label(("★ %d" % damage) if headshot else str(damage), 20,
		Color("#ffd166") if headshot else UIKit.TEXT)
	label.position = size * 0.5 + Vector2(randf_range(-30, 30), -60)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 45.0, 0.6)
	tween.tween_property(label, "modulate:a", 0.0, 0.6)
	tween.chain().tween_callback(label.queue_free)


func _build() -> void:
	_health_bar = ProgressBar.new()
	_health_bar.show_percentage = false
	_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_health_bar.custom_minimum_size = Vector2(230, 18)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.08, 0.75)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#5fbf6a")
	fill.set_corner_radius_all(4)
	_health_bar.add_theme_stylebox_override("background", bg)
	_health_bar.add_theme_stylebox_override("fill", fill)
	add_child(_health_bar)
	_anchor(_health_bar, Vector2(0, 1), Rect2(26, -78, 230, 18))

	_health_label = UIKit.label("100", 26)
	_health_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_health_bar.add_child(_health_label)
	_health_label.position = Vector2(238, -8)
	_health_label.size = Vector2(80, 30)

	_score_label = UIKit.label("BLUE  0          RED  0", 22)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_score_label)
	_anchor(_score_label, Vector2(0.5, 0), Rect2(-260, 12, 520, 32))

	_kill_feed = VBoxContainer.new()
	_kill_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kill_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(_kill_feed)
	_anchor(_kill_feed, Vector2(1, 0), Rect2(-360, 56, 340, 160))

	_ammo_label = UIKit.label("30 / 120", 28)
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_ammo_label)
	_anchor(_ammo_label, Vector2(1, 1), Rect2(-260, -92, 230, 36))

	_weapon_label = UIKit.label("—", 17, UIKit.TEXT_DIM)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_weapon_label)
	_anchor(_weapon_label, Vector2(1, 1), Rect2(-260, -116, 230, 24))

	_grenade_label = UIKit.label("FRAG  ×  2", 15, UIKit.TEXT_DIM)
	_grenade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_grenade_label)
	_anchor(_grenade_label, Vector2(1, 1), Rect2(-260, -146, 230, 24))

	_respawn_label = UIKit.label("RESPAWNING IN 3", 30, Color("#ffd166"))
	_respawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_respawn_label.visible = false
	add_child(_respawn_label)
	_anchor(_respawn_label, Vector2(0.5, 0.5), Rect2(-260, 40, 520, 44))

	_fps_label = UIKit.label("60 FPS", 14, UIKit.TEXT_DIM)
	_fps_label.visible = false
	add_child(_fps_label)
	_anchor(_fps_label, Vector2(0, 0), Rect2(18, 14, 100, 20))

	_minimap = Minimap.new()
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_minimap)

	_net_status = UIKit.label("", 13, UIKit.TEXT_DIM)
	_net_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_net_status)
	_anchor(_net_status, Vector2(0, 0), Rect2(18, 60, 460, 20))

	_notice = UIKit.label("", 26, Color("#ffd166"))
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.visible = false
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_notice)
	_anchor(_notice, Vector2(0.5, 0.5), Rect2(-460, -150, 920, 60))

	_crosshair = Crosshair.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.visible = false

	_damage_flash = ColorRect.new()
	_damage_flash.color = Color(0.8, 0.1, 0.1, 1.0)
	_damage_flash.modulate.a = 0.0
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_damage_flash)
	_damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)

	_build_pause_panel()
	_build_result_panel()


func _build_pause_panel() -> void:
	_pause_panel = ColorRect.new()
	(_pause_panel as ColorRect).color = Color(0.02, 0.03, 0.04, 0.65)
	_pause_panel.visible = false
	_pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_panel)
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	_pause_panel.add_child(center)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)
	var title := UIKit.label("PAUSED", 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var resume := UIKit.button("RESUME", Vector2(260, 54), true)
	resume.pressed.connect(func() -> void:
		_pause_panel.visible = false
		get_tree().paused = false)
	box.add_child(resume)
	var edit := UIKit.button("EDIT HUD", Vector2(260, 54))
	edit.pressed.connect(func() -> void: edit_hud_requested.emit())
	box.add_child(edit)
	var leave := UIKit.button("LEAVE MATCH", Vector2(260, 54))
	leave.pressed.connect(func() -> void: leave_match_requested.emit())
	box.add_child(leave)


func _build_result_panel() -> void:
	_result_panel = ColorRect.new()
	(_result_panel as ColorRect).color = Color(0.02, 0.03, 0.04, 0.82)
	_result_panel.visible = false
	_result_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	_result_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_result_panel)
	_result_panel.set_anchors_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	_result_panel.add_child(center)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	var frame := UIKit.panel(center, Vector2(760, 0))
	_result_box = VBoxContainer.new()
	_result_box.add_theme_constant_override("separation", 8)
	frame.add_child(_result_box)


func set_network_status(text: String) -> void:
	if _net_status != null:
		_net_status.text = text


func show_notice(text: String) -> void:
	if _notice == null:
		return
	_notice.text = text
	_notice.visible = true


func hide_notice() -> void:
	if _notice != null:
		_notice.visible = false


func _anchor(node: Control, anchor: Vector2, rect: Rect2) -> void:
	node.anchor_left = anchor.x
	node.anchor_right = anchor.x
	node.anchor_top = anchor.y
	node.anchor_bottom = anchor.y
	node.offset_left = rect.position.x
	node.offset_top = rect.position.y
	node.offset_right = rect.position.x + rect.size.x
	node.offset_bottom = rect.position.y + rect.size.y


class Minimap extends Control:
	## Top-down radar of the local player and teammates. Enemies are not drawn
	## unless they are already visible, so the minimap never leaks information.
	var player: Player = null
	var view_m := 50.0

	var _redraw := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _process(delta: float) -> void:
		_redraw -= delta
		if _redraw <= 0.0:
			_redraw = 0.15
			queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.04, 0.06, 0.08, 0.55), true)
		draw_rect(rect, Color(1, 1, 1, 0.16), false, 1.0)
		if player == null or not is_instance_valid(player):
			return
		var centre := size * 0.5
		draw_line(Vector2(centre.x, 0), Vector2(centre.x, size.y), Color(1, 1, 1, 0.08), 1.0)
		draw_line(Vector2(0, centre.y), Vector2(size.x, centre.y), Color(1, 1, 1, 0.08), 1.0)
		var scale := minf(size.x, size.y) / maxf(view_m, 1.0)
		var tree := get_tree()
		if tree != null:
			for node in tree.get_nodes_in_group("damageable"):
				if node == player or not (node is Node3D):
					continue
				if not bool(node.get("alive")) or int(node.get("team")) != player.team:
					continue
				var relative: Vector3 = (node as Node3D).global_position - player.global_position
				var point := centre + Vector2(relative.x, relative.z) * scale
				if rect.has_point(point):
					draw_circle(point, 3.0, Color(0.35, 0.70, 1.0, 0.9))
		var forward := Vector3(-sin(player.camera_rig.yaw), 0.0, -cos(player.camera_rig.yaw))
		var tip := centre + Vector2(forward.x, forward.z) * 8.0
		var left := centre + Vector2(-forward.z, forward.x) * 4.0
		var right := centre + Vector2(forward.z, -forward.x) * 4.0
		var back := centre - Vector2(forward.x, forward.z) * 3.0
		draw_colored_polygon(PackedVector2Array([tip, left, back, right]), Color(0.95, 0.97, 1.0, 1.0))


class Crosshair extends Control:
	var gap := 7.0
	var length := 13.0
	var color := Color(0.95, 0.97, 1.0)
	var _hit_time := 0.0
	var _headshot := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(true)

	func flash_hit(headshot: bool) -> void:
		_hit_time = 0.16
		_headshot = headshot
		queue_redraw()

	func _process(delta: float) -> void:
		if _hit_time > 0.0:
			_hit_time -= delta
			queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var marker_color := Color("#ffd166") if _headshot else color
		for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(center + direction * gap, center + direction * (gap + length), color, 2.0)
		draw_circle(center, 1.8, color)
		if _hit_time > 0.0:
			for direction in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var start: Vector2 = center + direction * 9.0
				draw_line(start, start + direction * 7.0, marker_color, 2.4)
