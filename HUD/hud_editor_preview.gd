extends Node3D
## Standalone Custom HUD editor preview, reachable from Settings. Shows the live
## HUD and touch controls over a simple area so layouts can be edited outside a
## match. Back/close returns to the lobby.

var _hud: Hud
var _editor: HudEditor


func _ready() -> void:
	_build_world()
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_hud = Hud.new()
	layer.add_child(_hud)
	var touch := TouchControls.new()
	_hud.attach_touch_controls(touch)
	_editor = HudEditor.new()
	_hud.add_child(_editor)
	_editor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_editor.closed.connect(func() -> void: SceneFlow.goto_lobby())


func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.30, 0.36, 0.42)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.7, 0.75, 0.8)
	environment.ambient_light_energy = 1.0
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var camera := Camera3D.new()
	camera.position = Vector3(0, 6, 14)
	camera.rotation_degrees = Vector3(-20, 0, 0)
	camera.fov = 70.0
	camera.current = true
	add_child(camera)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.35, 0.40, 0.34)
	material.roughness = 1.0
	floor_mesh.material_override = material
	add_child(floor_mesh)

	for i in 4:
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(2.0, 2.4, 2.0)
		box.mesh = mesh
		box.position = Vector3(-6.0 + float(i) * 4.0, 1.2, -4.0)
		var box_material := StandardMaterial3D.new()
		box_material.albedo_color = Color(0.52, 0.48, 0.40)
		box_material.roughness = 1.0
		box.material_override = box_material
		add_child(box)
