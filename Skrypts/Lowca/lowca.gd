class_name Lowca
extends Entity3D
## Stalker Enemy AI: patrols routes/waypoints, hears player movement & world noise (Halas),
## spots the player via vision cone, chases, searches, attacks, pushes unlocked doors,
## and can be temporarily stunned by the player's flashlight.

enum State { ASLEEP, PATROL, INVESTIGATE, CHASE, SEARCH, ATTACK, COOLDOWN, STUNNED }

const AudioLoop := preload("res://Skrypts/MENU/audio_loop.gd")

@export_group("General")
@export var aktywny: bool = true
@export var opoznienie_startu: float = 25.0
@export var trasa: TrasaPatrolu
@export var punkty_patrolu: Array[Node3D] = []
@export var model: Node3D
@export var model_obrot_y: float = 0.0
@export_range(0.0, 1.0, 0.05) var sklonnosc_do_gracza: float = 0.3

@export_group("Movement")
@export var predkosc_patrolu: float = 1.6
@export var predkosc_sledzenia: float = 2.4
@export var predkosc_poscigu: float = 4.6
@export var przyspieszenie: float = 14.0
@export var predkosc_obrotu: float = 6.0
@export var czas_zaklinowania: float = 4.0

@export_group("Vision")
@export var zasieg_wzroku: float = 10.0
@export var zasieg_z_latarka: float = 20.0
@export var mnoznik_kucania: float = 0.5
@export var kat_widzenia: float = 110.0
@export var wysokosc_oczu: float = 1.6
@export var czas_wykrycia: float = 0.6

@export_group("Hearing")
@export var zasieg_sprint: float = 16.0
@export var zasieg_chod: float = 8.0
@export var zasieg_kucanie: float = 2.5
@export_range(0.1, 1.0, 0.05) var tlumienie_scian: float = 0.6

@export_group("Chase & Attack")
@export var czas_zgubienia: float = 6.0
@export var czas_szukania: float = 12.0
@export var zasieg_ataku: float = 1.4
@export var opoznienie_ciosu: float = 0.45
@export var czas_ataku: float = 1.0
@export var obrazenia: float = 30.0
@export var odpoczynek_po_ataku: float = 3.5
@export var sanity_za_wykrycie: float = 8.0
@export var sanity_za_cios: float = 10.0

@export_group("Flashlight Stun")
@export var oslepianie_latarka: bool = true
@export var czas_do_oglusz: float = 1.5
@export var czas_ogluszenia: float = 3.0
@export var zasieg_oslepiania: float = 10.0
@export var kat_oslepiania: float = 22.0

@export_group("Teleport")
@export var teleport_gdy_daleko: bool = true
@export var dystans_teleportu: float = 40.0
@export var czas_poza_kadrem: float = 15.0
@export var teleport_min: float = 18.0
@export var teleport_max: float = 35.0

@export_group("Animations")
@export var anim_idle: StringName = &"idle"
@export var anim_chod: StringName = &"walk"
@export var anim_bieg: StringName = &"run"
@export var anim_atak: StringName = &"attack"
@export var anim_blend: float = 0.2

@export_group("Audio")
@export var dzwiek_ambient: AudioStream
@export var dzwiek_wykrycia: AudioStream
@export var dzwiek_utraty: AudioStream
@export var dzwiek_ataku: AudioStream
@export var dzwiek_ogluszenia: AudioStream
@export var glosnosc_db: float = 0.0
@export var unit_size: float = 8.0
@export var max_dystans_dzwieku: float = 35.0

@export_group("Debug")
@export var tryb_testowy: bool = true
@export var klawisz_testowy: Key = KEY_F9
@export var debug_stan: bool = false

# Public state referenced externally
var gracz: Gracz
var czujnosc: float = 0.0

var _camera: Camera3D
var _state: State = State.ASLEEP
var _state_timer: float = 0.0
var _agent: NavigationAgent3D
var _nav_ready: bool = false
var _nav_check_timer: float = 0.0
var _repath_timer: float = 0.0

var _can_see_player: bool = false
var _has_los: bool = false
var _dist_to_player: float = 999.0
var _last_known_pos: Vector3 = Vector3.ZERO
var _time_without_sight: float = 0.0
var _wait_timer: float = 0.0
var _patrol_target: Vector3 = Vector3.ZERO
var _has_patrol_target: bool = false
var _patrol_target_timer: float = 0.0
var _search_target: Vector3 = Vector3.ZERO
var _attack_dealt: bool = false
var _wake_delay: float = 0.0
var _find_player_timer: float = 0.0
var _hearing_cooldown: float = 0.0
var _blind_accum: float = 0.0
var _blind_immunity: float = 0.0
var _far_offscreen_timer: float = 0.0

# Patrol route state
var _route_idx: int = -1
var _route_dir: int = 1
var _dwell_yaw: float = 0.0
var _dwell_scan_angle: float = 0.0
var _dwell_scan_timer: float = 0.0

# Stuck detection
var _wants_to_move: bool = false
var _last_progress_pos: Vector3 = Vector3.ZERO
var _stuck_timer: float = 0.0

var _anim: AnimationPlayer
var _current_anim: StringName = &""
var _anim_cache: Dictionary = {}
var _sfx_player: AudioStreamPlayer3D
var _step_player: AudioStreamPlayer3D
var _ambient_player: AudioStreamPlayer3D
var _sanity: Poczytalnosc


func _on_entity_ready() -> void:
	step_distance = 1.6
	add_to_group("wrog")
	collision_layer = 0
	collision_mask = world_collision_mask

	_agent = NavigationAgent3D.new()
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.9
	_agent.radius = 0.4
	add_child(_agent)

	_setup_model()
	_setup_audio()
	visible = false
	_wake_delay = opoznienie_startu
	_find_player.call_deferred()


func _setup_model() -> void:
	if model == null:
		for child in get_children():
			if child is Node3D and not (child is CollisionShape3D) and not (child is CollisionPolygon3D):
				model = child as Node3D
				break
	if model != null:
		model.rotation.y += deg_to_rad(model_obrot_y)

	var search_root: Node = model if model != null else self
	var players := search_root.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		_anim = players[0] as AnimationPlayer
	else:
		push_warning("Lowca: model lacks an AnimationPlayer; enemy will not animate.")


func _find_player() -> void:
	var root: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	for node in root.find_children("*", "CharacterBody3D", true, false):
		if node is Gracz:
			gracz = node as Gracz
			break
	if gracz == null:
		return

	_camera = gracz.camera
	_ray_exclusions = [get_rid(), gracz.get_rid()]
	add_collision_exception_with(gracz)
	_validate_navigation()


# ---------- Public API (Preserved for External Callers) ----------

func obudz() -> void:
	if _state != State.ASLEEP:
		return
	visible = true
	collision_layer = 2
	_set_state(State.PATROL)
	if _ambient_player != null and not _ambient_player.playing:
		_ambient_player.play()


func uspij() -> void:
	_set_state(State.ASLEEP)
	_wake_delay = INF
	visible = false
	collision_layer = 0
	velocity = Vector3.ZERO
	if _ambient_player != null:
		_ambient_player.stop()


func wymus_poscig() -> void:
	if gracz == null:
		return
	obudz()
	_last_known_pos = gracz.global_position
	_start_chase()


func uslysz(poz: Vector3, promien: float) -> void:
	if _state == State.ASLEEP:
		return
	var dist := global_position.distance_to(poz)
	if dist > promien:
		return
	if dist > promien * tlumienie_scian and not _can_sound_reach(poz):
		return
	_on_noise_heard(poz)


func zagrozenie() -> float:
	if _state == State.ASLEEP or gracz == null:
		return 0.0
	if _state == State.CHASE:
		return clampf(1.0 - _dist_to_player / 30.0, 0.35, 1.0)
	if _can_see_player:
		return 0.5
	if _dist_to_player < 8.0:
		return 0.15
	return 0.0


# ---------- Input & Main Loop ----------

func _unhandled_input(event: InputEvent) -> void:
	if tryb_testowy and OS.is_debug_build() and event is InputEventKey \
			and event.pressed and not event.echo and event.physical_keycode == klawisz_testowy:
		wymus_poscig()


func _physics_process(delta: float) -> void:
	if gracz == null:
		_find_player_timer -= delta
		if _find_player_timer <= 0.0:
			_find_player_timer = 1.0
			_find_player()
		return

	if _state == State.ASLEEP:
		if aktywny:
			_wake_delay -= delta
			if _wake_delay <= 0.0:
				obudz()
		return

	if not aktywny or gracz.is_dead():
		stop_horizontal(przyspieszenie * 1.5, delta)
		apply_gravity(delta, true)
		step_entity_physics(delta)
		_update_animation()
		return

	_nav_check_timer -= delta
	if _nav_check_timer <= 0.0:
		_nav_check_timer = 2.0
		_validate_navigation()

	apply_gravity(delta, true)
	_state_timer += delta
	_update_senses(delta)
	_update_flashlight_stun(delta)
	_update_hearing(delta)
	_update_alertness(delta)

	_wants_to_move = false
	match _state:
		State.PATROL:
			_process_patrol(delta)
		State.INVESTIGATE:
			_process_investigate(delta)
		State.CHASE:
			_process_chase(delta)
		State.SEARCH:
			_process_search(delta)
		State.ATTACK:
			_process_attack(delta)
		State.COOLDOWN:
			_process_cooldown(delta)
		State.STUNNED:
			_process_stunned(delta)

	if _state == State.PATROL or _state == State.SEARCH:
		_check_far_teleport(delta)

	step_entity_physics(delta)
	_update_animation()
	_check_stuck_progress(delta)


func _on_slide_collision(_collision: KinematicCollision3D, collider: Object) -> void:
	var door := collider as InteraktywnyZawias
	if door != null:
		door.popchnij(3.0)


func _play_footstep() -> void:
	if footstep_sounds.is_empty():
		return
	_step_player.stream = footstep_sounds.pick_random()
	_step_player.pitch_scale = randf_range(0.9, 1.1)
	_step_player.play()


func _check_stuck_progress(delta: float) -> void:
	if not _wants_to_move:
		_stuck_timer = 0.0
		_last_progress_pos = global_position
		return
	if global_position.distance_to(_last_progress_pos) > 0.6:
		_last_progress_pos = global_position
		_stuck_timer = 0.0
		return

	_stuck_timer += delta
	if _stuck_timer < maxf(czas_zaklinowania, 0.5):
		return

	_stuck_timer = 0.0
	_last_progress_pos = global_position
	if debug_stan:
		print("[lowca] stuck in state ", State.keys()[_state], ", picking new target")

	match _state:
		State.PATROL:
			_has_patrol_target = false
			_wait_timer = 0.0
		State.INVESTIGATE, State.SEARCH:
			_set_state(State.PATROL)


# ---------- State Machine ----------

func _set_state(new_state: State) -> void:
	if new_state == _state:
		return
	_state = new_state
	_state_timer = 0.0
	_attack_dealt = false
	_wait_timer = 0.0
	_time_without_sight = 0.0
	_repath_timer = 0.0
	_stuck_timer = 0.0
	_current_anim = &""

	if new_state == State.SEARCH:
		_search_target = _last_known_pos
	elif new_state == State.PATROL:
		_has_patrol_target = false
		_route_idx = -1

	if debug_stan:
		print("[lowca] state: ", State.keys()[new_state])


func _start_chase() -> void:
	if _state == State.CHASE or _state == State.ASLEEP:
		return
	_set_state(State.CHASE)
	czujnosc = 1.0
	_play_sfx(dzwiek_wykrycia)
	var sanity := _get_sanity()
	if sanity != null:
		sanity.szok(sanity_za_wykrycie, true)


func _process_patrol(delta: float) -> void:
	if _wait_timer > 0.0:
		_wait_timer -= delta
		stop_horizontal(przyspieszenie * 1.5, delta)
		_dwell_scan_timer += delta
		rotation.y = _dwell_yaw + sin(_dwell_scan_timer * 1.1) * deg_to_rad(_dwell_scan_angle)
		return

	if not _has_patrol_target:
		_patrol_target = _pick_patrol_target()
		_has_patrol_target = true
		_patrol_target_timer = 0.0

	_patrol_target_timer += delta
	if _move_toward_point(_patrol_target, predkosc_patrolu, delta) or _patrol_target_timer > 25.0:
		_begin_patrol_dwell()
		_has_patrol_target = false


func _begin_patrol_dwell() -> void:
	_dwell_yaw = rotation.y
	_dwell_scan_timer = 0.0
	if _is_route_valid() and _route_idx >= 0:
		_wait_timer = trasa.czas_postoju(_route_idx)
		_dwell_scan_angle = trasa.kat_postoju(_route_idx)
	else:
		_wait_timer = randf_range(2.0, 5.0)
		_dwell_scan_angle = 70.0


func _process_investigate(delta: float) -> void:
	if _move_toward_point(_last_known_pos, predkosc_sledzenia, delta) or _state_timer > 20.0:
		_set_state(State.SEARCH)


func _process_chase(delta: float) -> void:
	if _can_see_player:
		_time_without_sight = 0.0
		_last_known_pos = gracz.global_position
	else:
		_time_without_sight += delta

	if _has_los and _planar_distance_to_player() <= zasieg_ataku:
		_set_state(State.ATTACK)
	elif _time_without_sight >= czas_zgubienia:
		_play_sfx(dzwiek_utraty)
		czujnosc = 0.3
		_set_state(State.SEARCH)
	else:
		var chase_speed := predkosc_poscigu * lerpf(1.0, 1.15, _get_fear_level())
		_move_toward_point(_last_known_pos, chase_speed, delta)


func _process_search(delta: float) -> void:
	if _wait_timer > 0.0:
		_wait_timer -= delta
		stop_horizontal(przyspieszenie * 1.5, delta)
		rotation.y += sin(Time.get_ticks_msec() / 700.0) * delta * 1.2
	elif _move_toward_point(_search_target, predkosc_sledzenia, delta):
		_wait_timer = randf_range(1.0, 2.2)
		var random_offset := Vector3(randf_range(-5.0, 5.0), 0.0, randf_range(-5.0, 5.0))
		_search_target = _snap_to_navmesh(_last_known_pos + random_offset)

	if _state_timer >= czas_szukania + 4.0:
		_set_state(State.PATROL)


func _process_attack(delta: float) -> void:
	stop_horizontal(przyspieszenie * 1.5, delta)
	_rotate_toward_point(gracz.global_position, delta)
	if not _attack_dealt and _state_timer >= opoznienie_ciosu:
		_attack_dealt = true
		_execute_attack()
	if _state_timer >= czas_ataku:
		_set_state(State.COOLDOWN)


func _process_cooldown(delta: float) -> void:
	stop_horizontal(przyspieszenie * 1.5, delta)
	if _state_timer >= odpoczynek_po_ataku:
		_last_known_pos = gracz.global_position
		_set_state(State.CHASE if _can_see_player else State.SEARCH)


func _process_stunned(delta: float) -> void:
	stop_horizontal(przyspieszenie * 1.5, delta)
	if _state_timer >= czas_ogluszenia:
		_last_known_pos = gracz.global_position
		_set_state(State.CHASE if _can_see_player else State.SEARCH)


func _execute_attack() -> void:
	_play_sfx(dzwiek_ataku)
	if _planar_distance_to_player() > zasieg_ataku * 1.5:
		return
	gracz.take_damage(obrazenia)
	var sanity := _get_sanity()
	if sanity != null:
		sanity.zmniejsz(sanity_za_cios)

	var tw := gracz.create_tween()
	for i in 5:
		var offset := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 0.12
		tw.tween_property(gracz, "shake_offset", offset, 0.04)
	tw.tween_property(gracz, "shake_offset", Vector2.ZERO, 0.06)


func _apply_stun() -> void:
	_blind_accum = 0.0
	_blind_immunity = czas_ogluszenia + 3.0
	_set_state(State.STUNNED)
	_play_sfx(dzwiek_ogluszenia)


# ---------- Senses (Vision, Hearing, Flashlight Stun) ----------

func _update_senses(_delta: float) -> void:
	_dist_to_player = global_position.distance_to(gracz.global_position)
	var eye_pos := global_position + Vector3.UP * wysokosc_oczu
	var head_pos := _camera.global_position
	_has_los = false
	if _dist_to_player < 45.0:
		_has_los = has_line_of_sight(eye_pos, head_pos) \
				or has_line_of_sight(eye_pos, (head_pos + gracz.global_position) * 0.5)
	_can_see_player = _has_los and _dist_to_player <= _get_effective_sight_range() and _is_in_fov(head_pos)


func _get_effective_sight_range() -> float:
	var range_val := zasieg_wzroku
	var light: HeldItem = gracz.get_active_light_source()
	if light != null:
		var light_range := float(light.call("get_illumination_range")) if light.has_method("get_illumination_range") else 0.0
		range_val = maxf(zasieg_z_latarka, light_range)
	if gracz.get("_crouching"):
		range_val *= mnoznik_kucania
	if _state == State.CHASE:
		range_val *= 1.5
	return range_val * lerpf(1.0, 1.5, _get_fear_level())


func _is_in_fov(target_pos: Vector3) -> bool:
	var dir := target_pos - global_position
	dir.y = 0.0
	if dir.length() < 2.0:
		return true
	var forward := -global_transform.basis.z
	forward.y = 0.0
	return forward.normalized().angle_to(dir.normalized()) <= deg_to_rad(kat_widzenia * 0.5)


func _update_alertness(delta: float) -> void:
	if _can_see_player:
		var proximity := 1.0 - clampf(_dist_to_player / maxf(_get_effective_sight_range(), 0.1), 0.0, 1.0)
		czujnosc += delta / maxf(czas_wykrycia, 0.05) * lerpf(0.4, 1.6, proximity)
		if _state == State.CHASE:
			czujnosc = 1.0
	else:
		czujnosc = move_toward(czujnosc, 0.0, delta * 0.4)
	czujnosc = clampf(czujnosc, 0.0, 1.0)

	if _state in [State.PATROL, State.INVESTIGATE, State.SEARCH]:
		if czujnosc >= 1.0:
			_last_known_pos = gracz.global_position
			_start_chase()
		elif _can_see_player and czujnosc > 0.25 and _state == State.PATROL:
			_last_known_pos = gracz.global_position
			_set_state(State.INVESTIGATE)


func _can_sound_reach(source_pos: Vector3) -> bool:
	if gracz == null:
		return true
	var ear_pos := global_position + Vector3.UP * 1.2
	var start := source_pos + Vector3.UP
	var dir := ear_pos - start
	var dist := dir.length()
	if dist < 1.0:
		return true
	start += dir / dist * 0.6
	return has_line_of_sight(start, ear_pos)


func _get_player_noise_radius() -> float:
	if not gracz.is_physics_processing() or float(gracz.get("_h_speed")) < 0.5:
		return 0.0
	if gracz.get("_sprinting"):
		return zasieg_sprint
	if gracz.get("_crouching"):
		return zasieg_kucanie
	return zasieg_chod


func _update_hearing(delta: float) -> void:
	_hearing_cooldown -= delta
	if _hearing_cooldown > 0.0:
		return
	var radius := _get_player_noise_radius() * lerpf(1.0, 1.4, _get_fear_level())
	if radius <= 0.0 or _dist_to_player > radius:
		return
	if not _has_los and _dist_to_player > radius * 0.6:
		return
	_hearing_cooldown = 0.4
	_on_noise_heard(gracz.global_position)


func _on_noise_heard(pos: Vector3) -> void:
	if _state in [State.ATTACK, State.COOLDOWN, State.STUNNED, State.ASLEEP]:
		return
	if _state == State.CHASE:
		_last_known_pos = pos
		return
	_last_known_pos = pos + Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5))
	_set_state(State.INVESTIGATE)
	_state_timer = 0.0


func _update_flashlight_stun(delta: float) -> void:
	_blind_immunity = maxf(_blind_immunity - delta, 0.0)
	var light: HeldItem = gracz.get_active_light_source()
	var is_hit := false
	if oslepianie_latarka and _blind_immunity <= 0.0 and _state != State.STUNNED \
			and light != null and light.can_stun_enemies():
		var chest_pos := global_position + Vector3.UP * 1.0
		var cam_pos := _camera.global_position
		var to_enemy := chest_pos - cam_pos
		if to_enemy.length() <= zasieg_oslepiania:
			var angle := rad_to_deg((-_camera.global_transform.basis.z).angle_to(to_enemy))
			is_hit = angle <= kat_oslepiania and has_line_of_sight(cam_pos, chest_pos)

	if is_hit:
		_blind_accum += delta
		if _blind_accum >= czas_do_oglusz:
			_apply_stun()
	else:
		_blind_accum = maxf(_blind_accum - delta * 0.7, 0.0)


# ---------- Navigation & Steering ----------

func _validate_navigation() -> void:
	if _agent == null:
		return
	var map_rid := _agent.get_navigation_map()
	if not map_rid.is_valid() or NavigationServer3D.map_get_iteration_id(map_rid) <= 0:
		_nav_ready = false
		return
	for region in NavigationServer3D.map_get_regions(map_rid):
		var bounds: AABB = NavigationServer3D.region_get_bounds(region)
		if bounds.size.x > 0.0 and bounds.size.z > 0.0:
			_nav_ready = true
			return
	_nav_ready = false


func _snap_to_navmesh(point: Vector3) -> Vector3:
	if not _nav_ready:
		return point
	return NavigationServer3D.map_get_closest_point(_agent.get_navigation_map(), point)


func _move_toward_point(target: Vector3, speed: float, delta: float) -> bool:
	var flat_dist := Vector2(target.x - global_position.x, target.z - global_position.z).length()
	if flat_dist <= 1.0:
		stop_horizontal(przyspieszenie * 1.5, delta)
		return true

	var dir := target - global_position
	if _nav_ready:
		_repath_timer -= delta
		if _repath_timer <= 0.0 or _agent.target_position.distance_to(target) > 1.5:
			_agent.target_position = target
			_repath_timer = 0.2
		if _agent.is_navigation_finished():
			stop_horizontal(przyspieszenie * 1.5, delta)
			return true
		dir = _agent.get_next_path_position() - global_position

	dir.y = 0.0
	if dir.length() < 0.05:
		dir = Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)

	var norm_dir := dir.normalized()
	_wants_to_move = true
	move_horizontal(norm_dir * speed, przyspieszenie, delta)
	_rotate_in_direction(norm_dir, delta)
	return false


func _rotate_in_direction(dir: Vector3, delta: float) -> void:
	if dir.length() >= 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-predkosc_obrotu * delta))


func _rotate_toward_point(pos: Vector3, delta: float) -> void:
	var dir := pos - global_position
	dir.y = 0.0
	_rotate_in_direction(dir, delta)


func _planar_distance_to_player() -> float:
	return Vector2(gracz.global_position.x - global_position.x, gracz.global_position.z - global_position.z).length()


# ---------- Patrol & Teleport ----------

func _is_route_valid() -> bool:
	return trasa != null and is_instance_valid(trasa) and trasa.ile() > 0


func _get_patrol_nodes() -> Array:
	if _is_route_valid():
		return trasa.punkty()
	var valid_nodes: Array = []
	for p in punkty_patrolu:
		if p != null:
			valid_nodes.append(p)
	if valid_nodes.is_empty():
		valid_nodes = get_tree().get_nodes_in_group("punkt_patrolu")
	return valid_nodes


func _pick_patrol_target() -> Vector3:
	if _is_route_valid():
		if _route_idx < 0:
			_route_idx = trasa.najblizszy(global_position)
			_route_dir = 1
		else:
			var next_step := trasa.nastepny(_route_idx, _route_dir)
			_route_idx = next_step.x
			_route_dir = next_step.y
		return trasa.poz(_route_idx)

	var nodes := _get_patrol_nodes()
	if not nodes.is_empty():
		if randf() < sklonnosc_do_gracza:
			var closest: Node3D = nodes[0]
			for n in nodes:
				var candidate := n as Node3D
				if candidate.global_position.distance_to(gracz.global_position) \
						< closest.global_position.distance_to(gracz.global_position):
					closest = candidate
			return closest.global_position

		var distant := nodes.filter(func(p: Node3D) -> bool:
			return p.global_position.distance_to(global_position) > 4.0)
		return ((distant if not distant.is_empty() else nodes).pick_random() as Node3D).global_position

	if _nav_ready and NavigationServer3D.has_method("map_get_random_point"):
		return NavigationServer3D.call("map_get_random_point", _agent.get_navigation_map(), 1, true)
	return global_position + Vector3(randf_range(-8.0, 8.0), 0.0, randf_range(-8.0, 8.0))


func _check_far_teleport(delta: float) -> void:
	if not teleport_gdy_daleko:
		return
	if _dist_to_player > dystans_teleportu and not _camera.is_position_in_frustum(global_position + Vector3.UP):
		_far_offscreen_timer += delta
		if _far_offscreen_timer >= czas_poza_kadrem:
			_teleport_closer()
	else:
		_far_offscreen_timer = 0.0


func _teleport_closer() -> void:
	_far_offscreen_timer = 0.0
	var candidates: Array[Vector3] = []
	for p in _get_patrol_nodes():
		var pos := (p as Node3D).global_position
		var dist := pos.distance_to(gracz.global_position)
		if dist < teleport_min or dist > teleport_max:
			continue
		if _camera.is_position_in_frustum(pos + Vector3.UP) or has_line_of_sight(pos + Vector3.UP * 1.5, _camera.global_position):
			continue
		candidates.append(pos)

	if candidates.is_empty():
		return
	global_position = candidates.pick_random()
	velocity = Vector3.ZERO
	_set_state(State.PATROL)
	_has_patrol_target = false


# ---------- Animation & Audio ----------

func _update_animation() -> void:
	if _anim == null:
		return
	var target_anim: StringName = anim_idle
	if _state == State.ATTACK:
		target_anim = anim_atak
	elif _horizontal_speed > predkosc_sledzenia + 0.6:
		target_anim = anim_bieg
	elif _horizontal_speed > 0.3:
		target_anim = anim_chod

	var resolved := _resolve_anim_name(target_anim)
	if resolved == &"" or resolved == _current_anim:
		return
	_current_anim = resolved
	_anim.play(resolved, anim_blend)


func _resolve_anim_name(anim_name: StringName) -> StringName:
	if anim_name == &"":
		return &""
	if _anim_cache.has(anim_name):
		return _anim_cache[anim_name]

	var result: StringName = &""
	if _anim.has_animation(anim_name):
		result = anim_name
	else:
		var lower := String(anim_name).to_lower()
		for available in _anim.get_animation_list():
			if String(available).to_lower().contains(lower):
				result = StringName(available)
				break

	if result == &"":
		push_warning("Lowca: animation '%s' not found (available: %s)" % [anim_name, _anim.get_animation_list()])
	elif anim_name != anim_atak:
		var anim_res := _anim.get_animation(result)
		if anim_res != null:
			anim_res.loop_mode = Animation.LOOP_LINEAR

	_anim_cache[anim_name] = result
	return result


func _setup_audio() -> void:
	_sfx_player = create_audio_player_3d(1.2, glosnosc_db, unit_size, max_dystans_dzwieku)
	_step_player = create_audio_player_3d(0.1, glosnosc_db, unit_size, max_dystans_dzwieku)
	if dzwiek_ambient != null:
		_ambient_player = create_audio_player_3d(1.2, glosnosc_db, unit_size, max_dystans_dzwieku)
		_ambient_player.stream = dzwiek_ambient
		if not AudioLoop.zapetl(dzwiek_ambient):
			_ambient_player.finished.connect(_ambient_player.play)


func _play_sfx(stream: AudioStream) -> void:
	if stream != null:
		_sfx_player.stream = stream
		_sfx_player.play()


func _get_sanity() -> Poczytalnosc:
	if not is_instance_valid(_sanity):
		_sanity = get_tree().get_first_node_in_group("poczytalnosc") as Poczytalnosc
	return _sanity


func _get_fear_level() -> float:
	var sanity := _get_sanity()
	return sanity.poziom_strachu() if sanity != null else 0.0
