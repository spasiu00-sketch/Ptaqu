class_name RekaPrzedmiotow
extends Node3D
## Unified Hand Controller & 9-Slot Hotbar.
## Manages held item switching, bob/sway, wall pullback, primary/secondary input,
## state syncing with Inventory.Slot, and dropping (G).

signal zmieniono_przedmiot(indeks: int)

const GRUPA := "reka_przedmiotow"
const SLOT_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9]
const HOTBAR_SIZE := 9

const COL_BG := Color(0.030, 0.024, 0.027, 0.82)
const COL_BORDER := Color(0.17, 0.11, 0.11)
const COL_ACTIVE_BG := Color(0.17, 0.030, 0.030, 0.92)
const COL_ACTIVE_BORDER := Color(0.88, 0.16, 0.12)
const COL_DROP_BG := Color(0.115, 0.075, 0.078, 0.92)
const COL_DROP_BORDER := Color(0.62, 0.10, 0.08)
const COL_TEXT := Color(0.83, 0.79, 0.73)
const COL_TEXT_DIM := Color(0.52, 0.47, 0.43)

@export var gracz: CharacterBody3D
@export var auto_przypisz_nowe: bool = true
@export var czas_zmiany: float = 0.14
@export var opuszczenie: float = 0.35
@export var kolko_myszy: bool = true
@export var klawisz_chowania: Key = KEY_X
@export var klawisz_wyrzutu: Key = KEY_G
@export var pokaz_nazwe: bool = true
@export var pasek_widoczny: bool = true
@export var pasek_tylko_w_ekwipunku: bool = false

@export_group("Viewmodel Bob & Sway")
@export var bob_amount: float = 0.012
@export var bob_speed_factor: float = 1.6
@export var idle_breath_amount: float = 0.002
@export var idle_breath_speed: float = 1.5
@export var sway_amount: float = 0.0015
@export var sway_max: float = 0.12
@export var sway_smooth: float = 10.0

@export_group("Wall Pullback")
@export_flags_3d_physics var wall_collision_mask: int = 1
@export var object_length: float = 0.5
@export var wall_margin: float = 0.05
@export var max_pullback: float = 0.6
@export var pullback_smooth: float = 14.0
@export var pullback_tilt_deg: float = 15.0
@export var wall_dimming: float = 0.0

var _slots: Array[Node3D] = []
var _handlers: Array[HeldItem] = []
var _base_positions: Array[Vector3] = []
var _was_available: Array[bool] = []
var _active_idx: int = -1
var _switching: bool = false
var _prev_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var _hotbar: Array[Item] = []
var _last_hotbar_idx: int = -1
var _drop_target_idx: int = -1
var _inv: Node

# Viewmodel motion & wall pullback state
var _base_transform: Transform3D
var _pullback_ray: RayCast3D
var _bob_time: float = 0.0
var _breath_time: float = 0.0
var _bob_offset: Vector3 = Vector3.ZERO
var _sway_rot: Vector3 = Vector3.ZERO
var _mouse_delta: Vector2 = Vector2.ZERO
var _wall_dim_current: float = 1.0

# HUD nodes
var _label: Label
var _label_tween: Tween
var _hud: CanvasLayer
var _hb_margin: MarginContainer
var _hb_row: HBoxContainer
var _hb_slots: Array[Dictionary] = []
var _font: Font
var _st_normal: StyleBoxFlat
var _st_active: StyleBoxFlat
var _st_drop: StyleBoxFlat


func _ready() -> void:
	add_to_group(GRUPA)
	if gracz == null:
		gracz = _find_player()
	_inv = get_node_or_null("/root/Inventory")
	_hotbar.resize(HOTBAR_SIZE)
	_base_transform = transform

	for child in get_children():
		if not (child is Node3D):
			continue
		var handler := _find_handler(child)
		if handler == null:
			push_warning("RekaPrzedmiotow: child '%s' has no HeldItem script." % child.name)
			continue
		handler.owner_player = gracz
		_slots.append(child)
		_handlers.append(handler)
		_base_positions.append(child.position)
		_was_available.append(false)
		child.visible = false
		handler.unequip()

	visible = false
	_setup_pullback_ray()
	_build_name_label()
	_build_hotbar()
	if _inv != null:
		_inv.zmieniono.connect(_on_inventory_changed)


func _find_player() -> CharacterBody3D:
	var n := get_parent()
	while n != null:
		if n is CharacterBody3D:
			return n as CharacterBody3D
		n = n.get_parent()
	return null


func _find_handler(node: Node) -> HeldItem:
	if node is HeldItem:
		return node as HeldItem
	for child in node.get_children():
		var found := _find_handler(child)
		if found != null:
			return found
	return null


func _setup_pullback_ray() -> void:
	var cam := get_parent() as Node3D
	if cam == null:
		return
	_pullback_ray = RayCast3D.new()
	_pullback_ray.collision_mask = wall_collision_mask
	_pullback_ray.collide_with_areas = false
	_pullback_ray.collide_with_bodies = true
	_pullback_ray.target_position = Vector3(0.0, 0.0, -(absf(position.z) + object_length + wall_margin))
	cam.add_child.call_deferred(_pullback_ray)
	if gracz is CollisionObject3D:
		_pullback_ray.add_exception(gracz as CollisionObject3D)


# ---------- Public Queries (Used by Lowca / Poczytalnosc / External Scripts) ----------

func get_active_held_item() -> HeldItem:
	return _handlers[_active_idx] if (_active_idx >= 0 and _active_idx < _handlers.size()) else null


func get_active_light_source() -> HeldItem:
	var active := get_active_held_item()
	return active if (active != null and active.is_emitting_light()) else null


func wyposaz_obsluge(handler: HeldItem) -> void:
	var idx := _handlers.find(handler)
	if idx >= 0 and handler.czy_dostepny():
		_select_slot_index(idx)


# ---------- Selection & Equipping ----------

func _is_same(a: Item, b: Item) -> bool:
	if a == null or b == null:
		return false
	return a == b or (a.resource_path != "" and a.resource_path == b.resource_path)


func _index_for_item(item: Item) -> int:
	if item == null:
		return -1
	for i in _handlers.size():
		if _is_same(_handlers[i].item, item):
			return i
	return -1


func _sync_state_to_inventory(idx: int) -> void:
	if _inv == null or idx < 0 or idx >= _handlers.size():
		return
	var handler := _handlers[idx]
	var slot = _inv.find_slot(handler.item)
	if slot != null:
		slot.state = handler.get_state()


func _hide_slot(idx: int) -> void:
	_sync_state_to_inventory(idx)
	_handlers[idx].unequip()
	_slots[idx].visible = false
	_slots[idx].position = _base_positions[idx]


func _show_slot(idx: int) -> void:
	var state: Dictionary = {}
	if _inv != null:
		var slot = _inv.find_slot(_handlers[idx].item)
		if slot != null:
			state = slot.state
	_slots[idx].position = _base_positions[idx] + Vector3(0.0, -opuszczenie, 0.0)
	_slots[idx].visible = true
	_handlers[idx].equip(state)


func _tween_slot(node: Node3D, target: Vector3) -> void:
	if czas_zmiany <= 0.0:
		node.position = target
		return
	var tw := create_tween()
	tw.tween_property(node, "position", target, czas_zmiany).set_trans(Tween.TRANS_SINE)
	await tw.finished


func _select_slot_index(idx: int) -> void:
	if _switching or idx == _active_idx or idx >= _slots.size():
		return
	if _active_idx >= 0 and not _handlers[_active_idx].mozna_schowac():
		return

	_switching = true
	if _active_idx >= 0:
		await _tween_slot(_slots[_active_idx], _base_positions[_active_idx] + Vector3(0.0, -opuszczenie, 0.0))
		_hide_slot(_active_idx)
		_active_idx = -1

	if idx >= 0 and _handlers[idx].czy_dostepny():
		_show_slot(idx)
		_active_idx = idx
		await _tween_slot(_slots[idx], _base_positions[idx])
		_show_item_name(idx)

	_switching = false
	_refresh_hotbar()
	zmieniono_przedmiot.emit(_active_idx)


func _holster_immediately() -> void:
	if _active_idx < 0:
		return
	_hide_slot(_active_idx)
	_active_idx = -1
	_refresh_hotbar()
	zmieniono_przedmiot.emit(-1)


func _select_hotbar_slot(h: int) -> void:
	if h < 0 or h >= HOTBAR_SIZE:
		return
	var idx := _index_for_item(_hotbar[h])
	if idx < 0 or not _handlers[idx].czy_dostepny():
		return
	if idx == _active_idx:
		_last_hotbar_idx = -1
		_select_slot_index(-1)
	else:
		_last_hotbar_idx = h
		_select_slot_index(idx)


func _cycle_hotbar(dir: int) -> void:
	if _switching:
		return
	var available: Array[int] = []
	for h in HOTBAR_SIZE:
		var idx := _index_for_item(_hotbar[h])
		if idx >= 0 and _handlers[idx].czy_dostepny():
			available.append(h)
	if available.is_empty():
		return

	var current := _get_active_hotbar_idx()
	var pos := available.find(current)
	var next_h := (available[0] if dir > 0 else available[-1]) if pos < 0 else available[posmod(pos + dir, available.size())]
	if next_h != current:
		_select_hotbar_slot(next_h)


func _get_active_hotbar_idx() -> int:
	if _active_idx < 0:
		return -1
	var item := _handlers[_active_idx].item
	if item == null:
		return -1
	if _last_hotbar_idx >= 0 and _is_same(_hotbar[_last_hotbar_idx], item):
		return _last_hotbar_idx
	for h in HOTBAR_SIZE:
		if _is_same(_hotbar[h], item):
			return h
	return -1


# ---------- Dropping (G) ----------

func _drop_active_item() -> void:
	if _switching or gracz == null or _inv == null or _active_idx < 0:
		return
	var handler := _handlers[_active_idx]
	if not handler.mozna_schowac() or handler.item == null:
		return

	var state := handler.get_state()
	if handler.item.wyrzuc(gracz, state):
		_inv.usun_item(handler.item, 1)


# ---------- Loop, Motion & Input ----------

func _on_inventory_changed() -> void:
	for h in HOTBAR_SIZE:
		if _hotbar[h] != null and not _inv.ma(_hotbar[h]):
			_hotbar[h] = null
	_refresh_hotbar()


func _auto_assign(idx: int) -> void:
	var item := _handlers[idx].item
	if item == null:
		return
	for h in HOTBAR_SIZE:
		if _is_same(_hotbar[h], item):
			return
	for h in HOTBAR_SIZE:
		if _hotbar[h] == null:
			_hotbar[h] = item
			_refresh_hotbar()
			_select_hotbar_slot(h)
			return


func _can_control() -> bool:
	if gracz == null:
		return false
	return not bool(gracz.call("is_dead")) and not bool(gracz.call("_inventory_open")) and not bool(gracz.get("kontrola_zablokowana"))


func _is_inspect_open() -> bool:
	if gracz == null:
		return false
	var ui = gracz.get("inventory_ui")
	if ui == null:
		return false
	var preview = ui.get("_podglad")
	return preview != null and bool(preview.get("otwarty"))


func _process(delta: float) -> void:
	if not _switching:
		for i in _slots.size():
			var avail := _handlers[i].czy_dostepny()
			var prev := _was_available[i]
			_was_available[i] = avail
			if avail and not prev and auto_przypisz_nowe:
				_auto_assign(i)
			elif not avail and i == _active_idx:
				_holster_immediately()

	var show_hand := _active_idx >= 0 or _switching
	if visible != show_hand:
		visible = show_hand

	if visible:
		_update_viewmodel_motion(delta)

	if _hud != null:
		var show_hud := pasek_widoczny
		if gracz != null:
			if bool(gracz.call("is_dead")):
				show_hud = false
			elif pasek_tylko_w_ekwipunku and not bool(gracz.call("_inventory_open")):
				show_hud = false
		if _is_inspect_open():
			show_hud = false
		_hud.visible = show_hud

	_prev_mouse_mode = Input.mouse_mode


func _update_viewmodel_motion(delta: float) -> void:
	var smooth := 1.0 - exp(-sway_smooth * delta)
	var is_moving := gracz != null and bool(gracz.get("_moving"))
	var h_speed := float(gracz.get("_h_speed")) if gracz != null else 0.0

	var target_bob := Vector3.ZERO
	if is_moving:
		_bob_time += delta * h_speed * bob_speed_factor
		target_bob = Vector3(cos(_bob_time) * bob_amount, sin(_bob_time * 2.0) * bob_amount * 0.7, 0.0)
	else:
		_breath_time += delta
		target_bob = Vector3(0.0, sin(_breath_time * idle_breath_speed) * idle_breath_amount, 0.0)

	var target_sway := Vector3(
		clampf(_mouse_delta.y * sway_amount, -sway_max, sway_max),
		clampf(_mouse_delta.x * sway_amount, -sway_max, sway_max),
		0.0
	)
	_bob_offset = _bob_offset.lerp(target_bob, smooth)
	_sway_rot = _sway_rot.lerp(target_sway, smooth)
	_mouse_delta = Vector2.ZERO

	# Wall pullback
	var pullback := 0.0
	if _pullback_ray != null and is_instance_valid(_pullback_ray) and _pullback_ray.is_colliding():
		var local_hit := _pullback_ray.to_local(_pullback_ray.get_collision_point())
		var needed := absf(position.z) + object_length + wall_margin
		pullback = clampf(needed - absf(local_hit.z), 0.0, max_pullback)

	var ratio := pullback / maxf(max_pullback, 0.001)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-pullback_tilt_deg * ratio))
	var sway_basis := Basis.from_euler(_sway_rot)
	var offset := Vector3(0.0, -0.05 * ratio, pullback) + _bob_offset
	var target_xform := _base_transform * Transform3D(tilt * sway_basis, offset)
	transform = transform.interpolate_with(target_xform, 1.0 - exp(-pullback_smooth * delta))

	if wall_dimming > 0.0 and _active_idx >= 0:
		_wall_dim_current = lerpf(_wall_dim_current, 1.0 - wall_dimming * ratio, smooth)
		_handlers[_active_idx].set_wall_dim_factor(_wall_dim_current)


func _unhandled_input(event: InputEvent) -> void:
	if not _can_control():
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_delta += event.relative
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		var idx := SLOT_KEYS.find(k)
		if idx >= 0 and idx < HOTBAR_SIZE:
			_select_hotbar_slot(idx)
		elif k == klawisz_chowania:
			_select_slot_index(-1)
		elif k == klawisz_wyrzutu:
			_drop_active_item()
		return

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if kolko_myszy and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_hotbar(-1)
		elif kolko_myszy and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_hotbar(1)
		elif event.button_index == MOUSE_BUTTON_LEFT and _prev_mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if _active_idx >= 0 and not _switching:
				_handlers[_active_idx].uzyj_glowny()
				get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT and _prev_mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if _active_idx >= 0 and not _switching:
				_handlers[_active_idx].use_secondary()
				get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _drop_target_idx != -1:
		_drop_target_idx = -1
		_refresh_hotbar()


# ---------- Item Name Toast & Hotbar HUD ----------

func _build_name_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)

	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_label.offset_top = -200.0
	_label.offset_bottom = -160.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.modulate.a = 0.0
	layer.add_child(_label)


func _show_item_name(idx: int) -> void:
	if not pokaz_nazwe or _label == null:
		return
	var h := _get_active_hotbar_idx()
	_label.text = "[%s]  %s" % [str(h + 1) if h >= 0 else "-", _handlers[idx].get_display_name()]
	_label.modulate.a = 1.0
	if _label_tween != null and _label_tween.is_valid():
		_label_tween.kill()
	_label_tween = create_tween()
	_label_tween.tween_interval(1.2)
	_label_tween.tween_property(_label, "modulate:a", 0.0, 0.5)


func _make_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.anti_aliasing = false
	return s


func _build_hotbar() -> void:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Georgia", "Palatino Linotype", "Times New Roman", "DejaVu Serif", "serif"])
	f.font_weight = 600
	_font = f

	_st_normal = _make_style(COL_BG, COL_BORDER)
	_st_active = _make_style(COL_ACTIVE_BG, COL_ACTIVE_BORDER)
	_st_drop = _make_style(COL_DROP_BG, COL_DROP_BORDER)

	_hud = CanvasLayer.new()
	_hud.layer = 4
	add_child(_hud)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)

	_hb_margin = MarginContainer.new()
	_hb_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hb_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hb_margin)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hb_margin.add_child(col)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)

	_hb_row = HBoxContainer.new()
	_hb_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hb_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_hb_row)

	for i in HOTBAR_SIZE:
		_hb_slots.append(_make_hotbar_slot(i))

	_layout_hotbar()
	get_viewport().size_changed.connect(_layout_hotbar)
	_refresh_hotbar()


func _make_label(color: Color, h_align: HorizontalAlignment, v_align: VerticalAlignment) -> Label:
	var l := Label.new()
	l.horizontal_alignment = h_align
	l.vertical_alignment = v_align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", _font)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	return l


func _make_hotbar_slot(i: int) -> Dictionary:
	var r := Control.new()
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	r.gui_input.connect(_on_hb_input.bind(i))
	r.mouse_exited.connect(_on_hb_exit.bind(i))
	r.set_drag_forwarding(_on_hb_drag.bind(i), _on_hb_can_drop.bind(i), _on_hb_drop.bind(i))
	_hb_row.add_child(r)

	var bg := Panel.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_theme_stylebox_override("panel", _st_normal)
	r.add_child(bg)

	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(icon)

	var name_lbl := _make_label(COL_TEXT, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_child(name_lbl)

	var num_lbl := _make_label(COL_TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP)
	num_lbl.text = str(i + 1)
	r.add_child(num_lbl)

	var count_lbl := _make_label(COL_TEXT, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_BOTTOM)
	r.add_child(count_lbl)

	return {"root": r, "bg": bg, "icon": icon, "name": name_lbl, "num": num_lbl, "count": count_lbl}


func _layout_hotbar() -> void:
	if _hb_row == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var s := clampi(int(minf(vp.y * 0.075, vp.x * 0.06)), 40, 96)

	_hb_margin.add_theme_constant_override("margin_bottom", int(vp.y * 0.03))
	_hb_row.add_theme_constant_override("separation", maxi(int(s * 0.08), 3))

	var border := maxi(int(s / 40.0), 1)
	for st in [_st_normal, _st_active, _st_drop]:
		st.set_border_width_all(border)
		st.set_corner_radius_all(maxi(int(s * 0.04), 2))

	var pad := int(s * 0.14)
	var pad_sm := int(s * 0.06)
	var font_sm := clampi(int(s * 0.2), 10, 22)
	for sl in _hb_slots:
		(sl["root"] as Control).custom_minimum_size = Vector2(s, s)
		(sl["bg"] as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		(sl["icon"] as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, pad)
		(sl["name"] as Label).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, pad_sm)
		(sl["name"] as Label).add_theme_font_size_override("font_size", font_sm)
		for key in ["num", "count"]:
			var l := sl[key] as Label
			l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, pad_sm)
			l.add_theme_font_size_override("font_size", font_sm)


func _refresh_hotbar() -> void:
	if _hb_slots.is_empty():
		return
	var active := _get_active_hotbar_idx()
	for h in HOTBAR_SIZE:
		var sl: Dictionary = _hb_slots[h]
		var item: Item = _hotbar[h]
		var icon := sl["icon"] as TextureRect
		var name_lbl := sl["name"] as Label
		var count_lbl := sl["count"] as Label

		if item == null:
			icon.texture = null
			name_lbl.text = ""
			count_lbl.text = ""
		else:
			icon.texture = item.ikona
			name_lbl.text = item.nazwa if item.ikona == null else ""
			var count: int = _inv.ile(item) if _inv != null else 1
			count_lbl.text = ("x%d" % count) if count > 1 else ""

		var st := _st_drop if h == _drop_target_idx else (_st_active if h == active else _st_normal)
		(sl["bg"] as Panel).add_theme_stylebox_override("panel", st)


func _on_hb_input(event: InputEvent, h: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and _hotbar[h] != null:
		_hotbar[h] = null
		_refresh_hotbar()


func _on_hb_exit(h: int) -> void:
	if _drop_target_idx == h:
		_drop_target_idx = -1
		_refresh_hotbar()


func _on_hb_drag(_pos: Vector2, h: int) -> Variant:
	var item := _hotbar[h]
	if item == null:
		return null
	var preview := Control.new()
	if item.ikona != null:
		var tr := TextureRect.new()
		tr.texture = item.ikona
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.size = Vector2(64, 64)
		tr.position = -tr.size * 0.5
		tr.modulate = Color(1, 1, 1, 0.85)
		preview.add_child(tr)
	(_hb_slots[h]["root"] as Control).set_drag_preview(preview)
	return {"hb": h}


func _on_hb_can_drop(_pos: Vector2, data: Variant, h: int) -> bool:
	var ok := false
	if data is Dictionary:
		if data.has("hb"):
			ok = int(data["hb"]) != h
		elif data.has("z"):
			var z := int(data["z"])
			var slot = _inv.sloty[z] if (_inv != null and z >= 0 and z < _inv.sloty.size()) else null
			ok = slot != null and _index_for_item(slot.item) >= 0
	if ok and _drop_target_idx != h:
		_drop_target_idx = h
		_refresh_hotbar()
	return ok


func _on_hb_drop(_pos: Vector2, data: Variant, h: int) -> void:
	if not (data is Dictionary):
		return
	if data.has("hb"):
		var from := int(data["hb"])
		var tmp: Item = _hotbar[from]
		_hotbar[from] = _hotbar[h]
		_hotbar[h] = tmp
	elif data.has("z"):
		var z := int(data["z"])
		var slot = _inv.sloty[z] if (_inv != null and z >= 0 and z < _inv.sloty.size()) else null
		if slot == null or _index_for_item(slot.item) < 0:
			return
		for i in HOTBAR_SIZE:
			if _is_same(_hotbar[i], slot.item):
				_hotbar[i] = null
		_hotbar[h] = slot.item
	_drop_target_idx = -1
	_refresh_hotbar()
