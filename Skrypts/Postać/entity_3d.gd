class_name Entity3D
extends CharacterBody3D
## Base class for physical 3D entities (Player, Enemies, NPCs).
## Handles gravity, planar acceleration/deceleration, distance-based footsteps,
## line-of-sight raycasts, and slide collision callbacks.

@export_group("Physics & Movement")
@export_flags_3d_physics var world_collision_mask: int = 1
@export var push_force: float = 0.0 ## > 0 allows pushing RigidBody3D objects on collision

@export_group("Footsteps")
@export var footstep_sounds: Array[AudioStream] = []
@export var step_distance: float = 2.0
@export var footstep_volume_db: float = 0.0

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

var _horizontal_speed: float = 0.0
var _step_distance_accum: float = 0.0
var _ray_exclusions: Array[RID] = []


func _ready() -> void:
	_ray_exclusions = [get_rid()]
	_on_entity_ready()


## Virtual hook for subclasses to override instead of replacing _ready().
func _on_entity_ready() -> void:
	pass


## Applies gravity to velocity.y. Clamps downward velocity slightly when grounded.
func apply_gravity(delta: float, clamp_floor: bool = false) -> void:
	if is_on_floor():
		if clamp_floor:
			velocity.y = minf(velocity.y, 0.0)
	else:
		velocity.y -= gravity * delta


## Smoothly accelerates or decelerates planar (X/Z) velocity toward target_velocity.
func move_horizontal(target_velocity: Vector3, rate: float, delta: float) -> void:
	var current := Vector2(velocity.x, velocity.z)
	var target := Vector2(target_velocity.x, target_velocity.z)
	var next := current.move_toward(target, rate * delta)
	velocity.x = next.x
	velocity.z = next.y


## Smoothly brings planar velocity to zero.
func stop_horizontal(deceleration_rate: float, delta: float) -> void:
	move_horizontal(Vector3.ZERO, deceleration_rate, delta)


## Returns current planar speed (ignoring Y).
func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## Standard movement step: executes move_and_slide(), updates planar speed,
## processes slide collisions, and ticks distance-based footsteps.
func step_entity_physics(delta: float, reset_step_when_idle: bool = false) -> void:
	move_and_slide()
	_horizontal_speed = get_horizontal_speed()
	_process_slide_collisions()
	_tick_footsteps(delta, reset_step_when_idle)


func _process_slide_collisions() -> void:
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var collider := collision.get_collider()
		if push_force > 0.0 and _horizontal_speed >= 0.1 and collider is RigidBody3D:
			var push_dir := -collision.get_normal()
			push_dir.y = 0.0
			if not push_dir.is_zero_approx():
				(collider as RigidBody3D).apply_central_impulse(
					push_dir.normalized() * _horizontal_speed * push_force
				)
		_on_slide_collision(collision, collider)


## Virtual hook for custom collision responses (e.g., enemy pushing hinged doors).
func _on_slide_collision(_collision: KinematicCollision3D, _collider: Object) -> void:
	pass


func _tick_footsteps(delta: float, reset_when_idle: bool) -> void:
	var interval := maxf(step_distance, 0.1)
	if is_on_floor() and _horizontal_speed > 0.3:
		_step_distance_accum += _horizontal_speed * delta
		if _step_distance_accum >= interval:
			_step_distance_accum = fmod(_step_distance_accum, interval)
			_play_footstep()
	elif reset_when_idle:
		_step_distance_accum = interval


## Override in subclasses to play 2D or 3D footstep audio.
func _play_footstep() -> void:
	pass


## Performs an unobstructed world raycast between two global points.
func has_line_of_sight(from: Vector3, to: Vector3, extra_exclusions: Array[RID] = []) -> bool:
	var exclusions := _ray_exclusions if extra_exclusions.is_empty() else _ray_exclusions + extra_exclusions
	var query := PhysicsRayQueryParameters3D.create(from, to, world_collision_mask, exclusions)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Utility to configure an AudioStreamPlayer3D with consistent spatial attenuation.
func create_audio_player_3d(y_offset: float = 1.2, volume_db: float = 0.0, unit_size: float = 8.0, max_dist: float = 35.0) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.volume_db = volume_db
	player.unit_size = unit_size
	player.max_distance = max_dist
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.position.y = y_offset
	add_child(player)
	return player
