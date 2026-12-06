class_name Poczytalnosc
extends Node
## Player Sanity System (child of Gracz).
## Tracks sanity drain/recovery from lighting, hallucinations, and enemy threat,
## and scales fear effects (eyes, shadow creature, flickering lights, glitches, audio, screen shader).

signal zmieniono(aktualna: float, maksimum: float)
signal wyczerpana

const AudioLoop := preload("res://Skrypts/MENU/audio_loop.gd")
const EkranPoczytalnosciScript := preload("res://Skrypts/Postać/poczytalnosc_ekran.gd")

const OVERLAY_SHADER := """
shader_type canvas_item;

uniform sampler2D ekran : hint_screen_texture, repeat_disable, filter_linear;
uniform float sila : hint_range(0.0, 1.0) = 0.0;
uniform float puls : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - 0.5;
	float d = length(dir);

	float wave = smoothstep(0.5, 1.0, sila);
	uv += vec2(sin(uv.y * 18.0 + TIME * 2.0), cos(uv.x * 14.0 + TIME * 1.7)) * 0.0035 * wave;

	float ab = sila * 0.006 * (0.4 + d);
	vec3 col;
	col.r = texture(ekran, uv + dir * ab).r;
	col.g = texture(ekran, uv).g;
	col.b = texture(ekran, uv - dir * ab).b;

	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(lum), sila * 0.5);
	col = mix(col, col * vec3(0.85, 1.0, 0.9), sila * 0.5);

	float v = smoothstep(0.3, 0.85, d);
	col *= 1.0 - v * sila * (0.5 + 0.3 * puls);

	COLOR = vec4(col, 1.0);
}
"""

@export var wlaczona: bool = true
@export var maksimum: float = 100.0
@export_range(0.0, 100.0, 1.0) var start_procent: float = 100.0

@export_group("Drain & Recovery (per second)")
@export var spadek_w_ciemnosci: float = 0.45
@export var spadek_przy_oczach: float = 0.6
@export var spadek_przy_wrogu: float = 4.0
@export var regeneracja_w_swietle: float = 1.2
@export var min_energia_lampy: float = 0.2
@export_range(0.1, 1.0, 0.05) var zasieg_lampy_mnoznik: float = 0.7
@export var lampa_wymaga_widocznosci: bool = true
@export_flags_3d_physics var maska_scian: int = 1
@export var obrazenia_przy_zerze: float = 1.0

@export_group("UI & Effects")
@export var ekran_wlaczony: bool = true
@export var skutki_wlaczone: bool = true
@export var oczy_mnoznik_przerwy: float = 0.15
@export var stwor_mnoznik_szansy: float = 5.0
@export var lampy_mnoznik_przerwy: float = 0.25
@export var glitche_na_minute_max: float = 3.0
@export var latarka_zuzycie_max: float = 1.5
@export var nakladka_wlaczona: bool = true

@export_group("Audio")
@export var szepty: Array[AudioStream] = []
@export var szept_przerwa_max: float = 25.0
@export var szept_przerwa_min: float = 6.0
@export var szept_glosnosc_min_db: float = -20.0
@export var szept_glosnosc_max_db: float = -4.0
@export var dzwiek_serca: AudioStream
@export var serce_glosnosc_db: float = -8.0

var gracz: Gracz
var wartosc: float = 100.0
var zmiana_na_s: float = 0.0

var _insanity: float = 0.0          # 0.0 (calm) .. 1.0 (madness)
var _w_swietle: bool = false        # Read by DebugMenu via .get()
var _scene_lights: Array[Light3D] = []
var _flicker_lights: Array[MigotanieSwiatla] = []
var _creature: CzarnyStwor
var _glitch_node: GlitchKamery
var _base_values: Dictionary = {}

var _light_check_timer: float = 0.0
var _target_refresh_timer: float = 0.0
var _effects_timer: float = 0.0
var _zero_damage_timer: float = 0.0
var _whisper_timer: float = 15.0
var _elapsed: float = 0.0
var _zero_emitted: bool = false
var _effects_applied: bool = false

var _hud_bar: EkranPoczytalnosci
var _overlay_layer: CanvasLayer
var _buffer_copy: BackBufferCopy
var _overlay_rect: ColorRect
var _overlay_mat: ShaderMaterial
var _whisper_player: AudioStreamPlayer3D
var _heart_player: AudioStreamPlayer


func _ready() -> void:
	add_to_group("poczytalnosc")
	gracz = get_parent() as Gracz
	if gracz == null:
		push_warning("Poczytalnosc: node must be a child of Gracz.")
		set_process(false)
		return

	wartosc = maksimum * clampf(start_procent, 0.0, 100.0) / 100.0
	_insanity = 1.0 - wartosc / maxf(maksimum, 0.001)
	_setup_overlay()
	_setup_hud()
	_setup_audio()
	_refresh_targets.call_deferred()


# ---------- Public API ----------

func zmniejsz(amount: float) -> void:
	ustaw(wartosc - amount)


func zwieksz(amount: float) -> void:
	ustaw(wartosc + amount)


func ustaw(new_value: float) -> void:
	wartosc = clampf(new_value, 0.0, maksimum)
	_insanity = 1.0 - wartosc / maxf(maksimum, 0.001)
	zmieniono.emit(wartosc, maksimum)
	if wartosc <= 0.0 and not _zero_emitted:
		_zero_emitted = true
		wyczerpana.emit()
	elif wartosc > 0.0:
		_zero_emitted = false


func szok(amount: float, with_glitch: bool = true) -> void:
	zmniejsz(amount)
	if with_glitch:
		var g := _get_or_create_glitch()
		if g != null:
			g.trigger(0.25, 0.8)


func poziom_strachu() -> float:
	return _insanity


func procent() -> float:
	return wartosc / maxf(maksimum, 0.001) * 100.0


# ---------- Debug Input ----------

func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F7:
			zmniejsz(10.0)
		elif event.physical_keycode == KEY_F8:
			zwieksz(10.0)


# ---------- Main Loop ----------

func _process(delta: float) -> void:
	if not wlaczona or gracz == null or not is_instance_valid(gracz) or gracz.is_dead():
		zmiana_na_s = 0.0
		_update_overlay(0.0)
		return
	_elapsed += delta

	_light_check_timer -= delta
	if _light_check_timer <= 0.0:
		_light_check_timer = 0.25
		_w_swietle = _is_in_scene_light()

	_target_refresh_timer -= delta
	if _target_refresh_timer <= 0.0:
		_target_refresh_timer = 4.0
		_refresh_targets()

	zmiana_na_s = _compute_rate_per_second()
	ustaw(wartosc + zmiana_na_s * delta)

	if skutki_wlaczone:
		_effects_applied = true
		_effects_timer -= delta
		if _effects_timer <= 0.0:
			_effects_timer = 0.5
			_apply_fear_effects()
		_tick_random_glitch(delta)
		_tick_whispers(delta)
		_tick_heartbeat()
		_update_overlay(_insanity)
	else:
		if _effects_applied:
			_effects_applied = false
			_restore_base_values()
			if _heart_player != null and _heart_player.playing:
				_heart_player.stop()
		_update_overlay(0.0)

	if obrazenia_przy_zerze > 0.0 and wartosc <= 0.0:
		_zero_damage_timer += delta
		if _zero_damage_timer >= 3.0:
			_zero_damage_timer = 0.0
			gracz.take_damage(obrazenia_przy_zerze * 3.0)
	else:
		_zero_damage_timer = 0.0


func _compute_rate_per_second() -> float:
	var threat := _get_max_enemy_threat()
	var rate := 0.0
	var active_light: HeldItem = gracz.get_active_light_source()

	if _w_swietle:
		rate = regeneracja_w_swietle
	elif active_light != null:
		# Any active held light stabilizes sanity unless its power is critically low
		var max_bat = active_light.get("max_battery")
		var cur_bat = active_light.get("battery")
		var flicker_pct = active_light.get("flicker_below")
		if max_bat != null and cur_bat != null and flicker_pct != null and float(max_bat) > 0.0:
			var pct := float(cur_bat) / float(max_bat) * 100.0
			rate = 0.0 if pct >= float(flicker_pct) else -spadek_w_ciemnosci * 0.5
		else:
			rate = 0.0
	else:
		rate = -spadek_w_ciemnosci

	if rate > 0.0 and threat > 0.2:
		rate = 0.0
	rate -= float(_count_active_eyes()) * spadek_przy_oczach
	rate -= threat * spadek_przy_wrogu
	return rate


func _get_max_enemy_threat() -> float:
	var max_threat := 0.0
	for enemy in get_tree().get_nodes_in_group("wrog"):
		if enemy.has_method("zagrozenie"):
			max_threat = maxf(max_threat, float(enemy.call("zagrozenie")))
	return max_threat


func _count_active_eyes() -> int:
	var eyes = gracz.oczy
	if eyes == null or not is_instance_valid(eyes):
		return 0
	var slots = eyes.get("_sloty")
	if not (slots is Array):
		return 0
	for s in slots:
		if s is Dictionary and s.get("aktywny", false) and not s.get("zanika", false):
			return 1
	return 0


func _is_in_scene_light() -> bool:
	var target_pos := gracz.global_position + Vector3.UP
	for light in _scene_lights:
		if not is_instance_valid(light) or not light.is_visible_in_tree() or light.light_energy < min_energia_lampy:
			continue
		var light_range := 0.0
		if light is OmniLight3D:
			light_range = (light as OmniLight3D).omni_range
		elif light is SpotLight3D:
			light_range = (light as SpotLight3D).spot_range
		else:
			continue

		if light.global_position.distance_to(target_pos) > light_range * zasieg_lampy_mnoznik:
			continue
		if lampa_wymaga_widocznosci and not _has_clear_line(light.global_position, target_pos):
			continue
		return true
	return false


func _has_clear_line(from: Vector3, to: Vector3) -> bool:
	var dir := to - from
	var dist := dir.length()
	if dist < 0.8:
		return true
	var start := from + dir / dist * 0.4
	var query := PhysicsRayQueryParameters3D.create(start, to, maska_scian, [gracz.get_rid()])
	return gracz.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# ---------- Effect Targets & Scaling ----------

func _get_scene_root() -> Node:
	var scene := get_tree().current_scene
	return scene if scene != null else get_tree().root


func _refresh_targets() -> void:
	if gracz == null:
		return
	var root := _get_scene_root()

	_scene_lights.clear()
	_flicker_lights.clear()
	for node in root.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light == null or light is DirectionalLight3D or gracz.is_ancestor_of(light):
			continue
		_scene_lights.append(light)
		if light is MigotanieSwiatla:
			_flicker_lights.append(light as MigotanieSwiatla)

	if not is_instance_valid(_creature):
		_creature = null
		for child in gracz.get_children():
			if child is CzarnyStwor:
				_creature = child as CzarnyStwor
				break

	if not is_instance_valid(_glitch_node):
		_glitch_node = null
		for node in root.find_children("*", "CanvasLayer", true, false):
			if node is GlitchKamery:
				_glitch_node = node as GlitchKamery
				break


func _get_or_create_glitch() -> GlitchKamery:
	if is_instance_valid(_glitch_node):
		return _glitch_node
	var root := _get_scene_root()
	if root == null:
		return null
	_glitch_node = GlitchKamery.new()
	root.add_child(_glitch_node)
	return _glitch_node


func _scale_property(obj: Object, prop: StringName, multiplier: float, min_val: float = -INF, max_val: float = INF) -> void:
	var id := obj.get_instance_id()
	if not _base_values.has(id):
		_base_values[id] = {}
	var prop_map: Dictionary = _base_values[id]
	var current := float(obj.get(prop))
	var entry: Dictionary = prop_map.get(prop, {})
	if entry.is_empty() or not is_equal_approx(current, float(entry["written"])):
		entry = {"base": current, "written": current}
	var scaled := clampf(float(entry["base"]) * multiplier, min_val, max_val)
	obj.set(prop, scaled)
	entry["written"] = scaled
	prop_map[prop] = entry


func _restore_base_values() -> void:
	for id in _base_values:
		var obj := instance_from_id(id)
		if obj == null:
			continue
		var prop_map: Dictionary = _base_values[id]
		for prop in prop_map:
			var entry: Dictionary = prop_map[prop]
			if is_equal_approx(float(obj.get(prop)), float(entry["written"])):
				obj.set(prop, entry["base"])
				entry["written"] = float(entry["base"])


func _apply_fear_effects() -> void:
	var t := _insanity

	var eyes = gracz.oczy
	if eyes != null and is_instance_valid(eyes):
		var interval_mult := lerpf(1.0, oczy_mnoznik_przerwy, t)
		_scale_property(eyes, &"min_przerwa", interval_mult)
		_scale_property(eyes, &"max_przerwa", interval_mult)

	if is_instance_valid(_creature):
		_scale_property(_creature, &"szansa", lerpf(1.0, stwor_mnoznik_szansy, t), 0.0, 1.0)

	var flicker_mult := lerpf(1.0, lampy_mnoznik_przerwy, t)
	for fl in _flicker_lights:
		if is_instance_valid(fl):
			_scale_property(fl, &"spokoj_min", flicker_mult)
			_scale_property(fl, &"spokoj_max", flicker_mult)
			_scale_property(fl, &"szansa_ciemnosci", lerpf(1.0, 2.0, t), 0.0, 1.0)

	var active_light: HeldItem = gracz.get_active_light_source()
	if active_light != null and active_light.get("drain_per_second") != null:
		_scale_property(active_light, &"drain_per_second", lerpf(1.0, latarka_zuzycie_max, t))


func _tick_random_glitch(delta: float) -> void:
	if _insanity < 0.3:
		return
	var chance_per_sec := _insanity * _insanity * glitche_na_minute_max / 60.0
	if randf() < chance_per_sec * delta:
		var g := _get_or_create_glitch()
		if g != null:
			g.trigger(randf_range(0.1, 0.3), randf_range(0.4, 0.9))


# ---------- HUD, Overlay & Audio ----------

func _setup_hud() -> void:
	if not ekran_wlaczony:
		return
	_hud_bar = EkranPoczytalnosciScript.new()
	_hud_bar.name = "EkranPoczytalnosci"
	_hud_bar.poczytalnosc = self
	add_child(_hud_bar)


func _setup_overlay() -> void:
	if not nakladka_wlaczona:
		return
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 1
	add_child(_overlay_layer)

	var shader := Shader.new()
	shader.code = OVERLAY_SHADER
	_overlay_mat = ShaderMaterial.new()
	_overlay_mat.shader = shader

	_buffer_copy = BackBufferCopy.new()
	_buffer_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_buffer_copy.visible = false
	_overlay_layer.add_child(_buffer_copy)

	_overlay_rect = ColorRect.new()
	_overlay_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_rect.material = _overlay_mat
	_overlay_rect.visible = false
	_overlay_layer.add_child(_overlay_rect)


func _update_overlay(strength: float) -> void:
	if _overlay_rect == null:
		return
	var active := strength > 0.03
	_overlay_rect.visible = active
	_buffer_copy.visible = active
	if not active:
		return
	var pulse := 0.5 + 0.5 * sin(_elapsed * lerpf(1.5, 5.0, strength) * PI)
	_overlay_mat.set_shader_parameter("sila", strength)
	_overlay_mat.set_shader_parameter("puls", pulse)


func _setup_audio() -> void:
	_whisper_player = AudioStreamPlayer3D.new()
	_whisper_player.top_level = true
	_whisper_player.unit_size = 4.0
	add_child(_whisper_player)

	_heart_player = AudioStreamPlayer.new()
	_heart_player.volume_db = -60.0
	add_child(_heart_player)
	if dzwiek_serca != null and not AudioLoop.zapetl(dzwiek_serca):
		_heart_player.finished.connect(_heart_player.play)


func _tick_whispers(delta: float) -> void:
	if szepty.is_empty() or _insanity < 0.3:
		return
	_whisper_timer -= delta
	if _whisper_timer > 0.0 or _whisper_player.playing:
		return
	var k := clampf((_insanity - 0.3) / 0.7, 0.0, 1.0)
	_whisper_timer = randf_range(0.7, 1.3) * lerpf(szept_przerwa_max, szept_przerwa_min, k)
	var dir := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
	_whisper_player.global_position = gracz.global_position + dir * randf_range(1.5, 3.5) + Vector3.UP * 1.4
	_whisper_player.stream = szepty.pick_random()
	_whisper_player.volume_db = lerpf(szept_glosnosc_min_db, szept_glosnosc_max_db, _insanity)
	_whisper_player.pitch_scale = randf_range(0.85, 1.05)
	_whisper_player.play()


func _tick_heartbeat() -> void:
	if dzwiek_serca == null:
		return
	var player_heart := gracz.heart_player
	if player_heart != null and player_heart.playing:
		if _heart_player.playing:
			_heart_player.stop()
		return
	var k := clampf((_insanity - 0.5) / 0.5, 0.0, 1.0)
	if k > 0.01:
		if not _heart_player.playing:
			_heart_player.stream = dzwiek_serca
			_heart_player.play()
		_heart_player.volume_db = lerpf(-40.0, serce_glosnosc_db, k)
		_heart_player.pitch_scale = lerpf(0.9, 1.3, k)
	elif _heart_player.playing:
		_heart_player.stop()
