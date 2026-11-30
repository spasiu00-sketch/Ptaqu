extends Area3D
class_name JumpscareTrigger

@export var tylko_raz: bool = true
@export var opoznienie: float = 0.0
@export var dzwiek: AudioStream
@export_range(-40.0, 12.0, 0.5) var glosnosc_db: float = 0.0
@export var obraz: Texture2D
@export var czas_pokazania: float = 0.8
@export var sila_wstrzasu: float = 0.15
@export var blysk: bool = true
@export var szok_poczytalnosci: float = 8.0   # ile poczytalności zabiera jumpscare (0 = nic)

var _uzyty: bool = false
var _straszak: Node3D


func _ready() -> void:
	_straszak = get_node_or_null("Straszak") as Node3D
	if _straszak:
		_straszak.visible = false
	if obraz == null:
		push_warning("JumpscareTrigger '%s': pole Obraz jest puste" % name)
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if _uzyty and tylko_raz:
		return
	if not (body is Gracz):   # wróg (Lowca) też jest CharacterBody3D i nie może tego odpalać
		return
	_uzyty = true
	if opoznienie > 0.0:
		# tween należy do tego węzła: jeśli zniknie, callback się nie odpali (zamiast błędu po await)
		var tw := create_tween()
		tw.tween_interval(opoznienie)
		tw.tween_callback(_odpal)
	else:
		_odpal()


func _odpal() -> void:
	_zagraj_dzwiek()
	if blysk:
		_blysk()
	_wstrzas()
	_szok()

	if obraz:
		_pokaz_obraz()
	if _straszak:
		_straszak.visible = true
		var tw := create_tween()
		tw.tween_interval(czas_pokazania)
		tw.tween_callback(_schowaj_straszaka)


func _schowaj_straszaka() -> void:
	if _straszak:
		_straszak.visible = false


func _szok() -> void:
	if szok_poczytalnosci <= 0.0:
		return
	var p := get_tree().get_first_node_in_group("poczytalnosc") as Poczytalnosc
	if p != null:
		p.szok(szok_poczytalnosci, false)   # bez glitcha: jumpscare ma już własny błysk


func _zagraj_dzwiek() -> void:
	if dzwiek == null:
		push_warning("JumpscareTrigger '%s': nie wybrano dzwieku w polu Dzwiek" % name)
		return
	var odtwarzacz := AudioStreamPlayer.new()
	odtwarzacz.stream = dzwiek
	odtwarzacz.volume_db = glosnosc_db
	add_child(odtwarzacz)
	odtwarzacz.finished.connect(odtwarzacz.queue_free)
	odtwarzacz.play()


func _pokaz_obraz() -> void:
	var warstwa := CanvasLayer.new()
	warstwa.layer = 101
	get_tree().root.add_child(warstwa)

	var tekstura := TextureRect.new()
	tekstura.texture = obraz
	tekstura.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tekstura.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tekstura.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warstwa.add_child(tekstura)
	tekstura.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tekstura.size = get_viewport().get_visible_rect().size
	tekstura.position = Vector2.ZERO

	# tween na samej warstwie: sprząta ją niezależnie od tego, czy trigger jeszcze istnieje
	var tw := warstwa.create_tween()
	tw.tween_interval(czas_pokazania)
	tw.tween_callback(warstwa.queue_free)


func _blysk() -> void:
	var warstwa := CanvasLayer.new()
	warstwa.layer = 100
	get_tree().root.add_child(warstwa)

	var prostokat := ColorRect.new()
	prostokat.color = Color(1, 1, 1, 0.8)
	prostokat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warstwa.add_child(prostokat)
	prostokat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	prostokat.size = get_viewport().get_visible_rect().size
	prostokat.position = Vector2.ZERO

	var tween := warstwa.create_tween()
	tween.tween_property(prostokat, "color:a", 0.0, 0.25)
	tween.tween_callback(warstwa.queue_free)


# Gracz co klatkę fizyki nadpisuje camera.h_offset / v_offset (kołysanie ze zmęczenia),
# więc wstrząs animujemy na jego właściwości shake_offset, którą dolicza do offsetów.
# Gdy kamera nie jest dzieckiem gracza z tą właściwością, animujemy offsety kamery bezpośrednio.
func _wstrzas() -> void:
	var kamera := get_viewport().get_camera_3d()
	if kamera == null or sila_wstrzasu <= 0.0:
		return

	var gracz := kamera.get_parent()

	if gracz != null and gracz.get("shake_offset") != null:
		var tween := gracz.create_tween()   # tween na graczu: wstrząs zawsze się wyzeruje
		for i in 8:
			var losowy := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * sila_wstrzasu
			tween.tween_property(gracz, "shake_offset", losowy, 0.04)
		tween.tween_property(gracz, "shake_offset", Vector2.ZERO, 0.06)
		return

	var tween2 := kamera.create_tween()
	for i in 8:
		var losowy2 := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * sila_wstrzasu
		tween2.tween_property(kamera, "h_offset", losowy2.x, 0.04)
		tween2.parallel().tween_property(kamera, "v_offset", losowy2.y, 0.04)
	tween2.tween_property(kamera, "h_offset", 0.0, 0.06)
	tween2.parallel().tween_property(kamera, "v_offset", 0.0, 0.06)
