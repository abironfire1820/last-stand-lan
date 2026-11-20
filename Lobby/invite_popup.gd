class_name InvitePopup
extends PanelContainer
## Invite popup shown when a LAN player invites this device. Accept/Decline or
## let the timeout expire (declines automatically).

signal answered(accepted: bool, record: Dictionary, message_id: String)

var timeout_s := 15.0

var _left := 0.0
var _record: Dictionary = {}
var _message_id := ""
var _name_label: Label
var _timer_label: Label
var _answered := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.12, 0.16, 0.98)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(16)
	style.border_color = UIKit.ACCENT
	style.set_border_width_all(2)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size = Vector2(340, 150)
	set_process(false)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	box.add_child(UIKit.label("PARTY INVITE", 16, UIKit.ACCENT))
	_name_label = UIKit.label("", 18, UIKit.TEXT)
	box.add_child(_name_label)
	_timer_label = UIKit.label("", 13, UIKit.TEXT_DIM)
	box.add_child(_timer_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var accept := UIKit.button("ACCEPT", Vector2(140, 44), true)
	accept.pressed.connect(func() -> void: _answer(true))
	row.add_child(accept)
	var decline := UIKit.button("DECLINE", Vector2(140, 44))
	decline.pressed.connect(func() -> void: _answer(false))
	row.add_child(decline)


func show_invite(record: Dictionary, message_id: String, timeout_override: float = -1.0) -> void:
	_record = record
	_message_id = message_id
	timeout_s = timeout_override if timeout_override > 0.0 else timeout_s
	_left = timeout_s
	_answered = false
	_name_label.text = "%s  ·  %s" % [
		str(record.get("name", "Player")),
		str(record.get("partyId", "")) if str(record.get("partyId", "")) != "" else "new party"]
	_timer_label.text = "%d s to accept" % int(ceil(_left))
	visible = true
	set_process(true)


func _process(delta: float) -> void:
	if not visible:
		return
	_left -= delta
	_timer_label.text = "%d s to accept" % maxi(int(ceil(_left)), 0)
	if _left <= 0.0:
		_answer(false)


func _answer(accepted: bool) -> void:
	if _answered:
		return
	_answered = true
	visible = false
	set_process(false)
	answered.emit(accepted, _record, _message_id)
