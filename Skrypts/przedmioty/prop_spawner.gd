class_name PropSpawner
extends Node3D
## Randomly spawns a PackedScene across child Marker3D points on scene start.

@export var scene_to_spawn: PackedScene
@export_range(0.0, 1.0, 0.05) var spawn_chance: float = 0.5
@export var max_instances: int = 15
@export var random_y_rotation: bool = true
@export var hide_markers: bool = true


func _ready() -> void:
	if scene_to_spawn == null:
		push_warning("PropSpawner '%s': 'scene_to_spawn' is empty." % name)
		return

	var markers: Array[Marker3D] = []
	for child in get_children():
		if child is Marker3D:
			markers.append(child)
	markers.shuffle()

	var spawned := 0
	for marker in markers:
		if spawned >= max_instances:
			break
		if randf() > spawn_chance:
			continue

		var instance := scene_to_spawn.instantiate() as Node3D
		if instance == null:
			push_warning("PropSpawner '%s': root of spawned scene must be Node3D." % name)
			return

		add_child(instance)
		instance.global_transform = marker.global_transform
		if random_y_rotation:
			instance.rotate_y(randf() * TAU)
		spawned += 1

	if hide_markers:
		for marker in markers:
			marker.visible = false
