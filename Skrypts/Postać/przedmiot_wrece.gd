extends Node3D
# Dowolny przedmiot trzymany w ręku (aparat, łyżka, klucz...).
# Wisi na korzeniu modelu, który jest dzieckiem węzła "Reka" (patrz reka_przedmiot.gd).
# Przedmiot jest dostępny, gdy gracz ma w ekwipunku Item z pola "Item"
# (albo gdy zaznaczone "Zawsze Dostepny", przydatne do testów).
#
# LPM = użycie: dźwięk, animacja, błysk światła (np. flesz aparatu) i sygnał "uzyto".
# Własne zachowanie dodasz, podpinając się pod sygnał: $Aparat.uzyto.connect(...)
# Po schowaniu przedmiotu model wraca do pozy spoczynkowej (także po przerwanej animacji).

signal uzyto

@export var nazwa_przedmiotu: String = "Przedmiot"   # pokazuje się po wyjęciu z kieszeni
@export var item: Item                               # ten sam plik .tres, który podnosisz z ziemi
@export var zawsze_dostepny: bool = false

@export_group("Użycie (LPM)")
@export var odstep: float = 0.5                      # minimalny czas między użyciami (s)
@export var dzwiek: AudioStream
@export var glosnosc_db: float = 0.0
@export var anim_player: AnimationPlayer             # puste = pierwszy AnimationPlayer w tym modelu
@export var animacja: StringName = &""               # puste = bez animacji
@export var blysk: Light3D                           # np. OmniLight3D jako flesz (domyślnie wyłączony)
@export var blysk_czas: float = 0.08

var _sfx: AudioStreamPlayer
var _wyposazony: bool = false
var _gotowy_od_ms: int = 0                           # do kiedy trwa przerwa między użyciami
var _tween_blysku: Tween
var _poza: Dictionary = {}                           # węzeł Node3D -> Transform3D w spoczynku


func _ready() -> void:
	_sfx = AudioStreamPlayer.new()
	_sfx.volume_db = glosnosc_db
	add_child(_sfx)

	if anim_player == null:
		var playery := find_children("*", "AnimationPlayer", true, false)
		if not playery.is_empty():
			anim_player = playery[0] as AnimationPlayer
	if blysk != null:
		blysk.visible = false

	# pozę zapisujemy dla dzieci (sam korzeń przesuwa reka_przedmiot.gd)
	for w in find_children("*", "Node3D", true, false):
		_poza[w] = (w as Node3D).transform


# ---------- Interfejs dla reka_przedmiot.gd ----------

func czy_dostepny() -> bool:
	if zawsze_dostepny:
		return true
	if item == null:
		return false
	var inv := get_node_or_null("/root/Inventory")
	return inv != null and bool(inv.ma(item))


func equip() -> void:
	_wyposazony = true


func unequip() -> void:
	_wyposazony = false
	if anim_player != null:
		anim_player.stop()
	_wylacz_blysk()
	_przywroc_poze()


func mozna_schowac() -> bool:
	return true


func uzyj_glowny() -> void:
	if not _wyposazony:
		return
	var teraz := Time.get_ticks_msec()
	if teraz < _gotowy_od_ms:
		return
	_gotowy_od_ms = teraz + int(maxf(odstep, 0.05) * 1000.0)

	if dzwiek != null:
		_sfx.stream = dzwiek
		_sfx.volume_db = glosnosc_db
		_sfx.play()
	if anim_player != null and animacja != &"" and anim_player.has_animation(animacja):
		anim_player.stop()
		_przywroc_poze()   # kolejne użycie startuje z czystej pozy, nie z środka poprzedniej animacji
		anim_player.play(animacja)
	if blysk != null:
		_zablysnij()

	uzyto.emit()


# ---------- Pomocnicze ----------

func _zablysnij() -> void:
	blysk.visible = true
	if _tween_blysku != null and _tween_blysku.is_valid():
		_tween_blysku.kill()
	# tween należy do tego węzła: po jego usunięciu nic się już nie odpali
	_tween_blysku = create_tween()
	_tween_blysku.tween_interval(maxf(blysk_czas, 0.01))
	_tween_blysku.tween_callback(_wylacz_blysk)


func _wylacz_blysk() -> void:
	if _tween_blysku != null and _tween_blysku.is_valid():
		_tween_blysku.kill()
	if blysk != null and is_instance_valid(blysk):
		blysk.visible = false


func _przywroc_poze() -> void:
	for w in _poza:
		if is_instance_valid(w):
			(w as Node3D).transform = _poza[w]
