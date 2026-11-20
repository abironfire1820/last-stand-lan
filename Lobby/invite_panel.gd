class_name InvitePanel
extends PanelContainer
## LAN player list (blueprint 3.4). Rows come from LanPresence; the + button is
## disabled for yourself, party members, full parties and players in a match.
## A manual IP field is the fallback when the router blocks broadcast.

signal invite_requested(player_id: String)
signal manual_peer_requested(address: String)

var _list: VBoxContainer
var _status: Label
var _manual: LineEdit
var _hint: Label


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.15, 0.94)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	_build()


func _build() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	box.add_child(UIKit.label("LAN PLAYERS", 16, UIKit.ACCENT))
	_status = UIKit.label("Scanning…", 12, UIKit.TEXT_DIM)
	box.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 170)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)

	var manual_row := HBoxContainer.new()
	manual_row.add_theme_constant_override("separation", 6)
	box.add_child(manual_row)
	_manual = LineEdit.new()
	_manual.placeholder_text = "Host IP (blocked Wi-Fi)"
	_manual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_manual.custom_minimum_size = Vector2(0, 34)
	manual_row.add_child(_manual)
	var add := UIKit.button("ADD", Vector2(62, 34))
	add.pressed.connect(_submit_manual)
	manual_row.add_child(add)
	_manual.text_submitted.connect(func(_text: String) -> void: _submit_manual())

	_hint = UIKit.label("Same Wi-Fi or one phone's hotspot. If nobody appears, the router may block device-to-device traffic — add the host IP above.", 11, UIKit.TEXT_DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_hint)
	set_presence([], [])


func _submit_manual() -> void:
	var address := _manual.text.strip_edges()
	if address.is_empty():
		return
	manual_peer_requested.emit(address)


## rows: [{playerId, name, state, partyId, ...}]
## blocked_ids: players that cannot be invited (self or already in this party).
func set_presence(rows: Array, blocked_ids: Array = []) -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
	var visible_rows := 0
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		visible_rows += 1
		var entry := HBoxContainer.new()
		entry.add_theme_constant_override("separation", 8)

		var name_label := UIKit.label(str(row.get("name", "?")), 14, UIKit.TEXT)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		entry.add_child(name_label)

		var state_text := str(row.get("state", "lobby")).capitalize()
		var in_party := str(row.get("playerId", "")) in blocked_ids
		if in_party:
			state_text = "Party"
		var state_label := UIKit.label(state_text, 11, UIKit.TEXT_DIM)
		entry.add_child(state_label)

		var add_button := UIKit.button("+", Vector2(38, 32))
		var blocked := in_party or str(row.get("state", "lobby")) == "match"
		add_button.disabled = blocked
		var target_id := str(row.get("playerId", ""))
		add_button.pressed.connect(func() -> void: invite_requested.emit(target_id))
		entry.add_child(add_button)
		_list.add_child(entry)

	if visible_rows == 0:
		_status.text = "No one discovered yet"
		var empty := UIKit.label("Connect all phones to the same Wi-Fi\nor one phone's hotspot.", 12, UIKit.TEXT_DIM)
		_list.add_child(empty)
	else:
		_status.text = "%d player(s) on LAN" % visible_rows


func set_note(text: String) -> void:
	if _hint != null:
		_hint.text = text
