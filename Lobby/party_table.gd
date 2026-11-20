class_name PartyTable
extends Node3D
## Lobby party table: one round table, 8 chairs, seated characters
## (blueprint section 3.5). LAN party members arrive with M5.

const SEAT_COUNT := Game.MAX_PARTY
const TABLE_RADIUS := 1.6
const SEAT_RADIUS := 2.6

var _seats: Array[Node3D] = []
var _characters: Dictionary = {}


func _ready() -> void:
	_build_table()
	_build_seats()


func set_members(members: Array) -> void:
	for key in _characters.keys():
		var node: Node3D = _characters[key]
		node.queue_free()
	_characters.clear()
	for i in mini(members.size(), SEAT_COUNT):
		seat_character(i, members[i])


func seat_character(seat_index: int, member: Dictionary) -> void:
	if seat_index < 0 or seat_index >= SEAT_COUNT:
		return
	var seat: Node3D = _seats[seat_index]
	var appearance: Dictionary = member.get("appearance", {}) if typeof(member.get("appearance", {})) == TYPE_DICTIONARY else {}
	var outfit := DataStore.get_outfit(str(member.get("outfitId", appearance.get("outfitId", "of_01"))))
	if outfit.is_empty():
		outfit = {"primary": "#5b6472", "secondary": "#3b434f", "hat": "#2b3139"}
	var skin := Color(str(member.get("skinColor", appearance.get("skinColor", "#d9a273"))))
	var visual := CharacterVisual.build(outfit, skin, Game.team_color(Game.TEAM_BLUE))
	seat.add_child(visual)
	visual.position = Vector3(0, 0.35, 0)
	visual.rotation.y = 0.0 if absf(seat.rotation.y) < 0.01 else seat.rotation.y + PI
	visual.add_child(CharacterVisual.name_tag(str(member.get("name", "Player"))))
	_characters[seat_index] = visual


func _build_table() -> void:
	var table_top := MeshInstance3D.new()
	var top_mesh := CylinderMesh.new()
	top_mesh.top_radius = TABLE_RADIUS
	top_mesh.bottom_radius = TABLE_RADIUS * 0.9
	top_mesh.height = 0.12
	top_mesh.radial_segments = 28
	table_top.mesh = top_mesh
	table_top.position = Vector3(0, 0.78, 0)
	table_top.material_override = _material(Color("#6b5a45"))
	add_child(table_top)

	var leg := MeshInstance3D.new()
	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = 0.24
	leg_mesh.bottom_radius = 0.32
	leg_mesh.height = 0.78
	leg_mesh.radial_segments = 14
	leg.mesh = leg_mesh
	leg.position = Vector3(0, 0.39, 0)
	leg.material_override = _material(Color("#4d4133"))
	add_child(leg)

	var glow := OmniLight3D.new()
	glow.position = Vector3(0, 2.6, 0)
	glow.light_energy = 1.3
	glow.omni_range = 8.0
	glow.shadow_enabled = false
	add_child(glow)


func _build_seats() -> void:
	for i in SEAT_COUNT:
		var angle := TAU * float(i) / float(SEAT_COUNT)
		var seat := Node3D.new()
		seat.position = Vector3(cos(angle) * SEAT_RADIUS, 0.0, sin(angle) * SEAT_RADIUS)
		seat.rotation.y = -angle + PI * 0.5
		add_child(seat)
		_seats.append(seat)

		var chair := MeshInstance3D.new()
		var chair_mesh := BoxMesh.new()
		chair_mesh.size = Vector3(0.6, 0.12, 0.6)
		chair.mesh = chair_mesh
		chair.position = Vector3(0, 0.42, 0)
		chair.material_override = _material(Color("#3d4650"))
		seat.add_child(chair)

		var back := MeshInstance3D.new()
		var back_mesh := BoxMesh.new()
		back_mesh.size = Vector3(0.6, 0.7, 0.1)
		back.mesh = back_mesh
		back.position = Vector3(0, 0.78, 0.3)
		back.material_override = _material(Color("#333b44"))
		seat.add_child(back)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material
