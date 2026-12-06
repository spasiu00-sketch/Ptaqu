class_name HeldItem
extends Node3D
## Generic base class for any 3D item held in the player's hand rig (RekaPrzedmiotow).

signal uzyto

@export var nazwa_przedmiotu: String = ""
@export var item: Item
@export var zawsze_dostepny: bool = false
@export var consume_on_use: bool = false

@export_group("Primary Use (LMB)")
@export var cooldown: float = 0.5
@export var use_sound: AudioStream
@export var volume_db: float = 0.0
@export var anim_player: AnimationPlayer
@export var use_animation: StringName = &""
@export var flash_light: Light3D
@export var flash_duration: float = 0.08

var owner_player: CharacterBody3D
var _sfx: AudioStreamPlayer
var _equipped: bool = false
var _next_use_ms: int = 0
var _flash_tween: Tween
var _rest_poses: Dictionary = {}


func _ready() -> void:
	_sfx = AudioStreamPlayer.new()
	_sfx.volume_db = volume_db
	add_child(_sfx)

	if anim_player == null:
		var players := find_children("*", "AnimationPlayer", true, false)
		if not players.is_empty():
			anim_player = players[0] as AnimationPlayer
	if flash_light != null:
		flash_light.visible = false

	_disable_collisions(self)
	for child in find_children("*", "Node3D", true, false):
		_rest_poses[child] = (child as Node3D).transform
	_on_held_ready()


func _on_held_ready() -> void:
	pass


func _disable_collisions(node: Node) -> void:
	if node is CollisionObject3D:
		node.collision_layer = 0
		node.collision_mask = 0
	for child in node.get_children():
		_disable_collisions(child)


# ---------- HandController Contract ----------

func czy_dostepny() -> bool:
	if zawsze_dostepny:
		return true
	if item == null:
		return false
	var inv := get_node_or_null("/root/Inventory")
	return inv != null and bool(inv.ma(item))


func equip(state: Dictionary = {}) -> void:
	_equipped = true
	_on_equip(state)


func unequip() -> void:
	_equipped = false
	if anim_player != null:
		anim_player.stop()
	_stop_flash()
	restore_rest_pose()
	_on_unequip()


func mozna_schowac() -> bool:
	return true


func get_state() -> Dictionary:
	return {}


func uzyj_glowny() -> void:
	if not _equipped:
		return
	var now := Time.get_ticks_msec()
	if now < _next_use_ms:
		return
	_next_use_ms = now + int(maxf(cooldown, 0.05) * 1000.0)

	if not _on_primary_use():
		return

	if use_sound != null:
		_sfx.stream = use_sound
		_sfx.volume_db = volume_db
		_sfx.play()
	if anim_player != null and use_animation != &"" and anim_player.has_animation(use_animation):
		anim_player.stop()
		restore_rest_pose()
		anim_player.play(use_animation)
	if flash_light != null:
		_trigger_flash()

	uzyto.emit()
	if consume_on_use and item != null:
		var inv := get_node_or_null("/root/Inventory")
		if inv != null:
			inv.usun_item(item, 1)


func use_secondary() -> void:
	if _equipped:
		_on_secondary_use()


func notify_wall_proximity(ratio: float) -> void:
	_on_wall_proximity_changed(ratio)


# ---------- Virtual Overrides for Subclasses ----------

func _on_equip(_state: Dictionary) -> void:
	pass


func _on_unequip() -> void:
	pass


func _on_primary_use() -> bool:
	if item != null and owner_player != null:
		return item.uzyj(owner_player)
	return true


func _on_secondary_use() -> void:
	pass


func _on_wall_proximity_changed(_ratio: float) -> void:
	pass


# ---------- Helpers ----------

func get_display_name() -> String:
	if nazwa_przedmiotu != "":
		return nazwa_przedmiotu
	return item.nazwa if item != null else name


func _trigger_flash() -> void:
	flash_light.visible = true
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_interval(maxf(flash_duration, 0.01))
	_flash_tween.tween_callback(_stop_flash)


func _stop_flash() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	if flash_light != null and is_instance_valid(flash_light):
		flash_light.visible = false


func restore_rest_pose() -> void:
	for node in _rest_poses:
		if is_instance_valid(node):
			(node as Node3D).transform = _rest_poses[node]
