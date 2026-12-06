class_name PodgladPrzedmiotu
extends CanvasLayer
## 3D Inventory Item Inspector (SubViewport orbit viewer).
## LMB drag = rotate, Wheel = zoom, R = reset view, RMB / Esc / Tab = close.

signal zamknieto

const CAMERA_DISTANCE := 2.4
const TARGET_MODEL_SIZE := 1.0
const MIN_ZOOM := 0.5
const MAX_ZOOM := 3.0
const ROTATE_SENSITIVITY := 0.008
const INERTIA_DAMPING := 3.0
const CONTROLS_HINT := "LMB (drag) — rotate      WHEEL — zoom      R — reset      RMB / ESC — close"

var otwarty: bool = false

var _root: Control
var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _camera: Camera3D
var _pivot: Node3D
var _model: Node3D
var _input_catcher: Control
var _margin: MarginContainer
var _name_label: Label
var _hint_label: Label
var _font: Font

var _dragging: bool = false
var _mouse_delta: Vector2 = Vector2.ZERO
var _spin_velocity: Vector2 = Vector2.ZERO
var _zoom: float = 1.0
var _target_zoom: float = 1.0


func _ready() -> void:
	layer = 4
	visible = false
	set_process(false)
	_build_ui()
	_layout()
	get_viewport().size_changed.connect(_layout)


# ---------- UI & Isolated 3D World Setup ----------

func _build_ui() -> void:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Georgia", "Palatino Linotype", "Times New Roman", "DejaVu Serif", "serif"])
	f.font_weight = 600
	_font = f

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.88)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(backdrop)

	_viewport_container = SubViewportContainer.new()
	_viewport_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport_container.stretch = true
	_viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

	var world := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.62)
	env.ambient_light_energy = 0.8
	world.environment = env
	_viewport.world_3d = world
	_viewport_container.add_child(_viewport)

	PhysicsServer3D.space_set_active(world.space, false)

	_camera = Camera3D.new()
	_camera.fov = 35.0
	_camera.position = Vector3(0.0, 0.0, CAMERA_DISTANCE)
	_viewport.add_child(_camera)
	_camera.current = true

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-40.0, -35.0, 0.0)
	key_light.light_energy = 1.3
	_viewport.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(25.0, 145.0, 0.0)
	fill_light.light_energy = 0.5
	_viewport.add_child(fill_light)

	_pivot = Node3D.new()
	_viewport.add_child(_pivot)

	_input_catcher = Control.new()
	_input_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_input_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_catcher.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_input_catcher.gui_input.connect(_on_gui_input)
	_root.add_child(_input_catcher)

	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_margin)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(box)

	_name_label = _make_label(Color(0.82, 0.14, 0.11))
	box.add_child(_name_label)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	_hint_label = _make_label(Color(0.52, 0.47, 0.43))
	_hint_label.text = CONTROLS_HINT
	box.add_child(_hint_label)


func _make_label(color: Color) -> Label:
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", _font)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 6)
	return lbl


func _layout() -> void:
	if _root == null:
		return
	var h := get_viewport().get_visible_rect().size.y
	var pad := int(h * 0.05)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_margin.add_theme_constant_override(side, pad)
	_name_label.add_theme_font_size_override("font_size", clampi(int(h * 0.05), 20, 56))
	_hint_label.add_theme_font_size_override("font_size", clampi(int(h * 0.026), 12, 26))


# ---------- Open / Close ----------

func pokaz(item: Item) -> bool:
	if item == null:
		return false
	var model := _build_preview_model(item)
	if model == null:
		push_warning("PodgladPrzedmiotu: '%s' has no 3D scene or cached template." % item.nazwa)
		return false

	_clear_model()
	_model = model
	_pivot.add_child(_model)
	_center_and_scale_model()
	_reset_view()

	_name_label.text = item.nazwa
	_dragging = false
	_mouse_delta = Vector2.ZERO
	_spin_velocity = Vector2.ZERO

	otwarty = true
	visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	set_process(true)
	return true


func zamknij() -> void:
	if not otwarty:
		return
	otwarty = false
	visible = false
	_dragging = false
	set_process(false)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_clear_model()
	zamknieto.emit()


func _clear_model() -> void:
	if _model != null and is_instance_valid(_model):
		_pivot.remove_child(_model)
		_model.queue_free()
	_model = null


func _reset_view() -> void:
	_pivot.basis = Basis.from_euler(Vector3(0.35, -0.6, 0.0))
	_spin_velocity = Vector2.ZERO
	_target_zoom = 1.0
	_zoom = 1.0


# ---------- Model Sanitization & Framing ----------

func _build_preview_model(item: Item) -> Node3D:
	var source := item.instantiate_world_scene()
	if source == null:
		return null
	_strip_non_visual_nodes(source)
	_freeze_physics(source)
	source.transform = Transform3D.IDENTITY
	return source


func _strip_non_visual_nodes(node: Node) -> void:
	for child in node.get_children():
		if child is CollisionShape3D or child is CollisionPolygon3D \
				or child is Light3D or child is AudioStreamPlayer3D:
			node.remove_child(child)
			child.free()
		else:
			_strip_non_visual_nodes(child)
	node.set_script(null)


func _freeze_physics(node: Node) -> void:
	if node is RigidBody3D:
		var rb := node as RigidBody3D
		rb.gravity_scale = 0.0
		rb.linear_velocity = Vector3.ZERO
		rb.angular_velocity = Vector3.ZERO
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		rb.freeze = true
	if node is CollisionObject3D:
		var col := node as CollisionObject3D
		col.collision_layer = 0
		col.collision_mask = 0
	for child in node.get_children():
		_freeze_physics(child)


func _center_and_scale_model() -> void:
	var meshes: Array = _model.find_children("*", "GeometryInstance3D", true, false)
	if _model is GeometryInstance3D:
		meshes.append(_model)

	var to_pivot := _pivot.global_transform.affine_inverse()
	var has_bounds := false
	var bounds := AABB()
	for m in meshes:
		var geom := m as GeometryInstance3D
		var aabb := geom.get_aabb()
		var xform := to_pivot * geom.global_transform
		for i in 8:
			var pt := xform * aabb.get_endpoint(i)
			bounds = AABB(pt, Vector3.ZERO) if not has_bounds else bounds.expand(pt)
			has_bounds = true
	if not has_bounds:
		return

	var max_dim := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	var scale_factor := TARGET_MODEL_SIZE / maxf(max_dim, 0.0001)
	_model.scale = Vector3.ONE * scale_factor
	_model.position = -bounds.get_center() * scale_factor


# ---------- Input & Orbit Loop ----------

func _input(event: InputEvent) -> void:
	if not otwarty:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("inventory"):
		zamknij()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		_reset_view()


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_target_zoom = clampf(_target_zoom * 1.1, MIN_ZOOM, MAX_ZOOM)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_target_zoom = clampf(_target_zoom / 1.1, MIN_ZOOM, MAX_ZOOM)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					zamknij()
	elif event is InputEventMouseMotion and _dragging:
		_mouse_delta += event.relative


func _process(delta: float) -> void:
	var rot_delta := _mouse_delta * ROTATE_SENSITIVITY
	_mouse_delta = Vector2.ZERO
	if _dragging:
		_spin_velocity = rot_delta / maxf(delta, 0.001)
	else:
		_spin_velocity = _spin_velocity.lerp(Vector2.ZERO, 1.0 - exp(-INERTIA_DAMPING * delta))
		rot_delta = _spin_velocity * delta

	if rot_delta != Vector2.ZERO:
		_pivot.basis = (Basis(Vector3.UP, rot_delta.x) * Basis(Vector3.RIGHT, rot_delta.y) * _pivot.basis).orthonormalized()

	_zoom = lerpf(_zoom, _target_zoom, 1.0 - exp(-12.0 * delta))
	_camera.position.z = CAMERA_DISTANCE / _zoom
