class_name Gracz
extends Entity3D

signal health_changed(current: float, maximum: float)
signal died

const MAX_LOOK_ANGLE := deg_to_rad(89.0)
const MIN_MOVE_SPEED := 0.5
const CAPSULE_MIN_MARGIN := 0.01
const SOUND_SILENT_DB := -60.0

const HERO_ANIMS := {
	"idle": "Hero_idle",
	"walk": "Hero_walking",
	"crouch_idle": "Hero_idle_crouch",
	"crouch_walk": "Hero_crouch_walk",
	"stand_up": "Hero_crouch_to_stand",
	"jump": "Hero_jump",
}
const HERO_ANIMS_LOOPED := ["idle", "walk", "crouch_idle", "crouch_walk"]
const HERO_LIB := "hero"

const FATIGUE_BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D ekran : hint_screen_texture, filter_linear_mipmap;
uniform float sila : hint_range(0.0, 1.0) = 0.0;
uniform float blur_lod = 3.5;
uniform float vignette_strength = 0.6;

void fragment() {
	vec2 uv = SCREEN_UV;
	float d = distance(uv, vec2(0.5));
	float lod = sila * blur_lod * (0.4 + d * 1.2);
	vec3 c = textureLod(ekran, uv, lod).rgb;
	float winieta = smoothstep(0.35, 0.9, d) * sila * vignette_strength;
	c *= 1.0 - winieta;
	COLOR = vec4(c, 1.0);
}
"""

const InventoryUIScript := preload("res://Skrypts/Ekwipunek/inventory_ui.gd")
const HealthOverlayScript := preload("res://Skrypts/Postać/zdrowie_ekran.gd")
const OczyScript := preload("res://Skrypts/Mechaniki strachu/oczy_zjawa.gd")
const EkranSmierciScript := preload("res://Skrypts/Postać/ekran_smierci.gd")
const AudioLoop := preload("res://Skrypts/MENU/audio_loop.gd")

const INPUT_KEYS := {
	"forward": KEY_W,
	"back": KEY_S,
	"left": KEY_A,
	"right": KEY_D,
	"jump": KEY_SPACE,
	"sprint": KEY_SHIFT,
	"crouch": KEY_C,
	"interact": KEY_E,
	"inventory": KEY_TAB,
}

@export_group("Movement")
@export var acceleration: float = 60.0
@export var deceleration: float = 80.0
@export var walk_speed: float = 4.0
@export var sprint_speed: float = 7.0
@export var jump_velocity: float = 4.5

@export_group("Camera")
@export_range(0.0002, 0.01, 0.0001) var mouse_sensitivity: float = 0.002
@export var invert_y: bool = false

@export_group("Head Bob")
@export var head_bob_freq: float = 1.8
@export var head_bob_amount_x: float = 0.015
@export var head_bob_amount_y: float = 0.012
@export_range(0.5, 4.0, 0.1) var head_bob_sprint_multiplier: float = 1.2
@export_range(0.0, 1.0, 0.05) var head_bob_crouch_multiplier: float = 0.5
@export var head_bob_roll: float = 0.025
@export_range(0.5, 4.0, 0.1) var head_bob_sprint_roll_multiplier: float = 1.8
@export var head_bob_smooth: float = 10.0

@export_group("Stamina & Fatigue")
@export var stamina_enabled: bool = true
@export var sprint_duration: float = 8.0
@export var stamina_regen_time: float = 12.0
@export_range(0.05, 1.0, 0.05) var stamina_recover_threshold: float = 0.35
@export_range(1.0, 6.0, 0.5) var fatigue_effect_power: float = 3.0
@export var fatigue_sway_amount: float = 0.05
@export var fatigue_roll_amount: float = 0.06
@export_range(0.0, 1.0, 0.05) var fatigue_blur_amount: float = 1.0
@export_range(0.0, 8.0, 0.1) var fatigue_blur_lod: float = 3.5
@export_range(0.0, 1.0, 0.05) var fatigue_blur_vignette: float = 0.6
@export var exhausted_rest_time: float = 5.0

@export_group("Health")
@export var max_health: float = 100.0
@export var regen_enabled: bool = true
@export var regen_delay: float = 8.0
@export var regen_speed: float = 1.5
@export_range(1.0, 100.0, 1.0) var darken_below_percent: float = 70.0
@export var debug_health_keys: bool = true

@export_group("Health Audio")
@export var low_health_breath_sound: AudioStream
@export var low_health_breath_min_db: float = -35.0
@export var low_health_breath_max_db: float = 0.0
@export var low_health_breath_pitch_min: float = 0.9
@export var low_health_breath_pitch_max: float = 1.15
@export var health_audio_smooth: float = 1.5
@export var cough_sounds: Array[AudioStream] = []
@export_range(0.0, 1.0, 0.05) var cough_start_intensity: float = 0.4
@export var cough_interval_max: float = 10.0
@export var cough_interval_min: float = 3.0
@export var cough_volume_db: float = -3.0

@export_group("Crouch")
@export var crouch_toggle: bool = false
@export var crouch_speed: float = 2.0
@export_range(0.3, 0.9, 0.01) var crouch_height_ratio: float = 0.6
@export var crouch_transition_speed: float = 10.0
@export var crouch_footstep_db: float = -8.0

@export_group("Footstep Surfaces")
@export var debug_footsteps: bool = false
@export var powierzchnie: Array[PowierzchniaKrokow] = []
@export var terrain: Node3D
@export_range(0.0, 1.0, 0.05) var teren_prog_mieszania: float = 0.5
@export var teren_tolerancja_wysokosci: float = 0.35

@export_group("Sprint Audio")
@export var breath_sound: AudioStream
@export var breath_volume_db: float = -4.0
@export var breath_min_volume_db: float = -46.0
@export var breath_pitch_min: float = 0.9
@export var breath_pitch_max: float = 1.3
@export var breath_start_delay: float = 0.0
@export var breath_recovery_time: float = 4.0
@export var heartbeat_sound: AudioStream
@export var heartbeat_volume_db: float = -2.0
@export var heartbeat_min_volume_db: float = -40.0
@export var heartbeat_pitch_min: float = 0.85
@export var heartbeat_pitch_max: float = 1.3
@export var heartbeat_start_delay: float = 0.0
@export var heartbeat_recovery_time: float = 6.0
@export var sound_fade_time: float = 0.5
@export var debug_sprint_audio: bool = false

@export_group("Animations")
@export var anim_player: AnimationPlayer
@export var anim_folder: String = "res://Animations/"
@export var anim_blend: float = 0.2
@export var sprint_anim_speed: float = 1.4
@export var anim_transition_speed: float = 1.0
@export var anim_spam_speed: float = 3.0
@export var debug_animations: bool = false

@export_group("Jump & Landing")
@export_range(0.0, 1.0, 0.05) var jump_launch_ratio: float = 1.0
@export var jump_blocks_movement: bool = true
@export var landing_dip_per_speed: float = 0.014
@export var landing_dip_max: float = 0.16
@export var landing_dip_recovery: float = 11.0
@export var landing_min_speed: float = 1.5
@export var landing_sounds: Array[AudioStream] = []
@export var landing_volume_db: float = -1.0
@export var landing_pitch: float = 0.8
@export var debug_landing: bool = false

@export_group("Hallucinations")
@export var oczy_wlaczone: bool = true
@export var oczy_min_przerwa: float = 25.0
@export var oczy_max_przerwa: float = 70.0
@export var oczy_klawisz_testowy: Key = KEY_F5

@onready var camera: Camera3D = $Camera3D
var camera_base_pos: Vector3 = Vector3.ZERO

var hand: RekaPrzedmiotow = null
var interact_ray: RayCast3D = null
var prompt_label: Label
var inventory_ui = null
var oczy = null

var footstep_player: AudioStreamPlayer = null
var landing_player: AudioStreamPlayer = null
var breath_player: AudioStreamPlayer = null
var heart_player: AudioStreamPlayer = null

# External state flags & offsets
var kontrola_zablokowana: bool = false
var kamera_zablokowana: bool = false
var shake_offset: Vector2 = Vector2.ZERO
var camera_extra_offset: Vector3 = Vector3.ZERO

var health: float = 100.0
var health_overlay = null
var _since_damage: float = 0.0
var _dead: bool = false
var low_breath_player: AudioStreamPlayer = null
var cough_player: AudioStreamPlayer = null
var _health_audio_level: float = 0.0
var _cough_timer: float = -1.0

var stamina: float = 1.0
var _exhausted: bool = false
var _rest_left: float = 0.0
var _fatigue: float = 0.0
var _fatigue_time: float = 0.0
var _fatigue_blur_mat: ShaderMaterial = null
var _fatigue_blur_rect: ColorRect = null
var _fatigue_blur_copy: BackBufferCopy = null

# Read via .get() by Lowca & RekaPrzedmiotow
var _h_speed: float = 0.0
var _moving: bool = false
var _sprinting: bool = false
var _crouching: bool = false

var _terrain_searched: bool = false
var _last_texture_id: int = -1
var _land_offset: float = 0.0
var _was_airborne: bool = false
var _sprint_time: float = 0.0
var _breath_left: float = 0.0
var _heart_left: float = 0.0

var _crouch_input: bool = false
var _col: CollisionShape3D = null
var _stand_h: float = 1.8
var _crouch_h: float = 1.1
var _stand_y: float = 0.0
var _cam_offset: float = 0.0

var _anim_current: String = ""
var _transition: String = ""
var _was_crouching: bool = false
var _jumped: bool = false
var _jump_pending: bool = false
var _jump_wait: float = 0.0

var _bob_time_cam: float = 0.0
var _head_bob_offset := Vector3.ZERO
var _head_bob_roll: float = 0.0
var _applied_extra := Vector3.ZERO


func _on_entity_ready() -> void:
	if push_force <= 0.0:
		push_force = 2.0
	world_collision_mask = collision_mask
	camera_base_pos = camera.position
	set_process(false)

	_setup_input_actions()
	_setup_audio_players()
	_create_prompt_label()
	_find_nodes()
	_setup_crouch()
	_setup_animations()
	_setup_inventory()
	_setup_health()
	_setup_oczy()
	add_child(ChwytFizyki.new())
	_setup_fatigue_blur()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _find_nodes() -> void:
	interact_ray = find_child("InteractRay", true, false)
	if interact_ray:
		interact_ray.add_exception(self)
	else:
		push_warning("Missing InteractRay (RayCast3D) under Camera3D")

	var hands := find_children("*", "RekaPrzedmiotow", true, false)
	if not hands.is_empty():
		hand = hands[0] as RekaPrzedmiotow
	if hand == null:
		for child in camera.get_children():
			if child is RekaPrzedmiotow:
				hand = child as RekaPrzedmiotow
				break


## Generic light source query for Lowca & Poczytalnosc (works for flashlight, lighter, flare, etc.)
func get_active_light_source() -> HeldItem:
	return get_tree().get_first_node_in_group("player_light_sources") as HeldItem


func _setup_inventory() -> void:
	inventory_ui = InventoryUIScript.new()
	inventory_ui.gracz = self
	add_child(inventory_ui)


func _setup_oczy() -> void:
	if not oczy_wlaczone:
		return
	oczy = OczyScript.new()
	oczy.gracz = self
	oczy.min_przerwa = oczy_min_przerwa
	oczy.max_przerwa = oczy_max_przerwa
	oczy.klawisz_testowy = oczy_klawisz_testowy
	oczy.tryb_testowy = OS.is_debug_build()
	add_child(oczy)


# ---------- Animations ----------

func _setup_animations() -> void:
	if anim_player == null:
		anim_player = find_child("AnimationPlayer2", true, false) as AnimationPlayer
	if anim_player == null:
		return

	var lib := AnimationLibrary.new()
	for key in HERO_ANIMS:
		var path: String = anim_folder.path_join(str(HERO_ANIMS[key]) + ".res")
		var anim := load(path) as Animation
		if anim == null:
			push_warning("Failed to load animation: " + path)
			continue
		anim.loop_mode = Animation.LOOP_LINEAR if key in HERO_ANIMS_LOOPED else Animation.LOOP_NONE
		lib.add_animation(key, anim)

	if anim_player.has_animation_library(HERO_LIB):
		anim_player.remove_animation_library(HERO_LIB)
	anim_player.add_animation_library(HERO_LIB, lib)
	_play_anim("idle")


func _play_anim(key: String) -> void:
	if key == _anim_current:
		return
	var full := HERO_LIB + "/" + key
	if anim_player.has_animation(full):
		_anim_current = key
		anim_player.play(full, anim_blend)


func _start_transition(down: bool) -> void:
	var full := HERO_LIB + "/stand_up"
	if anim_player == null or not anim_player.has_animation(full):
		_transition = ""
		return
	var length := anim_player.get_animation(full).length
	var spam := _transition != ""
	var pos := anim_player.current_animation_position if spam else (length - 0.001 if down else 0.0)
	var speed := anim_transition_speed * (anim_spam_speed if spam else 1.0)

	_transition = "down" if down else "up"
	_anim_current = "stand_up"
	anim_player.speed_scale = 1.0
	anim_player.play(full, 0.0 if spam else anim_blend, -speed if down else speed)
	anim_player.seek(pos, true)


func _transition_done() -> bool:
	if not anim_player.is_playing():
		return true
	var length := anim_player.get_animation(HERO_LIB + "/stand_up").length
	var pos := anim_player.current_animation_position
	return pos >= length - 0.03 if _transition == "up" else pos <= 0.03


func _update_animation() -> void:
	if anim_player == null:
		return

	if _crouching != _was_crouching:
		_was_crouching = _crouching
		if anim_player.has_animation(HERO_LIB + "/stand_up"):
			_start_transition(_crouching)

	if _transition != "":
		if not _transition_done():
			return
		_transition = ""

	if (_jump_pending or (_jumped and not is_on_floor())) and anim_player.has_animation(HERO_LIB + "/jump"):
		anim_player.speed_scale = 1.0
		_play_anim("jump")
		return

	var key := "idle"
	var speed := 1.0
	if _crouching:
		key = "crouch_walk" if _moving else "crouch_idle"
	elif _moving:
		key = "walk"
		if _sprinting:
			speed = sprint_anim_speed

	anim_player.speed_scale = speed
	_play_anim(key)


# ---------- Stamina & Fatigue ----------

func _setup_fatigue_blur() -> void:
	var layer := CanvasLayer.new()
	layer.name = "FatigueBlurLayer"
	layer.layer = 1
	add_child(layer)

	var shader := Shader.new()
	shader.code = FATIGUE_BLUR_SHADER
	_fatigue_blur_mat = ShaderMaterial.new()
	_fatigue_blur_mat.shader = shader
	_fatigue_blur_mat.set_shader_parameter("blur_lod", fatigue_blur_lod)
	_fatigue_blur_mat.set_shader_parameter("vignette_strength", fatigue_blur_vignette)

	_fatigue_blur_copy = BackBufferCopy.new()
	_fatigue_blur_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_fatigue_blur_copy.visible = false
	layer.add_child(_fatigue_blur_copy)

	_fatigue_blur_rect = ColorRect.new()
	_fatigue_blur_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fatigue_blur_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fatigue_blur_rect.material = _fatigue_blur_mat
	_fatigue_blur_rect.visible = false
	layer.add_child(_fatigue_blur_rect)


func _update_stamina(delta: float) -> void:
	if not stamina_enabled:
		stamina = 1.0
		_exhausted = false
		_rest_left = 0.0
		_fatigue = 0.0
		_update_fatigue_blur()
		return

	if _sprinting:
		stamina -= delta / maxf(sprint_duration, 0.1)
	else:
		stamina += delta / maxf(stamina_regen_time, 0.1) * (1.0 if _moving else 1.5)
	stamina = clampf(stamina, 0.0, 1.0)

	if stamina <= 0.0:
		if not _exhausted:
			_rest_left = exhausted_rest_time
		_exhausted = true
	elif _exhausted and stamina >= stamina_recover_threshold:
		_exhausted = false

	_rest_left = maxf(_rest_left - delta, 0.0)
	_fatigue = 1.0 - stamina
	_update_fatigue_blur()


func _update_fatigue_blur() -> void:
	if _fatigue_blur_rect == null or _fatigue_blur_mat == null:
		return
	var intensity := pow(_fatigue, fatigue_effect_power)
	var is_visible := intensity > 0.01
	if is_visible:
		_fatigue_blur_mat.set_shader_parameter("sila", clampf(intensity * fatigue_blur_amount, 0.0, 1.0))
	_fatigue_blur_rect.visible = is_visible
	_fatigue_blur_copy.visible = is_visible


func _can_sprint() -> bool:
	return not (stamina_enabled and _exhausted)


func is_exhausted() -> bool:
	return _exhausted


func is_resting() -> bool:
	return _rest_left > 0.0


func moze_sterowac() -> bool:
	return not _dead and not kontrola_zablokowana and not _inventory_open()


# ---------- Health & Death ----------

func _setup_health() -> void:
	health = max_health
	_since_damage = 0.0
	_dead = false
	health_overlay = HealthOverlayScript.new()
	add_child(health_overlay)
	_update_health_overlay(true)

	low_breath_player = _get_or_create_audio_player("LowHealthBreathPlayer", low_health_breath_min_db)
	AudioLoop.zapetl(low_health_breath_sound)
	cough_player = _get_or_create_audio_player("CoughPlayer", cough_volume_db)


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	_since_damage = 0.0
	if health_overlay:
		health_overlay.blysk_obrazen()
	_set_health(health - amount)


func heal(amount: float) -> void:
	if not _dead and amount > 0.0:
		_set_health(health + amount)


func is_dead() -> bool:
	return _dead


func _set_health(value: float) -> void:
	health = clampf(value, 0.0, max_health)
	health_changed.emit(health, max_health)
	_update_health_overlay()
	if health <= 0.0 and not _dead:
		_die()


func _update_health_overlay(instant: bool = false) -> void:
	if health_overlay != null:
		health_overlay.ustaw_natezenie(_health_intensity(), instant)


func _health_intensity() -> float:
	var percent := health / maxf(max_health, 0.001) * 100.0
	return clampf((darken_below_percent - percent) / maxf(darken_below_percent, 0.01), 0.0, 1.0)


func _update_health_audio(delta: float) -> void:
	var intensity := _health_intensity()
	_health_audio_level = lerpf(_health_audio_level, intensity, 1.0 - exp(-health_audio_smooth * delta))

	if low_breath_player != null and low_health_breath_sound != null:
		if _health_audio_level > 0.02:
			if not low_breath_player.playing:
				low_breath_player.stream = low_health_breath_sound
				low_breath_player.play()
			low_breath_player.volume_db = lerpf(low_health_breath_min_db, low_health_breath_max_db, pow(_health_audio_level, 1.5))
			low_breath_player.pitch_scale = lerpf(low_health_breath_pitch_min, low_health_breath_pitch_max, _health_audio_level)
		elif low_breath_player.playing:
			low_breath_player.stop()

	if _dead or cough_player == null or cough_sounds.is_empty() or intensity < cough_start_intensity:
		_cough_timer = -1.0
		return
	if _cough_timer < 0.0:
		_cough_timer = _next_cough_interval(intensity)
	_cough_timer -= delta
	if _cough_timer <= 0.0:
		if not cough_player.playing:
			cough_player.stream = cough_sounds.pick_random()
			cough_player.volume_db = cough_volume_db
			cough_player.pitch_scale = randf_range(0.92, 1.08)
			cough_player.play()
		_cough_timer = _next_cough_interval(intensity)


func _next_cough_interval(intensity: float) -> float:
	var t := clampf((intensity - cough_start_intensity) / maxf(1.0 - cough_start_intensity, 0.01), 0.0, 1.0)
	var avg := lerpf(cough_interval_max, cough_interval_min, t)
	return randf_range(avg * 0.7, avg * 1.3)


func _update_health(delta: float) -> void:
	if _dead:
		return
	_since_damage += delta
	if regen_enabled and health < max_health and _since_damage >= regen_delay:
		_set_health(health + regen_speed * delta)


func _die() -> void:
	kamera_zablokowana = false
	if _dead:
		return
	_dead = true
	died.emit()
	if oczy != null:
		oczy.wlaczony = false
	if _inventory_open():
		_toggle_inventory()
	if prompt_label:
		prompt_label.visible = false
	if health_overlay:
		health_overlay.smierc()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var death_screen := EkranSmierciScript.new()
	add_child(death_screen)
	death_screen.pokaz()


# ---------- Inventory & Crouch ----------

func _inventory_open() -> bool:
	return inventory_ui != null and inventory_ui.otwarty


func _toggle_inventory() -> void:
	if inventory_ui == null:
		return
	if inventory_ui.otwarty:
		inventory_ui.zamknij()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		inventory_ui.otworz()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _setup_crouch() -> void:
	for child in get_children():
		if child is CollisionShape3D and child.shape != null:
			_col = child as CollisionShape3D
			break
	if _col == null:
		return

	var height := _get_shape_height(_col.shape)
	if height <= 0.0:
		_col = null
		return

	_col.shape = _col.shape.duplicate() as Shape3D
	_stand_h = height
	_stand_y = _col.position.y
	var min_height := 0.0
	if _col.shape is CapsuleShape3D:
		min_height = (_col.shape as CapsuleShape3D).radius * 2.0 + CAPSULE_MIN_MARGIN
	_crouch_h = minf(maxf(_stand_h * crouch_height_ratio, min_height), _stand_h)


func _get_shape_height(shape: Shape3D) -> float:
	if shape is CapsuleShape3D:
		return (shape as CapsuleShape3D).height
	if shape is CylinderShape3D:
		return (shape as CylinderShape3D).height
	if shape is BoxShape3D:
		return (shape as BoxShape3D).size.y
	return 0.0


func _set_shape_height(shape: Shape3D, height: float) -> void:
	if shape is CapsuleShape3D:
		(shape as CapsuleShape3D).height = height
	elif shape is CylinderShape3D:
		(shape as CylinderShape3D).height = height
	elif shape is BoxShape3D:
		var box := shape as BoxShape3D
		box.size = Vector3(box.size.x, height, box.size.z)


func _update_crouch() -> void:
	if crouch_toggle:
		if Input.is_action_just_pressed("crouch"):
			_crouch_input = not _crouch_input
	else:
		_crouch_input = Input.is_action_pressed("crouch")

	if _crouch_input == _crouching:
		return
	if _crouch_input:
		_set_crouching(true)
	elif _can_stand():
		_set_crouching(false)


func _can_stand() -> bool:
	if _col == null:
		return true
	var standing_shape := _col.shape.duplicate() as Shape3D
	_set_shape_height(standing_shape, _stand_h)
	var standing_transform := _col.global_transform
	standing_transform.origin += Vector3.UP * (_stand_h - _crouch_h) * 0.5
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = standing_shape
	query.transform = standing_transform
	query.collision_mask = collision_mask
	query.exclude = _ray_exclusions
	query.collide_with_bodies = true
	query.collide_with_areas = false
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _set_crouching(state: bool) -> void:
	_crouching = state
	if _col != null:
		var height := _crouch_h if state else _stand_h
		_set_shape_height(_col.shape, height)
		_col.position.y = _stand_y - (_stand_h - height) * 0.5
	set_process(true)


func _process(delta: float) -> void:
	var target := -(_stand_h - _crouch_h) if _crouching else 0.0
	if _cam_offset == target:
		set_process(false)
		return
	var new_offset := lerpf(_cam_offset, target, 1.0 - exp(-crouch_transition_speed * delta))
	if absf(new_offset - target) < 0.001:
		new_offset = target
	_cam_offset = new_offset
	camera.position = camera_base_pos + Vector3(0.0, _cam_offset + _land_offset, 0.0) + _head_bob_offset + _applied_extra
	if _cam_offset == target:
		set_process(false)


# ---------- Input & Interaction ----------

func _setup_input_actions() -> void:
	for action in INPUT_KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if InputMap.action_get_events(action).is_empty():
			var ev := InputEventKey.new()
			ev.physical_keycode = INPUT_KEYS[action]
			InputMap.action_add_event(action, ev)


func _input(event: InputEvent) -> void:
	if debug_health_keys and OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F3:
			take_damage(10.0)
		elif event.physical_keycode == KEY_F4:
			heal(10.0)

	if _dead:
		return

	if event.is_action_pressed("inventory") and not event.is_echo():
		if not kontrola_zablokowana:
			_toggle_inventory()
		get_viewport().set_input_as_handled()
		return

	if _inventory_open():
		if event.is_action_pressed("ui_cancel"):
			_toggle_inventory()
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and not kontrola_zablokowana and not kamera_zablokowana:
		rotate_y(-event.relative.x * mouse_sensitivity)
		var dir_y := 1.0 if invert_y else -1.0
		camera.rotation.x = clampf(camera.rotation.x + dir_y * event.relative.y * mouse_sensitivity, -MAX_LOOK_ANGLE, MAX_LOOK_ANGLE)

	if event.is_action_pressed("interact") and not event.is_echo() and not kontrola_zablokowana:
		var target := _get_interact_target()
		if target:
			target.interact(self)

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and not kontrola_zablokowana:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _get_interact_target() -> Object:
	if interact_ray == null or not interact_ray.is_colliding():
		return null
	var target := interact_ray.get_collider()
	return target if (is_instance_valid(target) and target.has_method("interact")) else null


func _create_prompt_label() -> void:
	var hud := CanvasLayer.new()
	hud.layer = 2
	add_child(hud)

	prompt_label = Label.new()
	prompt_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	prompt_label.offset_top = 120.0
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_label.add_theme_font_size_override("font_size", 26)
	prompt_label.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt_label.add_theme_constant_override("outline_size", 8)
	prompt_label.visible = false
	hud.add_child(prompt_label)


func _update_prompt() -> void:
	var target := _get_interact_target()
	prompt_label.visible = target != null and not _inventory_open() and not kontrola_zablokowana
	if target:
		var text = target.get("prompt_text")
		var prefix = target.get("prompt_prefix")
		prompt_label.text = (str(prefix) if prefix != null else "[E] ") + (str(text) if text != null else "Użyj")


# ---------- Audio (Footsteps, Landing, Sprint Loops) ----------

func _get_or_create_audio_player(node_name: String, volume_db: float = 0.0, polyphony: int = 1) -> AudioStreamPlayer:
	var existing := find_child(node_name, true, false)
	var player := existing as AudioStreamPlayer
	if player == null:
		player = AudioStreamPlayer.new()
		player.name = node_name
		add_child(player)
		if existing != null:
			player.stream = existing.get("stream") as AudioStream
	player.volume_db = volume_db
	player.max_polyphony = polyphony
	return player


func _setup_audio_players() -> void:
	footstep_player = _get_or_create_audio_player("FootstepPlayer", footstep_volume_db, 3)
	landing_player = _get_or_create_audio_player("LandingPlayer", landing_volume_db, 2)
	breath_player = _get_or_create_audio_player("BreathPlayer", breath_volume_db)
	heart_player = _get_or_create_audio_player("HeartPlayer", heartbeat_volume_db)
	AudioLoop.zapetl(breath_sound)
	AudioLoop.zapetl(heartbeat_sound)


func _play_footstep() -> void:
	var surface := _get_surface_under_player()
	var streams: Array[AudioStream] = footstep_sounds
	var db_offset := 0.0
	if surface != null and not surface.dzwieki.is_empty():
		streams = surface.dzwieki
		db_offset = surface.glosnosc_db

	if not streams.is_empty():
		footstep_player.stream = streams.pick_random()
	if footstep_player.stream == null:
		return

	footstep_player.pitch_scale = randf_range(0.9, 1.1)
	footstep_player.volume_db = footstep_volume_db + db_offset + (crouch_footstep_db if _crouching else 0.0)
	footstep_player.play()


func _get_surface_under_player() -> PowierzchniaKrokow:
	_last_texture_id = -1
	if powierzchnie.is_empty():
		return null

	var query := PhysicsRayQueryParameters3D.create(
		global_position + Vector3.UP * 0.2,
		global_position + Vector3.DOWN * 3.0,
		world_collision_mask,
		_ray_exclusions
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null

	var collider := hit.get("collider") as Node
	if collider != null:
		var parent := collider.get_parent()
		for surface in powierzchnie:
			if surface != null and surface.grupa != &"":
				if collider.is_in_group(surface.grupa) or (parent != null and parent.is_in_group(surface.grupa)):
					return surface

	var tex_id := _get_terrain_texture_id(hit.position)
	_last_texture_id = tex_id
	if tex_id >= 0:
		for surface in powierzchnie:
			if surface != null and surface.id_tekstury == tex_id:
				return surface
	return null


func _get_terrain_texture_id(pos: Vector3) -> int:
	if terrain == null and not _terrain_searched:
		_terrain_searched = true
		terrain = _find_terrain3d(get_tree().current_scene)
	if terrain == null:
		return -1

	var data = terrain.get("data") if terrain.get("data") != null else terrain.get("storage")
	if data == null:
		return -1

	var height = data.get_height(pos)
	if height == null or is_nan(height) or absf(height - pos.y) > teren_tolerancja_wysokosci:
		return -1

	var tex = data.get_texture_id(pos)
	if not (tex is Vector3) or is_nan(tex.x):
		return -1
	return int(tex.y) if tex.z >= teren_prog_mieszania else int(tex.x)


func _find_terrain3d(node: Node) -> Node3D:
	if node == null:
		return null
	if node.get_class() == "Terrain3D":
		return node as Node3D
	for child in node.get_children():
		var found := _find_terrain3d(child)
		if found != null:
			return found
	return null


func _update_landing_recovery(delta: float) -> void:
	if _land_offset != 0.0:
		_land_offset *= exp(-landing_dip_recovery * delta)
		if absf(_land_offset) < 0.0005:
			_land_offset = 0.0


func _detect_landing(prev_vy: float) -> void:
	var grounded := is_on_floor()
	if grounded and _was_airborne and prev_vy < 0.0:
		var impact_speed := -prev_vy
		_land_offset = -clampf(impact_speed * landing_dip_per_speed, 0.0, landing_dip_max)
		_play_landing_sound(impact_speed)
	_was_airborne = not grounded


func _play_landing_sound(impact_speed: float) -> void:
	if landing_player == null or impact_speed < landing_min_speed:
		return
	var streams: Array[AudioStream] = []
	if not landing_sounds.is_empty():
		streams = landing_sounds
	else:
		var surface := _get_surface_under_player()
		if surface != null and not surface.dzwieki.is_empty():
			streams = surface.dzwieki
		elif not footstep_sounds.is_empty():
			streams = footstep_sounds
		elif footstep_player != null and footstep_player.stream != null:
			streams.append(footstep_player.stream)

	if streams.is_empty():
		return
	landing_player.stream = streams.pick_random()
	landing_player.pitch_scale = landing_pitch * randf_range(0.96, 1.04)
	landing_player.volume_db = landing_volume_db + 8.0 * clampf((impact_speed - landing_min_speed) / 8.0, 0.0, 1.0)
	landing_player.play()


func _update_sprint_audio(delta: float) -> void:
	_sprint_time = (_sprint_time + delta) if _sprinting else 0.0
	_breath_left = _tick_sound_timer(_breath_left, breath_start_delay, breath_recovery_time, delta)
	_heart_left = _tick_sound_timer(_heart_left, heartbeat_start_delay, heartbeat_recovery_time, delta)

	var breath_active := _breath_left > 0.0 or (stamina_enabled and _fatigue > 0.02)
	var breath_db := lerpf(breath_min_volume_db, breath_volume_db, pow(_fatigue, 1.3)) if stamina_enabled else breath_volume_db
	if stamina_enabled and breath_player != null:
		breath_player.pitch_scale = lerpf(breath_pitch_min, breath_pitch_max, _fatigue)
	_drive_loop(breath_player, breath_sound, breath_db, breath_active, delta)

	var heart_active := _heart_left > 0.0 or (stamina_enabled and _fatigue > 0.1)
	var heart_db := lerpf(heartbeat_min_volume_db, heartbeat_volume_db, pow(_fatigue, 1.3)) if stamina_enabled else heartbeat_volume_db
	if stamina_enabled and heart_player != null:
		heart_player.pitch_scale = lerpf(heartbeat_pitch_min, heartbeat_pitch_max, _fatigue)
	_drive_loop(heart_player, heartbeat_sound, heart_db, heart_active, delta)


func _tick_sound_timer(left: float, start_delay: float, recovery: float, delta: float) -> float:
	if _sprinting:
		return maxf(recovery, 0.01) if _sprint_time >= start_delay else left
	return maxf(left - delta, 0.0)


func _drive_loop(player: AudioStreamPlayer, stream: AudioStream, target_db: float, active: bool, delta: float) -> void:
	if player == null or stream == null:
		return
	var fade_speed := absf(target_db - SOUND_SILENT_DB) / maxf(sound_fade_time, 0.05)
	if active:
		if not player.playing:
			var same := player.stream == stream
			player.stream = stream
			if not same or player.volume_db <= SOUND_SILENT_DB:
				player.volume_db = SOUND_SILENT_DB
			player.play()
		player.volume_db = move_toward(player.volume_db, target_db, fade_speed * delta)
	elif player.playing:
		player.volume_db -= fade_speed * delta
		if player.volume_db <= SOUND_SILENT_DB:
			player.stop()


# ---------- Physics Loop ----------

func _physics_process(delta: float) -> void:
	_update_landing_recovery(delta)
	if _dead:
		stop_horizontal(deceleration, delta)
		apply_gravity(delta)
		move_and_slide()
		_h_speed = 0.0
		_moving = false
		_sprinting = false
		_update_stamina(delta)
		_update_head_bob(delta)
		_update_animation()
		_update_sprint_audio(delta)
		_update_health_audio(delta)
		return

	_update_crouch()
	_apply_gravity_and_jump(delta)
	_apply_movement(delta)

	var prev_vy := velocity.y
	step_entity_physics(delta, true)
	_detect_landing(prev_vy)

	_h_speed = _horizontal_speed
	_moving = is_on_floor() and _h_speed > MIN_MOVE_SPEED
	_sprinting = _moving and not _crouching and not _inventory_open() \
			and not kontrola_zablokowana and Input.is_action_pressed("sprint") and _can_sprint()

	_update_stamina(delta)
	_update_head_bob(delta)
	_update_animation()
	_update_sprint_audio(delta)
	_update_health(delta)
	_update_health_audio(delta)
	_update_prompt()


func _apply_gravity_and_jump(delta: float) -> void:
	if not is_on_floor():
		apply_gravity(delta)
		_jump_pending = false
		return

	if _jump_pending:
		_jump_wait -= delta
		if _jump_wait <= 0.0:
			_launch_jump()
		return

	_jumped = false
	if not _crouching and not _inventory_open() and not kontrola_zablokowana and not is_resting() \
			and Input.is_action_just_pressed("jump"):
		var full := HERO_LIB + "/jump"
		if anim_player != null and anim_player.has_animation(full):
			_jump_pending = true
			_jump_wait = anim_player.get_animation(full).length * jump_launch_ratio
			_anim_current = ""
		else:
			_launch_jump()


func _launch_jump() -> void:
	_jump_pending = false
	_jumped = true
	velocity.y = jump_velocity


func _apply_movement(delta: float) -> void:
	var input_dir := Vector2.ZERO
	var jump_blocked := _jump_pending and jump_blocks_movement
	if not _inventory_open() and not kontrola_zablokowana and not is_resting() and not jump_blocked:
		input_dir = Input.get_vector("left", "right", "forward", "back")
	var direction := (basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	var speed := walk_speed
	if _crouching:
		speed = crouch_speed
	elif input_dir != Vector2.ZERO and Input.is_action_pressed("sprint") and _can_sprint() \
			and not kontrola_zablokowana and not is_resting():
		speed = sprint_speed

	var rate := acceleration if direction != Vector3.ZERO else deceleration
	move_horizontal(direction * speed, rate, delta)


func _update_head_bob(delta: float) -> void:
	var target_pos := Vector3.ZERO
	var target_roll := 0.0

	if _moving:
		var amp := head_bob_sprint_multiplier if _sprinting else (head_bob_crouch_multiplier if _crouching else 1.0)
		var roll_amp := head_bob_sprint_roll_multiplier if _sprinting else (head_bob_crouch_multiplier if _crouching else 1.0)
		_bob_time_cam += delta * _h_speed * head_bob_freq * 0.5
		target_pos = Vector3(cos(_bob_time_cam) * head_bob_amount_x * amp, sin(_bob_time_cam * 2.0) * head_bob_amount_y * amp, 0.0)
		target_roll = cos(_bob_time_cam) * head_bob_roll * roll_amp

	var smooth := 1.0 - exp(-head_bob_smooth * delta)
	_head_bob_offset = _head_bob_offset.lerp(target_pos, smooth)
	_applied_extra = _applied_extra.lerp(camera_extra_offset, smooth)
	_head_bob_roll = lerpf(_head_bob_roll, target_roll, smooth)

	var fatigue_intensity := pow(_fatigue, fatigue_effect_power)
	_fatigue_time += delta * (1.0 + fatigue_intensity * 1.5)
	camera.h_offset = sin(_fatigue_time * 1.3) * fatigue_sway_amount * fatigue_intensity + shake_offset.x
	camera.v_offset = sin(_fatigue_time * 2.1) * fatigue_sway_amount * 0.6 * fatigue_intensity + shake_offset.y
	var fatigue_roll := sin(_fatigue_time * 0.9) * fatigue_roll_amount * fatigue_intensity

	camera.rotation.z = _head_bob_roll + fatigue_roll
	camera.position = camera_base_pos + Vector3(0.0, _cam_offset + _land_offset, 0.0) + _head_bob_offset + _applied_extra
