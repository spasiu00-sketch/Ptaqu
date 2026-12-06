class_name DebugTrasy
extends Node3D
## 3D NavMesh & Patrol Route Visualizer for Lowca.
## Driven by DebugMenu (F1 -> Route tab).

@export var enabled: bool = false
@export var log_interval: float = 0.0
@export var off_mesh_threshold: float = 1.0

const COL_OK := Color(0.2, 1.0, 0.3)
const COL_BAD := Color(1.0, 0.15, 0.1)
const COL_ROUTE := Color(0.55, 0.55, 0.55)
const COL_PATH := Color(1.0, 0.9, 0.1)
const COL_DIRECT := Color(0.1, 0.9, 1.0)
const COL_FACING := Color(1.0, 0.2, 1.0)
const COL_VELOCITY := Color(1.0, 1.0, 1.0)

var info_text: String = ""

var _enemy: Lowca
var _mesh: ImmediateMesh
var _mesh_instance: MeshInstance3D
var _log_timer: float = 0.0
var _search_timer: float = 0.0


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY

	_mesh = ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	mat.render_priority = 100

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = _mesh
	_mesh_instance.material_override = mat
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_instance.extra_cull_margin = 16384.0
	_mesh_instance.visible = false
	add_child(_mesh_instance)


func _find_enemy() -> void:
	_enemy = get_parent() as Lowca
	if _enemy == null:
		for node in get_tree().get_nodes_in_group("wrog"):
			if node is Lowca:
				_enemy = node as Lowca
				break


func _process(delta: float) -> void:
	if not enabled:
		if _mesh_instance.visible:
			_mesh_instance.visible = false
			_mesh.clear_surfaces()
		info_text = ""
		return
	_mesh_instance.visible = true

	if not is_instance_valid(_enemy):
		_enemy = null
		_search_timer -= delta
		if _search_timer <= 0.0:
			_search_timer = 1.0
			_find_enemy()
		_mesh.clear_surfaces()
		info_text = "No Lowca instance found (group 'wrog')"
		return

	var info := PackedStringArray()
	var issues := PackedStringArray()
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var pos := _enemy.global_position
	var state_idx := int(_enemy.get("_state"))
	var state_name: String = Lowca.State.keys()[state_idx]
	var nav_ready := bool(_enemy.get("_nav_ready"))
	var agent := _enemy.get("_agent") as NavigationAgent3D
	var map_rid: RID = agent.get_navigation_map() if agent != null else RID()

	# --- General State ---
	info.append("STATE: %s | Active: %s | Sees Player: %s | Alertness: %.2f" % [
		state_name, _enemy.aktywny, bool(_enemy.get("_can_see_player")), _enemy.czujnosc
	])
	if state_idx == Lowca.State.ASLEEP:
		info.append("  Asleep, wakes in %.0fs" % maxf(float(_enemy.get("_wake_delay")), 0.0))
	if not _enemy.visible:
		issues.append("Enemy is hidden (asleep or model invisible)")

	# --- NavMesh ---
	var region_count := NavigationServer3D.map_get_regions(map_rid).size() if map_rid.is_valid() else 0
	info.append("NAVMESH: %s | Regions: %d | Iteration: %d" % [
		"OK" if nav_ready else "MISSING", region_count,
		NavigationServer3D.map_get_iteration_id(map_rid) if map_rid.is_valid() else 0
	])
	if not nav_ready:
		issues.append("NavMesh unbaked -> enemy walks in straight lines through walls")

	# --- Patrol Route ---
	var route := _enemy.trasa
	var target: Vector3 = _enemy.get("_patrol_target")
	var has_target := bool(_enemy.get("_has_patrol_target"))
	var route_idx := int(_enemy.get("_route_idx"))

	if route == null or not is_instance_valid(route):
		info.append("ROUTE: Unassigned (random waypoint patrol)")
	else:
		var points := route.punkty()
		info.append("ROUTE: %s | Mode: %s | Points: %d | Index: %d" % [
			route.name, TrasaPatrolu.Tryb.keys()[route.tryb], points.size(), route_idx
		])
		if points.is_empty():
			issues.append("TrasaPatrolu has no Marker3D children")

		for i in points.size():
			var pt := points[i].global_position
			var color := COL_OK
			if map_rid.is_valid() and nav_ready:
				var closest := NavigationServer3D.map_get_closest_point(map_rid, pt)
				var dist := pt.distance_to(closest)
				if dist > off_mesh_threshold:
					color = COL_BAD
					issues.append("Point %d (%s) is %.1fm off NavMesh" % [i, points[i].name, dist])
			_draw_cross(pt, color, 0.4)
			if i == route_idx:
				_draw_cross(pt + Vector3.UP * 0.6, Color.WHITE, 0.25)
			if i + 1 < points.size():
				_draw_line(pt + Vector3.UP * 0.1, points[i + 1].global_position + Vector3.UP * 0.1, COL_ROUTE)

	# --- Active Target & Path ---
	var target_active := has_target or state_idx in [Lowca.State.INVESTIGATE, Lowca.State.CHASE, Lowca.State.SEARCH]
	if state_idx in [Lowca.State.INVESTIGATE, Lowca.State.CHASE]:
		target = _enemy.get("_last_known_pos")
	elif state_idx == Lowca.State.SEARCH:
		target = _enemy.get("_search_target")

	if target_active:
		var flat_dist := Vector2(target.x - pos.x, target.z - pos.z).length()
		info.append("TARGET: %.1f, %.1f, %.1f | Flat Dist: %.1fm | Dwell: %.1fs" % [
			target.x, target.y, target.z, flat_dist, float(_enemy.get("_wait_timer"))
		])
		_draw_line(pos + Vector3.UP * 0.2, target + Vector3.UP * 0.2, COL_DIRECT)
		_draw_cross(target, COL_DIRECT, 0.6)

		if nav_ready and map_rid.is_valid():
			var path := NavigationServer3D.map_get_path(map_rid, pos, target, true)
			if path.size() < 2:
				issues.append("No NavMesh path to target (unreachable or blocked)")
			else:
				info.append("PATH: %d waypoints" % path.size())
				for i in path.size() - 1:
					_draw_line(path[i] + Vector3.UP * 0.15, path[i + 1] + Vector3.UP * 0.15, COL_PATH)
	else:
		info.append("TARGET: None (dwelling at waypoint)")

	# --- Orientation vs Velocity ---
	var forward := -_enemy.global_transform.basis.z
	forward.y = 0.0
	_draw_line(pos + Vector3.UP, pos + Vector3.UP + forward.normalized() * 2.0, COL_FACING)

	var flat_vel := Vector3(_enemy.velocity.x, 0.0, _enemy.velocity.z)
	info.append("VELOCITY: %.2f m/s | Stuck Timer: %.1f / %.1fs" % [
		flat_vel.length(), float(_enemy.get("_stuck_timer")), _enemy.czas_zaklinowania
	])
	if flat_vel.length() > 0.3:
		_draw_line(pos + Vector3.UP * 1.2, pos + Vector3.UP * 1.2 + flat_vel.normalized() * 2.0, COL_VELOCITY)
		var angle_deg := rad_to_deg(forward.normalized().angle_to(flat_vel.normalized()))
		if angle_deg > 120.0:
			issues.append("Enemy moving backwards relative to model -> set model_obrot_y = 180")

	_mesh.surface_end()

	if issues.is_empty():
		info.append("ISSUES: None")
	else:
		info.append("ISSUES:")
		for issue in issues:
			info.append("  ! " + issue)
	info_text = "\n".join(info)

	if log_interval > 0.0:
		_log_timer -= delta
		if _log_timer <= 0.0:
			_log_timer = log_interval
			print("[debug_route] ", " | ".join(info))


func _draw_line(a: Vector3, b: Vector3, color: Color) -> void:
	_mesh.surface_set_color(color)
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_color(color)
	_mesh.surface_add_vertex(b)


func _draw_cross(p: Vector3, color: Color, radius: float) -> void:
	_draw_line(p - Vector3(radius, 0, 0), p + Vector3(radius, 0, 0), color)
	_draw_line(p - Vector3(0, 0, radius), p + Vector3(0, 0, radius), color)
	_draw_line(p, p + Vector3(0, radius * 2.0, 0), color)
