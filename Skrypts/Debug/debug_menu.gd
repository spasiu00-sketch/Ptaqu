extends CanvasLayer
## Global Debug Menu (F1 toggle). Register as Autoload "Debugmode" in Project Settings.

@export var toggle_key: Key = KEY_F1
@export var debug_build_only: bool = true
@export var show_hud_on_start: bool = false
@export var noclip_speed: float = 8.0

const COL_PANEL := Color(0.030, 0.024, 0.027, 0.96)
const COL_BORDER := Color(0.30, 0.04, 0.04)
const COL_TEXT := Color(0.83, 0.79, 0.73)
const COL_BLOOD := Color(0.82, 0.14, 0.11)
const COL_HUD := Color(0.55, 1.0, 0.60)
const INTRO_GROUP := "intro_aktywne"
const MAX_LOGS := 6
const RENDER_MODES := [
	Viewport.DEBUG_DRAW_DISABLED,
	Viewport.DEBUG_DRAW_UNSHADED,
	Viewport.DEBUG_DRAW_WIREFRAME,
	Viewport.DEBUG_DRAW_OVERDRAW,
]

var player: Gracz
var _is_open: bool = false
var _prev_control_locked: bool = false
var _paused_by_debug: bool = false
var _next_search_ms: int = 0

var _god_mode: bool = false
var _noclip: bool = false
var _infinite_battery: bool = false
var _creature_spam: bool = false
var _creature_orig: Dictionary = {}
var _saved_pos: Vector3 = Vector3.ZERO
var _saved_rot: Vector2 = Vector2.ZERO
var _has_saved_pos: bool = false

var _creature_cache: CzarnyStwor
var _glitch_cache: GlitchKamery
var _sanity_cache: Poczytalnosc
var _route_debug_cache: DebugTrasy
var _debug_battery: Item
var _debug_test_item: Item

var _root: Control
var _panel: PanelContainer
var _tabs: TabContainer
var _hud: Label
var _lbl_inv: Label
var _lbl_sanity: Label
var _lbl_enemy: Label
var _lbl_route: Label
var _jumpscare_list: VBoxContainer
var _opt_render: OptionButton
var _checks: Array[Dictionary] = []
var _sliders: Array[Dictionary] = []
var _logs: PackedStringArray = []
var _hud_timer: float = 0.0


func _ready() -> void:
	if debug_build_only and not OS.is_debug_build():
		queue_free()
		return
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	RenderingServer.set_debug_generate_wireframes(true)
	_build_ui()
	_panel.visible = false
	_hud.visible = show_hud_on_start


# ---------- Input & Menu State ----------

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == toggle_key:
		get_viewport().set_input_as_handled()
		_toggle()


func _toggle() -> void:
	if _is_open:
		_close()
		return
	if not get_tree().get_nodes_in_group(INTRO_GROUP).is_empty() or get_tree().paused:
		return
	_open()


func _open() -> void:
	_is_open = true
	var p := _get_player()
	if p != null:
		if p.call("_inventory_open"):
			p.call("_toggle_inventory")
		_prev_control_locked = p.kontrola_zablokowana
		p.kontrola_zablokowana = true
	_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_rebuild_jumpscares()
	_sync_controls()
	_refresh_live_labels()


func _close() -> void:
	_is_open = false
	_panel.visible = false
	if _paused_by_debug:
		_paused_by_debug = false
		get_tree().paused = false
	var p := _get_player()
	if p != null:
		p.kontrola_zablokowana = _prev_control_locked
		if not p.is_dead():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------- Node Lookups ----------

func _find_first_by_type(root: Node, predicate: Callable) -> Node:
	if root != self and predicate.call(root):
		return root
	for child in root.get_children():
		var found := _find_first_by_type(child, predicate)
		if found != null:
			return found
	return null


func _get_player() -> Gracz:
	if is_instance_valid(player):
		return player
	player = null
	_noclip = false
	_creature_cache = null
	_glitch_cache = null
	_sanity_cache = null
	if Time.get_ticks_msec() < _next_search_ms:
		return null
	_next_search_ms = Time.get_ticks_msec() + 500
	player = _find_first_by_type(get_tree().root, func(n: Node) -> bool: return n is Gracz) as Gracz
	return player


func _get_flashlight() -> Flashlight:
	var p := _get_player()
	if p == null:
		return null
	var light := p.get_active_light_source()
	if light is Flashlight:
		return light as Flashlight
	if p.hand != null:
		for handler in p.hand._handlers:
			if handler is Flashlight:
				return handler as Flashlight
	return null


func _get_eyes() -> Object:
	var p := _get_player()
	return p.oczy if p != null else null


func _get_creature() -> CzarnyStwor:
	if is_instance_valid(_creature_cache):
		return _creature_cache
	var p := _get_player()
	if p != null:
		_creature_cache = _find_first_by_type(p, func(n: Node) -> bool: return n is CzarnyStwor) as CzarnyStwor
	return _creature_cache


func _get_glitch() -> GlitchKamery:
	if is_instance_valid(_glitch_cache):
		return _glitch_cache
	_glitch_cache = _find_first_by_type(get_tree().root, func(n: Node) -> bool: return n is GlitchKamery) as GlitchKamery
	return _glitch_cache


func _get_route_debugger() -> DebugTrasy:
	if is_instance_valid(_route_debug_cache):
		return _route_debug_cache
	_route_debug_cache = _find_first_by_type(get_tree().root, func(n: Node) -> bool: return n is DebugTrasy) as DebugTrasy
	if _route_debug_cache == null and get_tree().current_scene != null:
		_route_debug_cache = DebugTrasy.new()
		_route_debug_cache.name = "DebugTrasy"
		get_tree().current_scene.add_child(_route_debug_cache)
		_log("Created DebugTrasy node")
	return _route_debug_cache


func _get_sanity() -> Poczytalnosc:
	if is_instance_valid(_sanity_cache):
		return _sanity_cache
	_sanity_cache = get_tree().get_first_node_in_group("poczytalnosc") as Poczytalnosc
	return _sanity_cache


func _get_enemies() -> Array[Lowca]:
	var list: Array[Lowca] = []
	for n in get_tree().get_nodes_in_group("wrog"):
		if n is Lowca:
			list.append(n as Lowca)
	return list


func _get_first_enemy() -> Lowca:
	var list := _get_enemies()
	return list[0] if not list.is_empty() else null


func _get_inventory() -> Node:
	return get_node_or_null("/root/Inventory")


func _get_environment() -> Environment:
	var we := _find_first_by_type(get_tree().root, func(n: Node) -> bool: return n is WorldEnvironment) as WorldEnvironment
	return we.environment if we != null else null


func _log(msg: String) -> void:
	print("[debug] ", msg)
	_logs.append(msg)
	while _logs.size() > MAX_LOGS:
		_logs.remove_at(0)


# ---------- Actions: Player ----------

func _damage_player(amount: float) -> void:
	var p := _get_player()
	if p != null:
		p.take_damage(amount)
		_log("Damage: %.0f" % amount)


func _heal_player(amount: float) -> void:
	var p := _get_player()
	if p != null:
		p.heal(amount)
		_log("Heal: %.0f" % amount)


func _kill_player() -> void:
	var p := _get_player()
	if p != null and not p.is_dead():
		p.take_damage(p.health + 1.0)
		_log("Player killed")


func _set_player_health(val: float) -> void:
	var p := _get_player()
	if p != null and not p.is_dead():
		p.call("_set_health", val)


func _set_god_mode(enabled: bool) -> void:
	_god_mode = enabled
	_log("Godmode: %s" % enabled)


func _set_noclip(enabled: bool) -> void:
	var p := _get_player()
	_noclip = enabled and p != null
	if p != null:
		p.set_physics_process(not _noclip)
		p.velocity = Vector3.ZERO
	_log("Noclip: %s" % _noclip)


func _save_position() -> void:
	var p := _get_player()
	if p == null:
		return
	_saved_pos = p.global_position
	_saved_rot = Vector2(p.camera.rotation.x, p.rotation.y)
	_has_saved_pos = true
	_log("Saved pos %.1f %.1f %.1f" % [_saved_pos.x, _saved_pos.y, _saved_pos.z])


func _load_position() -> void:
	var p := _get_player()
	if p == null or not _has_saved_pos:
		_log("No saved position")
		return
	p.global_position = _saved_pos
	p.velocity = Vector3.ZERO
	p.camera.rotation.x = _saved_rot.x
	p.rotation.y = _saved_rot.y
	_log("Loaded saved position")


func _reload_scene() -> void:
	var inv := _get_inventory()
	if inv != null and inv.has_method("reset"):
		inv.reset()
	_close()
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


# ---------- Actions: Flashlight & Inventory ----------

func _give_flashlight() -> void:
	var p := _get_player()
	var fl := _get_flashlight()
	var inv := _get_inventory()
	if p == null or fl == null or inv == null or fl.item == null:
		_log("Flashlight item or node missing")
		return
	if not inv.ma(fl.item):
		inv.dodaj(fl.item, 1)
	if p.hand != null:
		p.hand.wyposaz_obsluge(fl)
	_log("Equipped flashlight")


func _holster_held() -> void:
	var p := _get_player()
	if p != null and p.hand != null:
		p.hand._select_slot_index(-1)
		_log("Holstered held item")


func _set_battery_percent(pct: float) -> void:
	var fl := _get_flashlight()
	if fl != null:
		fl.battery = fl.max_battery * clampf(pct, 0.0, 100.0) / 100.0
		if pct > fl.flicker_below:
			fl._flicker_sound_played = false
		_log("Battery set to %.0f%%" % pct)


func _toggle_flashlight() -> void:
	var fl := _get_flashlight()
	if fl != null:
		fl.uzyj_glowny()


func _reload_flashlight() -> void:
	var fl := _get_flashlight()
	if fl != null:
		fl.probuj_przeladowac()


func _get_battery_resource() -> Item:
	var fl := _get_flashlight()
	if fl != null and fl.battery_item != null:
		return fl.battery_item
	if _debug_battery == null:
		_debug_battery = Item.new()
		_debug_battery.nazwa = fl.battery_name if fl != null else "Bateria"
		_debug_battery.opis = "Debug battery."
		_debug_battery.stackowalny = true
		_debug_battery.max_stack = 99
		_debug_battery.uzywalny = true
		_debug_battery.laduje_baterie = 100.0
	return _debug_battery


func _add_batteries(count: int) -> void:
	var inv := _get_inventory()
	if inv != null:
		_log("Add batteries x%d: %s" % [count, "OK" if inv.dodaj(_get_battery_resource(), count) else "Full"])
		_refresh_live_labels()


func _add_test_item() -> void:
	var inv := _get_inventory()
	if inv == null:
		return
	if _debug_test_item == null:
		_debug_test_item = Item.new()
		_debug_test_item.nazwa = "Debug Item"
		_debug_test_item.opis = "Spawned via Debug Menu."
	_log("Add test item: %s" % ("OK" if inv.dodaj(_debug_test_item, 1) else "Full"))
	_refresh_live_labels()


func _clear_inventory() -> void:
	var inv := _get_inventory()
	if inv != null:
		inv.reset()
		_log("Inventory cleared")
		_refresh_live_labels()


# ---------- Actions: Fear & Sanity ----------

func _trigger_eyes() -> void:
	var eyes := _get_eyes()
	if eyes != null:
		eyes.wymus()
		_log("Triggered red eyes")


func _trigger_creature() -> void:
	var c := _get_creature()
	if c == null:
		var p := _get_player()
		if p == null:
			return
		c = CzarnyStwor.new()
		c.name = "CzarnyStwor"
		p.add_child(c)
		_creature_cache = c
	c.wymus()
	_log("Triggered shadow creature")


func _set_creature_spam(enabled: bool) -> void:
	var c := _get_creature()
	if c == null:
		return
	if enabled and not _creature_spam:
		_creature_orig = {"szansa": c.szansa, "interwal": c.interwal_sprawdzania, "cooldown": c.cooldown}
		c.szansa = 1.0
		c.interwal_sprawdzania = 2.0
		c.cooldown = 0.0
		_creature_spam = true
	elif not enabled and _creature_spam:
		c.szansa = _creature_orig["szansa"]
		c.interwal_sprawdzania = _creature_orig["interwal"]
		c.cooldown = _creature_orig["cooldown"]
		_creature_spam = false
	_log("Creature spam: %s" % _creature_spam)


func _trigger_glitch(duration: float, intensity: float) -> void:
	var gk := _get_glitch()
	if gk == null and get_tree().current_scene != null:
		gk = GlitchKamery.new()
		get_tree().current_scene.add_child(gk)
		_glitch_cache = gk
	if gk != null:
		gk.trigger(duration, intensity)
		_log("Triggered camera glitch")


func _rebuild_jumpscares() -> void:
	if _jumpscare_list == null:
		return
	for child in _jumpscare_list.get_children():
		child.queue_free()
	var triggers := get_tree().root.find_children("*", "JumpscareTrigger", true, false)
	if triggers.is_empty():
		var lbl := Label.new()
		lbl.text = "(No JumpscareTrigger nodes in scene)"
		_jumpscare_list.add_child(lbl)
		return
	for node in triggers:
		var t := node as JumpscareTrigger
		if t == null:
			continue
		_add_button_row(_jumpscare_list, [
			["Fire: %s" % t.name, func() -> void:
				if is_instance_valid(t):
					t.call("_odpal")
					_log("Fired jumpscare: %s" % t.name)],
			["TP to Trigger", func() -> void:
				var p := _get_player()
				if p != null and is_instance_valid(t):
					p.global_position = t.global_position + Vector3.UP * 0.3
					p.velocity = Vector3.ZERO
					_log("Teleported to: %s" % t.name)],
		])


func _change_sanity(delta_val: float) -> void:
	var s := _get_sanity()
	if s != null:
		s.zmniejsz(-delta_val)
		_log("Sanity %+.0f -> %.0f%%" % [delta_val, s.procent()])
		_refresh_live_labels()


func _set_sanity_percent(pct: float) -> void:
	var s := _get_sanity()
	if s != null:
		s.ustaw(s.maksimum * pct / 100.0)
		_refresh_live_labels()


func _sanity_shock() -> void:
	var s := _get_sanity()
	if s != null:
		s.szok(8.0, true)
		_log("Applied sanity shock (-8 + glitch)")
		_refresh_live_labels()


# ---------- Actions: Enemy ----------

func _for_each_enemy(fn: Callable) -> bool:
	var list := _get_enemies()
	if list.is_empty():
		_log("No enemies in group 'wrog'")
		return false
	for e in list:
		fn.call(e)
	return true


func _enemy_stun_one(e: Lowca) -> void:
	if int(e.get("_state")) != Lowca.State.ASLEEP:
		e.call("_apply_stun")


func _teleport_enemy_behind_player() -> void:
	var p := _get_player()
	if p == null:
		return
	var pos := p.global_position + p.global_transform.basis.z * 8.0
	if _for_each_enemy(func(e: Lowca) -> void:
		e.obudz()
		e.global_position = pos
		e.velocity = Vector3.ZERO):
		_log("Teleported enemy 8m behind player")


func _teleport_player_to_enemy() -> void:
	var p := _get_player()
	var e := _get_first_enemy()
	if p == null or e == null:
		_log("Enemy or player not found")
		return
	p.global_position = e.global_position - e.global_transform.basis.z * 3.0 + Vector3.UP * 0.5
	p.velocity = Vector3.ZERO
	_log("Teleported 3m in front of enemy")


# ---------- Loop & Live Telemetry ----------

func _process(delta: float) -> void:
	var p := _get_player() if (_god_mode or _noclip) else null

	if _god_mode and p != null and not p.is_dead() and p.health < p.max_health:
		p.heal(p.max_health)

	if _infinite_battery:
		var fl := _get_flashlight()
		if fl != null:
			fl.battery = fl.max_battery

	if _noclip and p != null and not p.is_dead() and not _is_open and not get_tree().paused:
		var move_in := Input.get_vector("left", "right", "forward", "back")
		var dir := p.camera.global_transform.basis * Vector3(move_in.x, 0.0, move_in.y)
		if Input.is_physical_key_pressed(KEY_SPACE):
			dir.y += 1.0
		if Input.is_physical_key_pressed(KEY_CTRL):
			dir.y -= 1.0
		var speed := noclip_speed * (3.0 if Input.is_action_pressed("sprint") else 1.0)
		p.global_position += dir.limit_length(1.0) * speed * delta
		p.velocity = Vector3.ZERO

	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.15
		if _hud.visible:
			_refresh_hud()
		if _is_open:
			_refresh_live_labels()


func _refresh_live_labels() -> void:
	if _lbl_inv != null:
		var inv := _get_inventory()
		if inv == null:
			_lbl_inv.text = "(Inventory autoload missing)"
		else:
			var lines := PackedStringArray()
			for i in inv.ROZMIAR:
				var slot = inv.sloty[i]
				if slot != null:
					lines.append("%2d: %s x%d" % [i + 1, slot.item.nazwa, slot.ilosc])
			_lbl_inv.text = "\n".join(lines) if not lines.is_empty() else "(Empty)"

	if _lbl_sanity != null:
		var s := _get_sanity()
		if s == null:
			_lbl_sanity.text = "(Poczytalnosc node not found)"
		else:
			var threat := 0.0
			for e in _get_enemies():
				threat = maxf(threat, e.zagrozenie())
			_lbl_sanity.text = "Sanity: %.0f%% | Fear: %.2f\nIn Light: %s | Rate: %+.2f/s | Threat: %.2f" % [
				s.procent(), s.poziom_strachu(), "YES" if bool(s.get("_w_swietle")) else "NO", s.zmiana_na_s, threat
			]

	if _lbl_enemy != null:
		var enemies := _get_enemies()
		if enemies.is_empty():
			_lbl_enemy.text = "(No enemies in scene)"
		else:
			var lines := PackedStringArray()
			for e in enemies:
				var st := int(e.get("_state"))
				lines.append("%s: %s" % [e.name, Lowca.State.keys()[st]])
				if st == Lowca.State.ASLEEP:
					lines.append("  Wakes in %.0fs" % maxf(float(e.get("_wake_delay")), 0.0))
					continue
				var sight_r := float(e.call("_get_effective_sight_range")) if e.gracz != null else 0.0
				lines.append("  Alertness: %.2f | Sees: %s | LOS: %s" % [
					e.czujnosc, "YES" if bool(e.get("_can_see_player")) else "no", "YES" if bool(e.get("_has_los")) else "no"
				])
				lines.append("  Dist: %.1fm | Sight Range: %.1fm | Threat: %.2f" % [
					float(e.get("_dist_to_player")), sight_r, e.zagrozenie()
				])
				lines.append("  NavMesh: %s | Stun: %.1f / %.1fs" % [
					"OK" if bool(e.get("_nav_ready")) else "MISSING", float(e.get("_blind_accum")), e.czas_do_oglusz
				])
			_lbl_enemy.text = "\n".join(lines)

	if _lbl_route != null:
		var rd := _get_route_debugger()
		if rd == null or not rd.enabled:
			_lbl_route.text = "(Route preview disabled — toggle above)"
		else:
			_lbl_route.text = rd.info_text if rd.info_text != "" else "(Waiting for enemy data...)"


func _refresh_hud() -> void:
	var lines := PackedStringArray()
	lines.append("FPS %d | %.1f ms | Draw Calls %d" % [
		Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	])

	var p := _get_player()
	if p != null:
		lines.append("Pos: %.1f, %.1f, %.1f | Speed: %.1f (%s)" % [
			p.global_position.x, p.global_position.y, p.global_position.z,
			float(p.get("_h_speed")), "crouch" if p.get("_crouching") else ("sprint" if p.get("_sprinting") else "stand")
		])
		lines.append("HP: %.0f/%.0f | Stamina: %.0f%%" % [p.health, p.max_health, p.stamina * 100.0])
		var fl := _get_flashlight()
		if fl != null:
			lines.append("Flashlight: %s | Battery: %.0f%%" % [
				"ON" if fl.is_on else "OFF", fl.battery / maxf(fl.max_battery, 0.001) * 100.0
			])

	var s := _get_sanity()
	if s != null:
		lines.append("Sanity: %.0f%% (%+.2f/s)" % [s.procent(), s.zmiana_na_s])

	for e in _get_enemies():
		var st := int(e.get("_state"))
		lines.append("Enemy %s: %s (Alert %.2f, %.1fm)" % [
			e.name, Lowca.State.keys()[st], e.czujnosc, float(e.get("_dist_to_player"))
		])

	for entry in _logs:
		lines.append("> " + entry)
	_hud.text = "\n".join(lines)


# ---------- UI Construction ----------

func _make_style(bg: Color, border: Color, margin: int = 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.set_content_margin_all(margin)
	return s


func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	var normal := _make_style(Color(0.10, 0.025, 0.025), Color(0.38, 0.06, 0.05))
	var hover := _make_style(Color(0.19, 0.035, 0.030), Color(0.85, 0.15, 0.11))
	var pressed := _make_style(Color(0.06, 0.012, 0.012), Color(0.55, 0.09, 0.07))
	for ctrl_type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", ctrl_type, normal)
		t.set_stylebox("hover", ctrl_type, hover)
		t.set_stylebox("pressed", ctrl_type, pressed)
		t.set_stylebox("focus", ctrl_type, hover)
		t.set_color("font_color", ctrl_type, COL_TEXT)
		t.set_color("font_hover_color", ctrl_type, Color(1.0, 0.85, 0.80))
		t.set_color("font_pressed_color", ctrl_type, COL_BLOOD)
	for ctrl_type in ["Label", "CheckBox"]:
		t.set_color("font_color", ctrl_type, COL_TEXT)
	t.set_stylebox("panel", "TabContainer", StyleBoxEmpty.new())
	t.set_stylebox("tab_selected", "TabContainer", _make_style(Color(0.17, 0.03, 0.03), COL_BLOOD, 5))
	t.set_stylebox("tab_unselected", "TabContainer", _make_style(Color(0.06, 0.04, 0.04), COL_BORDER, 5))
	t.set_stylebox("tab_hovered", "TabContainer", _make_style(Color(0.12, 0.03, 0.03), COL_BLOOD, 5))
	return t


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_hud = Label.new()
	_hud.anchor_left = 1.0
	_hud.anchor_right = 1.0
	_hud.offset_right = -12.0
	_hud.offset_top = 10.0
	_hud.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_theme_font_size_override("font_size", 15)
	_hud.add_theme_color_override("font_color", COL_HUD)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 5)
	_root.add_child(_hud)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_panel.offset_left = 12.0
	_panel.offset_right = 600.0
	_panel.offset_top = 12.0
	_panel.offset_bottom = -12.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.theme = _build_theme()
	_panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER, 10))
	_root.add_child(_panel)

	var col := VBoxContainer.new()
	_panel.add_child(col)

	var title := Label.new()
	title.text = "DEBUG MENU   [F1 - Close]"
	title.add_theme_color_override("font_color", COL_BLOOD)
	title.add_theme_font_size_override("font_size", 18)
	col.add_child(title)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_tabs)

	_tab_player()
	_tab_flashlight()
	_tab_inventory()
	_tab_fear()
	_tab_sanity()
	_tab_enemy()
	_tab_route()
	_tab_world()
	_tab_render()


func _add_tab(tab_name: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	return box


func _add_header(box: Control, text: String) -> void:
	var lbl := Label.new()
	lbl.text = "— " + text + " —"
	lbl.add_theme_color_override("font_color", COL_BLOOD)
	box.add_child(lbl)


func _add_hint(box: Control, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", Color(0.52, 0.47, 0.43))
	box.add_child(lbl)


func _add_live_label(box: Control) -> Label:
	var lbl := Label.new()
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", COL_HUD)
	box.add_child(lbl)
	return lbl


func _add_button_row(box: Control, items: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	for entry in items:
		var btn := Button.new()
		btn.text = entry[0]
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(entry[1])
		row.add_child(btn)


func _add_check(box: Control, text: String, getter: Callable, setter: Callable) -> void:
	var cb := CheckBox.new()
	cb.text = text
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(setter)
	box.add_child(cb)
	_checks.append({"c": cb, "g": getter})


func _add_prop_check(box: Control, text: String, target_fn: Callable, prop: String, invert: bool = false) -> void:
	_add_check(box, text,
		func() -> bool:
			var obj = target_fn.call()
			return obj != null and (bool(obj.get(prop)) != invert),
		func(val: bool) -> void:
			var obj = target_fn.call()
			if obj != null:
				obj.set(prop, val != invert))


func _add_enemy_check(box: Control, text: String, prop: String) -> void:
	_add_check(box, text,
		func() -> bool:
			var e := _get_first_enemy()
			return e != null and bool(e.get(prop)),
		func(val: bool) -> void:
			for e in _get_enemies():
				e.set(prop, val))


func _add_slider(box: Control, text: String, min_v: float, max_v: float, step_v: float,
		getter: Callable, setter: Callable, fmt: String = "%.1f") -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size.x = 170
	row.add_child(lbl)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.x = 120
	row.add_child(slider)
	var val_lbl := Label.new()
	val_lbl.custom_minimum_size.x = 56
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val_lbl)
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = fmt % v
		setter.call(v))
	_sliders.append({"s": slider, "g": getter, "w": val_lbl, "f": fmt})


func _add_prop_slider(box: Control, text: String, min_v: float, max_v: float, step_v: float,
		target_fn: Callable, prop: String, fmt: String = "%.1f") -> void:
	_add_slider(box, text, min_v, max_v, step_v,
		func() -> float:
			var obj = target_fn.call()
			return float(obj.get(prop)) if obj != null else min_v,
		func(v: float) -> void:
			var obj = target_fn.call()
			if obj != null:
				obj.set(prop, v),
		fmt)


func _add_enemy_slider(box: Control, text: String, min_v: float, max_v: float, step_v: float,
		prop: String, fmt: String = "%.1f") -> void:
	_add_slider(box, text, min_v, max_v, step_v,
		func() -> float:
			var e := _get_first_enemy()
			return float(e.get(prop)) if e != null else min_v,
		func(v: float) -> void:
			for e in _get_enemies():
				e.set(prop, v),
		fmt)


func _sync_controls() -> void:
	for entry in _checks:
		(entry["c"] as CheckBox).set_pressed_no_signal(bool(entry["g"].call()))
	for entry in _sliders:
		var v := float(entry["g"].call())
		(entry["s"] as HSlider).set_value_no_signal(v)
		(entry["w"] as Label).text = (entry["f"] as String) % v
	_opt_render.select(maxi(RENDER_MODES.find(get_viewport().debug_draw), 0))


# ---------- Tabs ----------

func _tab_player() -> void:
	var b := _add_tab("Player")
	_add_header(b, "HEALTH")
	_add_button_row(b, [["-10 HP", _damage_player.bind(10.0)], ["+10 HP", _heal_player.bind(10.0)]])
	_add_button_row(b, [["Full Heal", _heal_player.bind(1000.0)], ["Kill", _kill_player]])
	_add_slider(b, "Health", 1.0, 100.0, 1.0,
		func() -> float: return _get_player().health if _get_player() != null else 100.0,
		_set_player_health, "%.0f")
	_add_check(b, "Godmode", func() -> bool: return _god_mode, _set_god_mode)
	_add_header(b, "MOVEMENT")
	_add_check(b, "Noclip (WASD, Space up, Ctrl down, Shift x3)", func() -> bool: return _noclip, _set_noclip)
	_add_prop_check(b, "Infinite Stamina", _get_player, "stamina_enabled", true)
	_add_prop_check(b, "Crouch Toggle", _get_player, "crouch_toggle")
	_add_button_row(b, [["Save Position", _save_position], ["Load Position", _load_position]])
	_add_header(b, "CONSOLE LOGS")
	_add_prop_check(b, "Footsteps", _get_player, "debug_footsteps")
	_add_prop_check(b, "Sprint Audio", _get_player, "debug_sprint_audio")
	_add_prop_check(b, "Animations", _get_player, "debug_animations")


func _tab_flashlight() -> void:
	var b := _add_tab("Flashlight")
	_add_button_row(b, [["Equip Flashlight", _give_flashlight], ["Holster Held", _holster_held]])
	_add_button_row(b, [["Toggle Light", _toggle_flashlight], ["Reload Battery", _reload_flashlight]])
	_add_button_row(b, [["Battery 100%", _set_battery_percent.bind(100.0)], ["Battery 15%", _set_battery_percent.bind(15.0)]])
	_add_check(b, "Infinite Battery", func() -> bool: return _infinite_battery, func(w: bool) -> void: _infinite_battery = w)
	_add_slider(b, "Battery %", 0.0, 100.0, 1.0,
		func() -> float:
			var fl := _get_flashlight()
			return fl.battery / maxf(fl.max_battery, 0.001) * 100.0 if fl != null else 0.0,
		_set_battery_percent, "%.0f")
	_add_prop_slider(b, "Light Energy", 0.0, 10.0, 0.1, _get_flashlight, "base_energy")
	_add_prop_slider(b, "Drain / s", 0.0, 10.0, 0.1, _get_flashlight, "drain_per_second")


func _tab_inventory() -> void:
	var b := _add_tab("Inventory")
	_add_button_row(b, [["+1 Battery", _add_batteries.bind(1)], ["+5 Batteries", _add_batteries.bind(5)]])
	_add_button_row(b, [["Add Test Item", _add_test_item], ["Clear Inventory", _clear_inventory]])
	_add_header(b, "SLOTS")
	_lbl_inv = Label.new()
	_lbl_inv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_child(_lbl_inv)


func _tab_fear() -> void:
	var b := _add_tab("Fear")
	_add_header(b, "RED EYES")
	_add_button_row(b, [["Spawn Eyes", _trigger_eyes]])
	_add_prop_check(b, "Eyes Enabled", _get_eyes, "wlaczony")
	_add_header(b, "SHADOW CREATURE")
	_add_button_row(b, [["Spawn Creature", _trigger_creature]])
	_add_prop_check(b, "Creature Enabled", _get_creature, "wlaczony")
	_add_check(b, "Frequent Spawn Mode (100%, 2s)", func() -> bool: return _creature_spam, _set_creature_spam)
	_add_header(b, "CAMERA GLITCH")
	_add_button_row(b, [["Random Glitch", _trigger_glitch.bind(-1.0, -1.0)], ["Strong Glitch 1s", _trigger_glitch.bind(1.0, 1.0)]])
	_add_prop_check(b, "Glitch Enabled", _get_glitch, "wlaczony")
	_add_header(b, "JUMPSCARES")
	_jumpscare_list = VBoxContainer.new()
	_jumpscare_list.add_theme_constant_override("separation", 4)
	b.add_child(_jumpscare_list)


func _tab_sanity() -> void:
	var b := _add_tab("Sanity")
	_add_header(b, "LIVE STATE")
	_lbl_sanity = _add_live_label(b)
	_add_header(b, "CONTROLS")
	_add_button_row(b, [["-10", _change_sanity.bind(-10.0)], ["+10", _change_sanity.bind(10.0)]])
	_add_button_row(b, [["0%", _set_sanity_percent.bind(0.0)], ["50%", _set_sanity_percent.bind(50.0)], ["100%", _set_sanity_percent.bind(100.0)]])
	_add_button_row(b, [["Shock (-8 + Glitch)", _sanity_shock]])
	_add_slider(b, "Sanity %", 0.0, 100.0, 1.0,
		func() -> float:
			var s := _get_sanity()
			return s.procent() if s != null else 100.0,
		_set_sanity_percent, "%.0f")
	_add_prop_check(b, "Sanity Active", _get_sanity, "wlaczona")
	_add_prop_check(b, "Sanity Effects Active", _get_sanity, "skutki_wlaczone")


func _tab_enemy() -> void:
	var b := _add_tab("Enemy")
	_add_header(b, "LIVE STATE")
	_lbl_enemy = _add_live_label(b)
	_add_header(b, "ACTIONS")
	_add_button_row(b, [["Wake Up", func() -> void: _for_each_enemy(func(e: Lowca) -> void: e.obudz())],
		["Sleep", func() -> void: _for_each_enemy(func(e: Lowca) -> void: e.uspij())]])
	_add_button_row(b, [["Force Chase (F9)", func() -> void: _for_each_enemy(func(e: Lowca) -> void: e.wymus_poscig())],
		["Stun", func() -> void: _for_each_enemy(_enemy_stun_one)]])
	_add_button_row(b, [["TP Behind Player", _teleport_enemy_behind_player], ["TP Player to Enemy", _teleport_player_to_enemy]])
	_add_enemy_check(b, "Enemy Active", "aktywny")
	_add_enemy_check(b, "Flashlight Stun Enabled", "oslepianie_latarka")
	_add_enemy_check(b, "Far Off-Screen Teleport", "teleport_gdy_daleko")
	_add_enemy_check(b, "Log State Transitions", "debug_stan")
	_add_header(b, "TUNING")
	_add_enemy_slider(b, "Patrol Speed", 0.0, 6.0, 0.1, "predkosc_patrolu")
	_add_enemy_slider(b, "Chase Speed", 0.0, 10.0, 0.1, "predkosc_poscigu")
	_add_enemy_slider(b, "Sight Range", 0.0, 40.0, 0.5, "zasieg_wzroku")
	_add_enemy_slider(b, "Attack Damage", 0.0, 100.0, 1.0, "obrazenia", "%.0f")


func _tab_route() -> void:
	var b := _add_tab("Route")
	_add_header(b, "VISUALIZATION")
	_add_check(b, "Draw 3D Route & NavMesh Diagnostics",
		func() -> bool:
			var rd := _get_route_debugger()
			return rd != null and rd.enabled,
		func(val: bool) -> void:
			var rd := _get_route_debugger()
			if rd != null:
				rd.enabled = val
				_refresh_live_labels())
	_add_check(b, "Show Top-Right Telemetry HUD",
		func() -> bool: return _hud.visible,
		func(val: bool) -> void: _hud.visible = val)
	_add_prop_slider(b, "Off-Mesh Threshold (m)", 0.2, 5.0, 0.1, _get_route_debugger, "off_mesh_threshold")
	_add_prop_slider(b, "Console Log Interval (s)", 0.0, 10.0, 0.5, _get_route_debugger, "log_interval")
	_add_header(b, "LIVE DIAGNOSTICS")
	_lbl_route = _add_live_label(b)
	_add_hint(b, "Green cross = on NavMesh, Red = off NavMesh, Gray = patrol route, Yellow = NavMesh path, Cyan = direct line, Magenta = facing (-Z), White = velocity.")


func _tab_world() -> void:
	var b := _add_tab("World")
	_add_check(b, "Show Top-Right Telemetry HUD",
		func() -> bool: return _hud.visible,
		func(val: bool) -> void: _hud.visible = val)
	_add_check(b, "Pause SceneTree",
		func() -> bool: return get_tree().paused,
		func(val: bool) -> void:
			_paused_by_debug = val
			get_tree().paused = val)
	_add_slider(b, "Time Scale", 0.0, 3.0, 0.05,
		func() -> float: return Engine.time_scale,
		func(v: float) -> void: Engine.time_scale = v, "%.2f")
	_add_header(b, "ENVIRONMENT")
	_add_check(b, "Fog",
		func() -> bool:
			var env := _get_environment()
			return env != null and env.fog_enabled,
		func(val: bool) -> void:
			var env := _get_environment()
			if env != null:
				env.fog_enabled = val)
	_add_button_row(b, [["Reload Scene (+ Reset Inventory)", _reload_scene]])


func _tab_render() -> void:
	var b := _add_tab("Render")
	_add_header(b, "DEBUG DRAW MODE")
	_opt_render = OptionButton.new()
	_opt_render.focus_mode = Control.FOCUS_NONE
	for label in ["Normal", "Unshaded", "Wireframe", "Overdraw"]:
		_opt_render.add_item(label)
	_opt_render.item_selected.connect(func(i: int) -> void:
		get_viewport().debug_draw = RENDER_MODES[i])
	b.add_child(_opt_render)
	_add_header(b, "PERFORMANCE")
	_add_check(b, "VSync",
		func() -> bool: return DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		func(val: bool) -> void:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if val else DisplayServer.VSYNC_DISABLED))
	_add_slider(b, "Max FPS (0 = uncapped)", 0.0, 240.0, 5.0,
		func() -> float: return float(Engine.max_fps),
		func(v: float) -> void: Engine.max_fps = int(v), "%.0f")
