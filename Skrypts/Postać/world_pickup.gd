class_name WorldPickup
extends PhysicsBody3D
## Generic interactable world item (StaticBody3D / RigidBody3D).
## Transfers its assigned Item resource and instance state into Inventory on interact.

@export var prompt_text: String = "Podnieś"
@export var item: Item
@export var amount: int = 1
@export var root_to_free: Node

## Per-instance state preserved across drop/pickup cycles (e.g., {"battery": 65.0}).
var item_state: Dictionary = {}


func configure_dropped(dropped_item: Item, state: Dictionary, root: Node) -> void:
	item = dropped_item
	amount = 1
	item_state = state.duplicate()
	root_to_free = root


func interact(_player: Node) -> void:
	if item == null:
		push_warning("WorldPickup '%s': 'item' resource is not assigned." % name)
		return

	var target_root := _resolve_root_to_free()
	_cache_fallback_template(target_root)

	if not Inventory.dodaj(item, amount, item_state):
		return

	target_root.queue_free()


## Caches a scene duplicate if 'world_scene_path' was not set on the Item resource.
func _cache_fallback_template(target_root: Node) -> void:
	if item.world_scene_path != "":
		return
	var copy := target_root.duplicate() as Node3D
	if copy == null:
		return
	if is_instance_valid(item.szablon) and not item.szablon.is_inside_tree():
		item.szablon.queue_free()
	item.szablon = copy


func _resolve_root_to_free() -> Node:
	if is_instance_valid(root_to_free):
		return root_to_free
	var parent := get_parent()
	if parent != null and parent != get_tree().current_scene and parent.scene_file_path != "":
		return parent
	return self
