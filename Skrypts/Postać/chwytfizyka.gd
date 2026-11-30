class_name ChwytFizyki
extends Node
# Dziecko Gracza. Chwytanie obiektów RigidBody3D.

@export var zasieg: float = 3.0
@export var min_dystans: float = 0.8
@export var max_dystans: float = 3.0
@export var sila: float = 12.0              # jak szybko obiekt goni punkt przed kamerą
@export var max_predkosc: float = 12.0
@export var max_masa: float = 30.0
@export var sila_rzutu: float = 8.0
@export var maks_oddalenie: float = 2.0     # dalej od punktu trzymania = puszcza (zaklinowany)
@export var przycisk: MouseButton = MOUSE_BUTTON_RIGHT
@export_flags_3d_physics var maska: int = 1

var gracz: Gracz
var _cialo: RigidBody3D
var _dystans: float = 1.6
var _stare_tlumienie: float = 0.0


func _ready() -> void:
	gracz = get_parent() as Gracz
	if gracz == null:
		push_warning("chwyt_fizyki: musi być dzieckiem Gracza")
		set_physics_process(false)
		set_process_input(false)


func _input(event: InputEvent) -> void:
	if gracz == null:
		return
	if not gracz.moze_sterowac():
		_puszcz()
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return

	if event is InputEventMouseButton:
		if event.button_index == przycisk:
			if event.pressed:
				_chwyc()
			else:
				_puszcz()
		elif _cialo != null and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				_rzuc()
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_dystans = minf(_dystans + 0.15, max_dystans)
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_dystans = maxf(_dystans - 0.15, min_dystans)
				get_viewport().set_input_as_handled()


func _chwyc() -> void:
	if _cialo != null:
		return
	var kam := gracz.camera
	var od := kam.global_position
	var q := PhysicsRayQueryParameters3D.create(
			od, od - kam.global_transform.basis.z * zasieg, maska, [gracz.get_rid()])
	var traf := gracz.get_world_3d().direct_space_state.intersect_ray(q)
	if traf.is_empty():
		return
	var b := traf["collider"] as RigidBody3D
	if b == null or b.freeze or b.mass > max_masa:
		return

	_cialo = b
	_dystans = clampf(od.distance_to(traf["position"]), min_dystans, max_dystans)
	_stare_tlumienie = b.angular_damp
	b.angular_damp = 6.0
	b.sleeping = false
	gracz.add_collision_exception_with(b)   # nie popycha gracza


func _puszcz() -> void:
	if _cialo == null:
		return
	if is_instance_valid(_cialo):
		_cialo.angular_damp = _stare_tlumienie
		if is_instance_valid(gracz):
			gracz.remove_collision_exception_with(_cialo)
	_cialo = null


func _rzuc() -> void:
	var b := _cialo
	if b == null or not is_instance_valid(b):
		_puszcz()
		return
	var przod := -gracz.camera.global_transform.basis.z
	_puszcz()
	b.linear_velocity = przod * sila_rzutu / maxf(1.0, b.mass * 0.5)


func _physics_process(_delta: float) -> void:
	if _cialo == null:
		return
	if not is_instance_valid(_cialo):
		_cialo = null
		return

	var kam := gracz.camera
	var cel := kam.global_position - kam.global_transform.basis.z * _dystans
	var roznica := cel - _cialo.global_position
	if roznica.length() > maks_oddalenie:
		_puszcz()
		return

	_cialo.sleeping = false
	_cialo.linear_velocity = (roznica * sila).limit_length(max_predkosc)
