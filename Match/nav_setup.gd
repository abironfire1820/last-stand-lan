class_name NavSetup
extends RefCounted
## Builds and bakes the arena NavigationMesh (M3) and caches the bake on disk
## (M10). The map is procedural, so the mesh is baked from live geometry; the
## first bake of a map is saved to user:// and later matches load it instead of
## spending ~100-400 ms in a synchronous bake at spawn.
##
## Cache invalidation is explicit: bump CACHE_VERSION when the NavigationMesh
## settings change, and TestMap.GEOMETRY_VERSION when the arena geometry changes.

const CELL_SIZE := 0.5
const AGENT_RADIUS := 0.45
const AGENT_HEIGHT := 1.7
const AGENT_MAX_CLIMB := 0.4
const AGENT_MAX_SLOPE := 40.0
const NAV_SOURCE_GROUP := "nav_source"

const CACHE_VERSION := 1
const CACHE_DIR := "user://navcache"

## Written by the last build() call — used by the smoke test and PLAN evidence.
static var last_used_cache := false
static var last_bake_ms := 0.0
static var last_polygon_count := 0
static var last_cache_path := ""
static var cache_write_enabled := true


static func build(root: Node3D, map_id: String = "yard", geometry_version: int = 1) -> NavigationRegion3D:
	var region := NavigationRegion3D.new()
	region.name = "Navigation"
	last_used_cache = false
	last_bake_ms = 0.0
	last_polygon_count = 0
	last_cache_path = cache_path(map_id, geometry_version)

	var cached := _load_cache(last_cache_path)
	if cached != null:
		region.navigation_mesh = cached
		last_used_cache = true
		last_polygon_count = cached.get_polygon_count()
		root.add_child(region)
		return region

	var mesh := _make_mesh()
	region.navigation_mesh = mesh
	root.add_child(region)
	# Synchronous bake: the arena is small (~80x80 m) and this keeps the first
	# frames deterministic. Bots steer directly until the map is available.
	var started := Time.get_ticks_usec()
	region.bake_navigation_mesh(false)
	last_bake_ms = float(Time.get_ticks_usec() - started) / 1000.0
	last_polygon_count = mesh.get_polygon_count()
	if last_polygon_count > 0:
		_save_cache(last_cache_path, mesh)
	return region


## Cache path for a map. Includes the geometry version so a changed arena never
## reuses stale walkable polygons.
static func cache_path(map_id: String, geometry_version: int = 1) -> String:
	var safe := ""
	for i in map_id.length():
		var ch := map_id.substr(i, 1).to_lower()
		if ch >= "a" and ch <= "z" or ch >= "0" and ch <= "9" or ch == "_":
			safe += ch
		else:
			safe += "_"
	if safe.is_empty():
		safe = "map"
	return "%s/%s_g%d_n%d.res" % [CACHE_DIR, safe, geometry_version, CACHE_VERSION]


static func clear_cache() -> int:
	var dir := DirAccess.open(CACHE_DIR)
	if dir == null:
		return 0
	var removed := 0
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".res"):
			if dir.remove(entry) == OK:
				removed += 1
		entry = dir.get_next()
	dir.list_dir_end()
	return removed


static func _make_mesh() -> NavigationMesh:
	var mesh := NavigationMesh.new()
	mesh.cell_size = CELL_SIZE
	mesh.cell_height = 0.25
	mesh.agent_radius = AGENT_RADIUS
	mesh.agent_height = AGENT_HEIGHT
	mesh.agent_max_climb = AGENT_MAX_CLIMB
	mesh.agent_max_slope = AGENT_MAX_SLOPE
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_MESH_INSTANCES
	# Group-based sourcing is independent of where the region sits in the tree;
	# TestMap puts every static body in NAV_SOURCE_GROUP.
	mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	mesh.geometry_source_group_name = NAV_SOURCE_GROUP
	mesh.filter_walkable_low_height_spans = true
	return mesh


static func _load_cache(path: String) -> NavigationMesh:
	# FileAccess (not ResourceLoader.exists): the latter also reports true for a
	# resource still held in the in-process ResourceCache after its file is gone.
	if not FileAccess.file_exists(path):
		return null
	var mesh := load(path) as NavigationMesh
	if mesh == null or mesh.get_polygon_count() == 0:
		return null
	return mesh


static func _save_cache(path: String, mesh: NavigationMesh) -> void:
	if not cache_write_enabled:
		return
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var error := ResourceSaver.save(mesh, path)
	if error != OK:
		push_warning("NavSetup: could not save navmesh cache (%s)" % error_string(error))
