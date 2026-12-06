class_name Flashlight
extends HeldItem
## Held flashlight subclass of HeldItem.
## Handles toggling (F or LMB), battery reload sequence (Hold F, RMB, or Inventory Use),
## battery drain, low-battery flicker, and group registration for AI/Sanity.

const PLAYER_PREFIX := "FlashlightAnim_"
const LIGHT_SOURCE_GROUP := "player_light_sources"
const ITEM_HANDLER_GROUP := "item_use_handlers"

@export var spot_light: SpotLight3D
@export var max_battery: float = 100.0
@export var start_battery_percent: float = 100.0
@export var drain_per_second: float = 0.5
@export var base_energy: float = 3.0
@export var flicker_below: float = 20.0
@export var hold_reload_time: float = 3.0
@export var stun_capable: bool = true
@export var wall_dimming: float = 0.4

@export var battery_item: Item
@export var battery_name: String = "Bateria"
@export var reload_animations: Array[StringName] = [&"BateriaAction", &"CylinderAction", &"Cylinder_001Action"]

@export_group("Flashlight Audio")
@export var reload_sound: AudioStream
@export var reload_sound_delay: float = 0.0
@export var wait_for_sound: bool = true
@export var toggle_sound: AudioStream
@export var flicker_start_sound: AudioStream
@export var dead_sound: AudioStream
@export var no_battery_sound: AudioStream

var battery: float
var is_on: bool = false
var is_busy: bool = false
var dim_factor: float = 1.0

var _anim_players: Array[AnimationPlayer] = []
var _flicker_timer: float = 0.0
var _flicker_sound_played: bool = false
var _hold_active: bool = false
var _hold_timer: float = 0.0
var _hold_handled: bool = false

var _sfx_reload: AudioStreamPlayer
var _sfx_toggle: AudioStreamPlayer
var _sfx_alert: AudioStreamPlayer


func _on_held_ready() -> void:
	add_to_group(ITEM_HANDLER_GROUP)
	battery = max_battery * clampf(start_battery_percent, 0.0, 100.0) / 100.0

	if spot_light == null:
		var lights := find_children("*", "SpotLight3D", true, false)
		if not lights.is_empty():
			spot_light = lights[0] as SpotLight3D
	if spot_light != null:
		spot_light.shadow_enabled = true
	else:
		push_warning("Flashlight '%s': no child SpotLight3D found! Assign 'spot_light' in Inspector." % name)

	for geom in find_children("*", "GeometryInstance3D", true, false):
		(geom as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_sfx_reload = _create_sfx()
	_sfx_toggle = _create_sfx()
	_sfx_alert = _create_sfx()

	_set_light(false)
	_ensure_input_action("flashlight", KEY_F)
	_build_reload_players.call_deferred()


func _create_sfx() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.volume_db = volume_db
	add_child(p)
	return p


func _play_sfx(player: AudioStreamPlayer, stream: AudioStream, delay: float = 0.0) -> void:
	if stream == null:
		return
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	player.stream = stream
	player.play()


func _ensure_input_action(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)


# ---------- HeldItem Overrides ----------

func _on_equip(state: Dictionary) -> void:
	if state.has("battery"):
		battery = clampf(float(state["battery"]), 0.0, max_battery)
	_set_light(battery > 0.0)


func _on_unequip() -> void:
	_reset_hold()
	is_busy = false
	for p in _anim_players:
		if is_instance_valid(p):
			p.stop()
	_set_light(false)


func mozna_schowac() -> bool:
	return not is_busy


func get_state() -> Dictionary:
	return {"battery": battery}


func _on_primary_use() -> bool:
	if is_busy:
		return false
	_toggle_light()
	return true


func _on_secondary_use() -> void:
	if not is_busy:
		probuj_przeladowac()


func _on_wall_proximity_changed(ratio: float) -> void:
	dim_factor = 1.0 - wall_dimming * ratio
	if is_on and spot_light != null:
		spot_light.light_energy = _effective_energy()


# ---------- Generic Capabilities (Used by Item, Lowca, Poczytalnosc) ----------

func try_consume_inventory_item(candidate: Item) -> bool:
	if not jest_bateria(candidate) or not can_recharge():
		return false
	# Close inventory UI if open, then run the full 3D reload animation
	if owner_player != null and owner_player.has_method("_inventory_open") and owner_player.call("_inventory_open"):
		owner_player.call("_toggle_inventory")
	# Ensure flashlight is equipped in hand before running animation
	if not _equipped and owner_player != null and owner_player.get("hand") != null:
		owner_player.get("hand").call("wyposaz_obsluge", self)
	call_deferred("reload_flashlight")
	return true


func is_emitting_light() -> bool:
	return _equipped and is_on and spot_light != null and spot_light.light_energy > 0.01


func get_illumination_range() -> float:
	return spot_light.spot_range if (is_emitting_light() and spot_light != null) else 0.0


func can_stun_enemies() -> bool:
	return stun_capable and is_emitting_light()


func can_recharge() -> bool:
	return not is_busy and battery < max_battery - 0.01


func charge_battery(amount: float) -> void:
	battery = clampf(battery + amount, 0.0, max_battery)
	if battery / max_battery * 100.0 >= flicker_below:
		_flicker_sound_played = false


# ---------- Light & Input ----------

func _effective_energy() -> float:
	return base_energy * dim_factor


func _set_light(state: bool) -> void:
	is_on = state
	if spot_light != null:
		spot_light.visible = state
		spot_light.light_energy = _effective_energy() if state else 0.0
	if state:
		if not is_in_group(LIGHT_SOURCE_GROUP):
			add_to_group(LIGHT_SOURCE_GROUP)
	elif is_in_group(LIGHT_SOURCE_GROUP):
		remove_from_group(LIGHT_SOURCE_GROUP)


func _toggle_light() -> void:
	if not _equipped or is_busy:
		return
	if is_on:
		_set_light(false)
		_play_sfx(_sfx_toggle, toggle_sound)
	elif battery > 0.0:
		_set_light(true)
		_play_sfx(_sfx_toggle, toggle_sound)


func _reset_hold() -> void:
	_hold_active = false
	_hold_handled = false
	_hold_timer = 0.0


func _is_input_blocked() -> bool:
	return owner_player != null and owner_player.has_method("moze_sterowac") and not owner_player.call("moze_sterowac")


func _unhandled_input(event: InputEvent) -> void:
	if not _equipped or is_busy or _is_input_blocked():
		return
	if event.is_action_pressed("flashlight") and not event.is_echo():
		_hold_active = true
		_hold_timer = 0.0
		_hold_handled = false
	elif event.is_action_released("flashlight"):
		if _hold_active and not _hold_handled:
			_toggle_light()
		_reset_hold()


func _process(delta: float) -> void:
	if not _equipped:
		_reset_hold()
		return

	if _hold_active and _is_input_blocked():
		_reset_hold()

	if _hold_active and not _hold_handled and not is_busy:
		_hold_timer += delta
		if _hold_timer >= hold_reload_time:
			_hold_handled = true
			probuj_przeladowac()

	if not is_on or is_busy:
		return

	battery = maxf(battery - drain_per_second * delta, 0.0)
	if battery <= 0.0:
		_set_light(false)
		_play_sfx(_sfx_alert, dead_sound)
		return

	var pct := battery / max_battery * 100.0
	if pct < flicker_below:
		if not _flicker_sound_played:
			_flicker_sound_played = true
			_play_sfx(_sfx_alert, flicker_start_sound)
		_flicker_timer -= delta
		if _flicker_timer <= 0.0:
			var strength := 1.0 - pct / flicker_below
			_flicker_timer = randf_range(0.03, lerpf(0.5, 0.12, strength))
			if spot_light != null:
				spot_light.light_energy = 0.0 if randf() < 0.15 + strength * 0.45 else _effective_energy() * randf_range(0.25, 1.0)
	elif spot_light != null:
		spot_light.light_energy = _effective_energy()


# ---------- Battery Reload ----------

func jest_bateria(candidate: Item) -> bool:
	if candidate == null:
		return false
	if battery_item != null and (candidate == battery_item or (candidate.resource_path != "" and candidate.resource_path == battery_item.resource_path)):
		return true
	var target := battery_name.strip_edges().to_lower()
	return target != "" and candidate.nazwa.strip_edges().to_lower() == target


func probuj_przeladowac() -> void:
	if not _equipped or is_busy or not can_recharge():
		return
	var inv := get_node_or_null("/root/Inventory")
	if inv == null:
		return

	var bat := battery_item
	if bat == null:
		for slot in inv.sloty:
			if slot != null and slot.item != null and jest_bateria(slot.item):
				bat = slot.item
				break

	if bat == null or inv.ile(bat) <= 0:
		_play_sfx(_sfx_alert, no_battery_sound)
		return

	inv.usun_item(bat, 1)
	reload_flashlight()


func reload_flashlight() -> void:
	if is_busy:
		return
	is_busy = true
	_set_light(false)
	await _play_reload_sequence()
	charge_battery(max_battery)
	_reset_hold()
	is_busy = false
	if _equipped and battery > 0.0:
		_set_light(true)


# ---------- Reload Animation Rigging ----------

func _build_reload_players() -> void:
	for old in _anim_players:
		if is_instance_valid(old):
			old.queue_free()
	_anim_players.clear()

	var source_players: Array[AnimationPlayer] = []
	for child in find_children("*", "AnimationPlayer", true, false):
		if not String(child.name).begins_with(PLAYER_PREFIX):
			source_players.append(child as AnimationPlayer)

	var used_keys: Array[String] = []
	for idx in reload_animations.size():
		var anim_name := reload_animations[idx]
		var found := _find_animation(source_players, anim_name, used_keys)
		if found.is_empty():
			_anim_players.append(null)
			continue

		var src: AnimationPlayer = found["player"]
		var key: StringName = found["key"]
		used_keys.append(String(key))

		var root := src.get_node_or_null(src.root_node)
		if root == null:
			_anim_players.append(null)
			continue

		var anim: Animation = src.get_animation(key).duplicate()
		anim.loop_mode = Animation.LOOP_NONE
		_sanitize_tracks(anim, root)

		var lib := AnimationLibrary.new()
		lib.add_animation(anim_name, anim)

		var player := AnimationPlayer.new()
		player.name = PLAYER_PREFIX + str(idx)
		src.get_parent().add_child(player)
		player.root_node = src.root_node
		player.add_animation_library(&"", lib)
		_anim_players.append(player)


func _find_animation(players: Array[AnimationPlayer], anim_name: StringName, used: Array[String]) -> Dictionary:
	var wanted := String(anim_name).strip_edges().to_lower()
	var stripped := wanted.trim_suffix("action")
	for p in players:
		for full in p.get_animation_list():
			var lower := String(full).strip_edges().to_lower()
			if lower == wanted or lower.ends_with("/" + wanted):
				return {"player": p, "key": full}
	for p in players:
		for full in p.get_animation_list():
			if used.has(String(full)):
				continue
			var lower := String(full).strip_edges().to_lower()
			if lower.begins_with(stripped) or lower.contains("/" + stripped):
				return {"player": p, "key": full}
	return {}


func _sanitize_tracks(anim: Animation, root: Node) -> void:
	for i in range(anim.get_track_count() - 1, -1, -1):
		var path := anim.track_get_path(i)
		var names := path.get_concatenated_names()
		if names == "":
			continue
		var subnames := path.get_concatenated_subnames()
		var node := root.get_node_or_null(NodePath(names))
		if node == null:
			var leaf := String(path.get_name(path.get_name_count() - 1)).strip_edges()
			node = root.find_child(leaf, true, false)
			if node == null:
				anim.remove_track(i)
				continue
			var fixed := String(root.get_path_to(node)) + (":" + subnames if subnames != "" else "")
			anim.track_set_path(i, NodePath(fixed))

		if node == spot_light or subnames.begins_with("light_energy"):
			anim.remove_track(i)


func _play_reload_sequence() -> void:
	var max_len := 0.0
	for i in _anim_players.size():
		var p := _anim_players[i]
		if is_instance_valid(p):
			var anim_name := reload_animations[i]
			p.stop()
			p.play(anim_name)
			max_len = maxf(max_len, p.get_animation(anim_name).length)

	var sound_len := 0.0
	if reload_sound != null:
		sound_len = reload_sound_delay + reload_sound.get_length()
		_play_sfx(_sfx_reload, reload_sound, reload_sound_delay)

	if max_len > 0.0:
		await get_tree().create_timer(max_len + 0.05).timeout

	for p in _anim_players:
		if is_instance_valid(p):
			p.stop()
			p.clear_caches()
	restore_rest_pose()
	await get_tree().process_frame
	restore_rest_pose()

	if wait_for_sound and sound_len - max_len - 0.05 > 0.0:
		await get_tree().create_timer(sound_len - max_len - 0.05).timeout
