class_name InventoryUI
extends CanvasLayer
## Grid Inventory UI (toggled via Tab).
## Supports drag-and-drop sorting/stacking, 3D inspection, item use, and dropping.

const PodgladScript := preload("res://Skrypts/Ekwipunek/podglad_przedmiot.gd")

const COLUMNS := 5

const COL_DIM := Color(0.0, 0.0, 0.0, 0.74)
const COL_PANEL := Color(0.030, 0.024, 0.027, 0.97)
const COL_PANEL_BORDER := Color(0.30, 0.04, 0.04)
const COL_PANEL_SHADOW := Color(0.40, 0.0, 0.0, 0.35)
const COL_SLOT := Color(0.078, 0.062, 0.066)
const COL_SLOT_BORDER := Color(0.17, 0.11, 0.11)
const COL_SLOT_HOVER := Color(0.115, 0.075, 0.078)
const COL_SLOT_HOVER_BORDER := Color(0.62, 0.10, 0.08)
const COL_SLOT_SEL := Color(0.17, 0.030, 0.030)
const COL_SLOT_SEL_BORDER := Color(0.88, 0.16, 0.12)
const COL_EMPTY := Color(0.044, 0.036, 0.040)
const COL_EMPTY_BORDER := Color(0.10, 0.07, 0.07)
const COL_TEXT := Color(0.83, 0.79, 0.73)
const COL_TEXT_DIM := Color(0.52, 0.47, 0.43)
const COL_BLOOD := Color(0.82, 0.14, 0.11)

var gracz: Node
var otwarty: bool = false

var _inv: Node
var _root: Control
var _panel: PanelContainer
var _box: VBoxContainer
var _grid: GridContainer
var _divider: ColorRect
var _slots: Array[Dictionary] = []
var _btn_inspect: Button
var _btn_use: Button
var _btn_drop: Button
var _podglad: CanvasLayer

var _tip: PanelContainer
var _tip_box: VBoxContainer
var _tip_name: Label
var _tip_line: ColorRect
var _tip_desc: Label
var _tip_hint: Label

var _selected: int = -1
var _hovered: int = -1
var _dragging: bool = false
var _drag_from: int = -1
var _drop_target: int = -1
var _slot_size: int = 80

var _font: Font
var _placeholder: Texture2D
var _styles: Dictionary = {}


func _ready() -> void:
	layer = 3
	visible = false
	set_process(false)
	_inv = get_node_or_null("/root/Inventory")
	if _inv == null:
		push_warning("InventoryUI: missing 'Inventory' autoload.")
		return
	_font = _create_font()
	_placeholder = _create_placeholder()
	_build_ui()
	_podglad = PodgladScript.new()
	add_child(_podglad)
	_inv.zmieniono.connect(_refresh)
	get_viewport().size_changed.connect(_layout)


func otworz() -> void:
	if _inv == null:
		return
	otwarty = true
	visible = true
	_selected = -1
	_hovered = -1
	_tip.visible = false
	_layout()
	_refresh()
	set_process(true)


func zamknij() -> void:
	if _podglad != null:
		_podglad.zamknij()
	otwarty = false
	visible = false
	_hovered = -1
	if _tip != null:
		_tip.visible = false
	set_process(false)


# ---------- UI Construction ----------

func _build_ui() -> void:
	_init_styles()

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.color = COL_DIM
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _styles["panel"])
	center.add_child(_panel)

	_box = VBoxContainer.new()
	_panel.add_child(_box)

	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_box.add_child(_grid)

	_divider = ColorRect.new()
	_divider.color = Color(COL_PANEL_BORDER, 0.8)
	_divider.custom_minimum_size = Vector2(0, 2)
	_box.add_child(_divider)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_box.add_child(actions)
	_btn_inspect = _make_button("OBEJRZYJ", _on_inspect_pressed)
	_btn_use = _make_button("UŻYJ", _on_use_pressed)
	_btn_drop = _make_button("WYRZUĆ", _on_drop_pressed)
	for btn in [_btn_inspect, _btn_use, _btn_drop]:
		actions.add_child(btn)

	for i in _inv.ROZMIAR:
		_slots.append(_make_slot(i))

	_build_tooltip()
	_layout()


func _init_styles() -> void:
	_styles["panel"] = _make_style(COL_PANEL, COL_PANEL_BORDER)
	_styles["panel"].shadow_color = COL_PANEL_SHADOW
	_styles["panel"].shadow_size = 22
	_styles["normal"] = _make_style(COL_SLOT, COL_SLOT_BORDER)
	_styles["hover"] = _make_style(COL_SLOT_HOVER, COL_SLOT_HOVER_BORDER)
	_styles["selected"] = _make_style(COL_SLOT_SEL, COL_SLOT_SEL_BORDER)
	_styles["empty"] = _make_style(COL_EMPTY, COL_EMPTY_BORDER)
	_styles["tip"] = _make_style(Color(0.025, 0.020, 0.022, 0.98), Color(0.50, 0.08, 0.06))
	_styles["btn"] = _make_style(Color(0.10, 0.025, 0.025), Color(0.38, 0.06, 0.05))
	_styles["btn_hover"] = _make_style(Color(0.19, 0.035, 0.030), Color(0.85, 0.15, 0.11))
	_styles["btn_pressed"] = _make_style(Color(0.06, 0.012, 0.012), Color(0.55, 0.09, 0.07))
	_styles["btn_off"] = _make_style(Color(0.05, 0.04, 0.042), Color(0.12, 0.09, 0.09))


func _make_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.anti_aliasing = false
	return s


func _create_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Georgia", "Palatino Linotype", "Times New Roman", "DejaVu Serif", "serif"])
	f.font_weight = 600
	return f


func _create_placeholder() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var center := Vector2(31.5, 31.5)
	var color := Color(0.55, 0.10, 0.08, 0.9)
	for y in 64:
		for x in 64:
			var d := Vector2(x, y).distance_to(center)
			img.set_pixel(x, y, color if ((d >= 17.0 and d <= 22.0) or d <= 4.5) else Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


func _make_button(label_text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = label_text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _font)
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.85, 0.80))
	b.add_theme_color_override("font_pressed_color", COL_BLOOD)
	b.add_theme_color_override("font_disabled_color", Color(COL_TEXT_DIM, 0.5))
	b.add_theme_stylebox_override("normal", _styles["btn"])
	b.add_theme_stylebox_override("hover", _styles["btn_hover"])
	b.add_theme_stylebox_override("pressed", _styles["btn_pressed"])
	b.add_theme_stylebox_override("disabled", _styles["btn_off"])
	b.pressed.connect(callback)
	return b


func _make_slot(i: int) -> Dictionary:
	var r := Control.new()
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	r.mouse_entered.connect(_on_slot_enter.bind(i))
	r.mouse_exited.connect(_on_slot_exit.bind(i))
	r.gui_input.connect(_on_slot_input.bind(i))
	r.set_drag_forwarding(_on_drag_start.bind(i), _on_can_drop.bind(i), _on_drop.bind(i))
	_grid.add_child(r)

	var bg := Panel.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_theme_stylebox_override("panel", _styles["empty"])
	r.add_child(bg)

	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(icon)

	var count := Label.new()
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.add_theme_font_override("font", _font)
	count.add_theme_color_override("font_color", COL_TEXT)
	count.add_theme_color_override("font_outline_color", Color.BLACK)
	count.add_theme_constant_override("outline_size", 4)
	r.add_child(count)

	return {"root": r, "bg": bg, "icon": icon, "count": count}


func _build_tooltip() -> void:
	_tip = PanelContainer.new()
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	_tip.add_theme_stylebox_override("panel", _styles["tip"])
	_root.add_child(_tip)

	_tip_box = VBoxContainer.new()
	_tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(_tip_box)

	_tip_name = _make_tip_label(COL_BLOOD)
	_tip_box.add_child(_tip_name)

	_tip_line = ColorRect.new()
	_tip_line.color = Color(0.45, 0.07, 0.05, 0.8)
	_tip_line.custom_minimum_size = Vector2(0, 1)
	_tip_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_box.add_child(_tip_line)

	_tip_desc = _make_tip_label(COL_TEXT)
	_tip_box.add_child(_tip_desc)

	_tip_hint = _make_tip_label(COL_TEXT_DIM)
	_tip_hint.text = "PPM — użyj"
	_tip_box.add_child(_tip_hint)


func _make_tip_label(color: Color) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", _font)
	l.add_theme_color_override("font_color", color)
	return l


# ---------- Responsive Layout ----------

func _layout() -> void:
	if _root == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var s := clampi(int(minf(vp.y * 0.105, vp.x * 0.13)), 44, 132)
	_slot_size = s

	var gap := maxi(int(s * 0.07), 3)
	var border := maxi(int(s / 48.0), 1)
	var radius := maxi(int(s * 0.04), 2)

	for st: StyleBoxFlat in _styles.values():
		st.set_border_width_all(border)
		st.set_corner_radius_all(radius)
	_styles["panel"].set_content_margin_all(int(s * 0.24))
	_styles["panel"].shadow_size = int(s * 0.28)
	_styles["tip"].set_content_margin_all(int(s * 0.14))
	for key in ["btn", "btn_hover", "btn_pressed", "btn_off"]:
		var st: StyleBoxFlat = _styles[key]
		st.content_margin_left = int(s * 0.22)
		st.content_margin_right = int(s * 0.22)
		st.content_margin_top = int(s * 0.09)
		st.content_margin_bottom = int(s * 0.09)

	_box.add_theme_constant_override("separation", int(s * 0.2))
	_grid.add_theme_constant_override("h_separation", gap)
	_grid.add_theme_constant_override("v_separation", gap)
	_divider.custom_minimum_size.y = maxi(border, 2)
	(_btn_use.get_parent() as HBoxContainer).add_theme_constant_override("separation", int(s * 0.2))

	var count_font := clampi(int(s * 0.22), 11, 26)
	for sl in _slots:
		(sl["root"] as Control).custom_minimum_size = Vector2(s, s)
		(sl["bg"] as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		(sl["icon"] as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(s * 0.12))
		var lbl := sl["count"] as Label
		lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(s * 0.07))
		lbl.add_theme_font_size_override("font_size", count_font)

	var btn_font := clampi(int(s * 0.26), 13, 30)
	for b in [_btn_inspect, _btn_use, _btn_drop]:
		b.add_theme_font_size_override("font_size", btn_font)

	var tip_w := clampi(int(s * 3.0), 200, 460)
	for lbl in [_tip_name, _tip_desc, _tip_hint]:
		lbl.custom_minimum_size.x = tip_w
	_tip_name.add_theme_font_size_override("font_size", clampi(int(s * 0.27), 16, 32))
	_tip_desc.add_theme_font_size_override("font_size", clampi(int(s * 0.21), 13, 26))
	_tip_hint.add_theme_font_size_override("font_size", clampi(int(s * 0.17), 11, 20))
	_tip_box.add_theme_constant_override("separation", int(s * 0.07))

	_panel.reset_size()
	if _tip.visible:
		_tip.reset_size()


# ---------- State Refresh & Input ----------

func _refresh() -> void:
	if _inv == null or _slots.is_empty():
		return
	if _selected >= 0 and _inv.sloty[_selected] == null:
		_selected = -1

	for i in _slots.size():
		var slot = _inv.sloty[i]
		var icon := _slots[i]["icon"] as TextureRect
		var count := _slots[i]["count"] as Label
		if slot == null:
			icon.texture = null
			count.text = ""
		else:
			icon.texture = slot.item.ikona if slot.item.ikona != null else _placeholder
			count.text = ("x%d" % slot.ilosc) if slot.ilosc > 1 else ""
		icon.modulate.a = 0.3 if (_dragging and i == _drag_from) else 1.0
		_apply_slot_style(i)

	var sel_slot = null if _selected < 0 else _inv.sloty[_selected]
	_btn_inspect.disabled = sel_slot == null
	_btn_use.disabled = sel_slot == null or not _can_use_item(sel_slot.item)
	_btn_drop.disabled = sel_slot == null
	_update_tooltip()


func _apply_slot_style(i: int) -> void:
	var key := "normal"
	if _dragging and i == _drop_target:
		key = "hover"
	elif i == _selected:
		key = "selected"
	elif _inv.sloty[i] == null:
		key = "empty"
	elif i == _hovered:
		key = "hover"
	(_slots[i]["bg"] as Panel).add_theme_stylebox_override("panel", _styles[key])


func _on_slot_enter(i: int) -> void:
	_hovered = i
	_apply_slot_style(i)
	_update_tooltip()


func _on_slot_exit(i: int) -> void:
	if _hovered == i:
		_hovered = -1
		_apply_slot_style(i)
		_tip.visible = false


func _on_slot_input(event: InputEvent, i: int) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		_select(i)
		if event.double_click:
			_on_use_pressed()
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		_select(i)
		_on_use_pressed()
	elif event.button_index == MOUSE_BUTTON_MIDDLE:
		_select(i)
		_on_inspect_pressed()


func _select(i: int) -> void:
	var prev := _selected
	_selected = i if _inv.sloty[i] != null else -1
	if prev >= 0 and prev != _selected:
		_apply_slot_style(prev)
	_refresh()


func _update_tooltip() -> void:
	if not otwarty or _dragging or _hovered < 0 or _hovered >= _slots.size():
		_tip.visible = false
		return
	var slot = _inv.sloty[_hovered]
	if slot == null:
		_tip.visible = false
		return

	var it: Item = slot.item
	var has_desc := it.opis.strip_edges() != ""
	_tip_name.text = it.nazwa
	_tip_desc.text = it.opis
	_tip_desc.visible = has_desc
	_tip_line.visible = has_desc
	_tip_hint.visible = _can_use_item(it)
	_tip.reset_size()
	_tip.visible = true
	_position_tooltip()


func _position_tooltip() -> void:
	var vp := get_viewport().get_visible_rect().size
	var mouse := get_viewport().get_mouse_position()
	var size := _tip.get_combined_minimum_size()
	var off := float(_slot_size) * 0.3
	var pos := mouse + Vector2(off, off)
	if pos.x + size.x > vp.x:
		pos.x = mouse.x - size.x - off * 0.5
	if pos.y + size.y > vp.y:
		pos.y = mouse.y - size.y - off * 0.5
	_tip.position = Vector2(clampf(pos.x, 0.0, maxf(vp.x - size.x, 0.0)), clampf(pos.y, 0.0, maxf(vp.y - size.y, 0.0)))


func _process(_delta: float) -> void:
	if _tip.visible:
		_position_tooltip()
	if _selected >= 0:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 2.2)
		_styles["selected"].border_color = COL_SLOT_SEL_BORDER.darkened(0.4 * pulse)


# ---------- Actions ----------

func _can_use_item(item: Item) -> bool:
	return item != null and item.uzywalny


func _on_inspect_pressed() -> void:
	if _selected < 0 or _inv.sloty[_selected] == null:
		return
	_tip.visible = false
	_podglad.pokaz(_inv.sloty[_selected].item)


func _on_use_pressed() -> void:
	if _selected < 0 or _inv.sloty[_selected] == null:
		return
	var item: Item = _inv.sloty[_selected].item
	if item.uzyj(gracz):
		_inv.usun(_selected, 1)


func _on_drop_pressed() -> void:
	if _selected < 0 or _inv.sloty[_selected] == null:
		return
	var slot = _inv.sloty[_selected]
	if slot.item.wyrzuc(gracz as Node3D, slot.state):
		_inv.usun(_selected, 1)


# ---------- Drag & Drop ----------

func _on_drag_start(_pos: Vector2, i: int) -> Variant:
	if _inv == null or _inv.sloty[i] == null:
		return null
	var item: Item = _inv.sloty[i].item
	var size := float(_slot_size) * 0.9
	var preview := Control.new()
	var tr := TextureRect.new()
	tr.texture = item.ikona if item.ikona != null else _placeholder
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.size = Vector2(size, size)
	tr.position = -tr.size * 0.5
	tr.modulate = Color(1, 1, 1, 0.85)
	preview.add_child(tr)
	(_slots[i]["root"] as Control).set_drag_preview(preview)

	_dragging = true
	_drag_from = i
	_drop_target = -1
	_tip.visible = false
	_selected = i
	_refresh()
	return {"z": i}


func _on_can_drop(_pos: Vector2, data: Variant, i: int) -> bool:
	if not (data is Dictionary and data.has("z")):
		return false
	if _drop_target != i:
		var prev := _drop_target
		_drop_target = i
		if prev >= 0:
			_apply_slot_style(prev)
		_apply_slot_style(i)
	return int(data["z"]) != i


func _on_drop(_pos: Vector2, data: Variant, i: int) -> void:
	if data is Dictionary and data.has("z"):
		_inv.przenies(int(data["z"]), i)
		_selected = i if _inv.sloty[i] != null else -1
		_refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_dragging = false
		_drag_from = -1
		_drop_target = -1
		if _inv != null and not _slots.is_empty():
			_refresh()
