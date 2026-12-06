class_name Item
extends Resource
## Pure data definition for any inventory item (.tres).
## Handles metadata, generic inventory-menu usage, and 3D world dropping.

const DROP_DISTANCE := 1.0
const WALL_MARGIN := 0.3
const DROP_NOISE_RADIUS := 5.0

@export var nazwa: String = "Item"
@export_multiline var opis: String = ""
@export var ikona: Texture2D
@export var stackowalny: bool = false
@export_range(1, 99) var max_stack: int = 1
@export var uzywalny: bool = false

@export_group("World Representation")
@export_file("*.tscn") var world_scene_path: String = ""

var szablon: Node3D = null


## Generic inventory-menu use: delegates to any node in group "item_use_handlers"
## (such as an equipped Flashlight accepting batteries, or player health/sanity handlers).
func uzyj(player: Node) -> bool:
	if not uzywalny or player == null:
		return false
	for handler in player.get_tree().get_nodes_in_group("item_use_handlers"):
		if handler.has_method("try_consume_inventory_item") and handler.call("try_consume_inventory_item", self):
			return true
	return false


## Instantiates a fresh 3D model from world_scene_path (or cached template fallback).
func instantiate_world_scene() -> Node3D:
	if world_scene_path != "" and ResourceLoader.exists(world_scene_path):
		var packed := load(world_scene_path) as PackedScene
		if packed != null:
			return packed.instantiate() as Node3D
	if szablon != null and is_instance_valid(szablon):
		return szablon.duplicate() as Node3D
	return null


## Spawns the item's 3D world scene in front of the player with preserved instance state.
func wyrzuc(player: Node3D, item_state: Dictionary = {}) -> bool:
	if player == null:
		return false

	var instance := instantiate_world_scene()
	if instance == null:
		push_warning("Item '%s': missing 'world_scene_path' (or cached template) for dropping." % nazwa)
		return false

	var bodies := _find_rigid_bodies(instance)
	var drop_pos := _find_drop_point(player, not bodies.is_empty())

	player.get_tree().current_scene.add_child(instance)
	instance.global_rotation.y = player.global_rotation.y
	instance.global_position = drop_pos
	_align_bottom_to_point(instance, drop_pos)

	if not _inject_pickup_data(instance, item_state, instance):
		push_warning("Item '%s': spawned scene has no WorldPickup script; cannot be picked back up." % nazwa)

	_apply_throw_impulse(player, bodies)
	Halas.zrob(player, drop_pos, DROP_NOISE_RADIUS)
	return true


func _find_rigid_bodies(root: Node) -> Array[RigidBody3D]:
	var result: Array[RigidBody3D] = []
	if root is RigidBody3D:
		result.append(root as RigidBody3D)
	for child in root.find_children("*", "RigidBody3D", true, false):
		result.append(child as RigidBody3D)
	return result


func _apply_throw_impulse(player: Node3D, bodies: Array[RigidBody3D]) -> void:
	if bodies.is_empty():
		return
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var player_vel := (player as CharacterBody3D).velocity if player is CharacterBody3D else Vector3.ZERO
	for body in bodies:
		body.sleeping = false
		body.linear_velocity = forward * 2.0 + Vector3.UP + player_vel
		body.angular_velocity = Vector3(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))


func _inject_pickup_data(node: Node, item_state: Dictionary, root: Node) -> bool:
	if node.has_method("configure_dropped"):
		node.configure_dropped(self, item_state, root)
		return true
	for child in node.get_children():
		if _inject_pickup_data(child, item_state, root):
			return true
	return false


func _find_drop_point(player: Node3D, in_midair: bool) -> Vector3:
	var space := player.get_world_3d().direct_space_state
	var cam := player.get_viewport().get_camera_3d()
	var origin := cam.global_position if cam != null else player.global_position + Vector3.UP * 1.5

	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var exclude: Array[RID] = []
	if player is CollisionObject3D:
		exclude.append((player as CollisionObject3D).get_rid())

	var dist := DROP_DISTANCE
	var wall_query := PhysicsRayQueryParameters3D.create(origin, origin + forward * DROP_DISTANCE)
	wall_query.exclude = exclude
	var wall_hit := space.intersect_ray(wall_query)
	if not wall_hit.is_empty():
		dist = maxf(origin.distance_to(wall_hit["position"]) - WALL_MARGIN, 0.2)

	var target := origin + forward * dist
	if in_midair:
		return target + Vector3.DOWN * 0.4

	var floor_query := PhysicsRayQueryParameters3D.create(target, target + Vector3.DOWN * 4.0)
	floor_query.exclude = exclude
	var floor_hit := space.intersect_ray(floor_query)
	return floor_hit["position"] if not floor_hit.is_empty() else player.global_position + forward * dist


func _align_bottom_to_point(root: Node3D, point: Vector3) -> void:
	var combined := AABB()
	var has_bounds := false
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var geom := node as GeometryInstance3D
		var box: AABB = geom.global_transform * geom.get_aabb()
		combined = box if not has_bounds else combined.merge(box)
		has_bounds = true
	if not has_bounds:
		return
	var center := combined.get_center()
	root.global_position += Vector3(point.x - center.x, point.y - combined.position.y, point.z - center.z)
