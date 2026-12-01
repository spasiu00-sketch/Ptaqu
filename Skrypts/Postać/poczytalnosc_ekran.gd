class_name EkranPoczytalnosci
extends CanvasLayer
# Wskaźnik poczytalności: segmentowy pasek w lewym dolnym rogu + procent.
# Pokazuje się SAM, gdy poczytalność zaczyna spadać (ciemność, oczy, wróg), i gaśnie,
# gdy wróci do pełna - gracz od razu widzi, że ciemność go zjada.
# Kolor: wysoka = kość słoniowa, średnia = bursztyn, niska = krew.
# Przy zerze pasek pulsuje (wtedy gracz traci życie).
#
# USTAWIENIE: nie dodawaj tego węzła ręcznie - tworzy go Poczytalnosc gracza (grupa "Ekran").

const FONTY := ["Monocraft", "Minecraft", "Minecraftia", "Consolas", "DejaVu Sans Mono", "monospace"]

@export_group("Pasek")
@export var segmentow: int = 10
@export var szerokosc: float = 260.0
@export var wysokosc_segmentu: float = 16.0
@export var margines_lewy: float = 48.0
@export var margines_dolny: float = 56.0
@export_range(0.05, 1.0, 0.01) var prog_srednia: float = 0.66
@export_range(0.05, 1.0, 0.01) var prog_niska: float = 0.33

@export_group("Kolory")
@export var kolor_wysoka: Color = Color(0.80, 0.82, 0.78)
@export var kolor_srednia: Color = Color(0.86, 0.62, 0.18)
@export var kolor_niska: Color = Color(0.85, 0.11, 0.08)
@export var kolor_tla: Color = Color(0.05, 0.04, 0.04, 0.72)

@export_group("Tempo")
@export var wygladzanie: float = 5.0
@export var czas_pojawienia: float = 0.35
@export_range(0.0, 1.0, 0.005) var prog_pojawienia: float = 0.995   # pokaż pasek poniżej tego ułamka

@export_group("Napisy")
@export var napis_paska: String = "POCZYTALNOŚĆ"
@export var rozmiar_nazwy: int = 17
@export var rozmiar_procentu: int = 25

# Poczytalnosc gracza. Typ luźny (Node), bo Poczytalnosc preloaduje ten skrypt -
# wpisanie tu klasy Poczytalnosc tworzyłoby cykliczne odwołanie przy wczytywaniu.
var poczytalnosc: Node

var _font: Font
var _root: Control
var _nazwa: Label
var _procent: Label
var _segmenty: Array[StyleBoxFlat] = []

var _baza: Vector2 = Vector2.ZERO
var _wysokosc: float = 0.0
var _wartosc: float = 1.0        # wygładzony ułamek 0..1
var _pokazane: float = 0.0       # przezroczystość 0..1
var _pelne: int = -1             # ile segmentów zapalonych (cache, żeby nie ruszać stylów co klatkę)
var _pasmo: int = -1             # ostatnio użyty kolor
var _procent_tekst: int = -1
var _czas: float = 0.0
var _jitter: float = 0.0


func _ready() -> void:
	layer = 3
	_font = _font_zastepczy()
	_zbuduj()
	_uklad()
	get_viewport().size_changed.connect(_uklad)


func _font_zastepczy() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(FONTY)
	sf.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	sf.hinting = TextServer.HINTING_NONE
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	return sf


func _etykieta(txt: String, rozmiar: int, kolor: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", rozmiar)
	l.add_theme_color_override("font_color", kolor)
	l.add_theme_color_override("font_outline_color", Color(0.02, 0.01, 0.01, 0.9))
	l.add_theme_constant_override("outline_size", maxi(int(float(rozmiar) / 5.0), 3))
	return l


# ---------- Budowa ----------

func _zbuduj() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_root.modulate.a = 0.0
	add_child(_root)

	_wysokosc = maxf(float(rozmiar_nazwy) + 8.0, float(rozmiar_procentu) + 6.0) \
			+ 6.0 + wysokosc_segmentu
	_root.size = Vector2(szerokosc, _wysokosc)

	var kolumna := VBoxContainer.new()
	kolumna.set_anchors_preset(Control.PRESET_FULL_RECT)
	kolumna.add_theme_constant_override("separation", 6)
	kolumna.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(kolumna)

	# --- wiersz: nazwa po lewej, procent po prawej ---
	var naglowek := HBoxContainer.new()
	naglowek.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kolumna.add_child(naglowek)

	_nazwa = _etykieta(napis_paska, rozmiar_nazwy, kolor_wysoka)
	_nazwa.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_nazwa.custom_minimum_size = Vector2(0.0, float(rozmiar_nazwy) + 8.0)
	_nazwa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	naglowek.add_child(_nazwa)

	_procent = _etykieta("100%", rozmiar_procentu, kolor_wysoka)
	_procent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_procent.custom_minimum_size = Vector2(0.0, float(rozmiar_procentu) + 6.0)
	naglowek.add_child(_procent)

	# --- segmenty ---
	var pasek := HBoxContainer.new()
	pasek.add_theme_constant_override("separation", 3)
	pasek.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kolumna.add_child(pasek)

	for i in maxi(segmentow, 1):
		var st := StyleBoxFlat.new()
		st.anti_aliasing = false
		st.bg_color = kolor_tla
		st.set_border_width_all(1)
		st.border_color = Color(1.0, 1.0, 1.0, 0.12)

		var seg := Panel.new()
		seg.custom_minimum_size = Vector2(0.0, wysokosc_segmentu)
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seg.add_theme_stylebox_override("panel", st)
		pasek.add_child(seg)
		_segmenty.append(st)


func _uklad() -> void:
	if _root == null:
		return
	var ekran := get_viewport().get_visible_rect().size
	_baza = Vector2(margines_lewy, ekran.y - margines_dolny - _wysokosc)
	_root.position = _baza


# ---------- Pętla ----------

func _process(delta: float) -> void:
	_czas += delta
	var p := poczytalnosc
	if p == null or not is_instance_valid(p):
		return

	var aktywna: bool = bool(p.get("wlaczona")) and not _gracz_martwy(p)
	var surowa := clampf(float(p.call("procent")) / 100.0, 0.0, 1.0)
	var procent := surowa if aktywna else 1.0

	# W świetle poczytalność od razu wraca nad zero, więc pasek dyszy w zerze tylko w ciemności.
	var dyszy := aktywna and surowa <= 0.0
	_wartosc = lerpf(_wartosc, procent, 1.0 - exp(-wygladzanie * delta))
	if dyszy:
		_wartosc = 0.0   # zero pokazujemy od razu, bez doganiania wygładzenia
	var widoczny: bool = _wartosc < prog_pojawienia
	_pokazane = move_toward(_pokazane, 1.0 if widoczny else 0.0,
			delta / maxf(czas_pojawienia, 0.01))

	# przy zerze pasek dyszy
	_root.modulate.a = _pokazane * (0.55 + 0.45 * sin(_czas * 6.0)) if dyszy else _pokazane

	if _pokazane <= 0.001:
		return
	_odswiez_pasek()
	_odswiez_napis()
	_drganie(delta)


func _gracz_martwy(p: Node) -> bool:
	var g = p.get("gracz")
	if g == null or not is_instance_valid(g):
		return false
	return g.has_method("is_dead") and bool(g.call("is_dead"))


func _kolor(w: float) -> Color:
	if w <= prog_niska:
		return kolor_niska
	if w <= prog_srednia:
		return kolor_srednia
	return kolor_wysoka


func _pasmo_dla(w: float) -> int:
	if w <= prog_niska:
		return 2
	if w <= prog_srednia:
		return 1
	return 0


# Segmenty ruszamy tylko wtedy, gdy zmieni się ich liczba albo kolor - nie co klatkę.
func _odswiez_pasek() -> void:
	var pelne := int(round(_wartosc * float(_segmenty.size())))
	var pasmo := _pasmo_dla(_wartosc)
	if pelne == _pelne and pasmo == _pasmo:
		return
	_pelne = pelne
	_pasmo = pasmo

	var zapalony := _kolor(_wartosc)
	var pusty := kolor_tla
	for i in _segmenty.size():
		var st := _segmenty[i]
		st.bg_color = zapalony if i < pelne else pusty
		st.border_color = Color(1.0, 1.0, 1.0, 0.12) if i >= pelne \
				else Color(zapalony.r, zapalony.g, zapalony.b, 0.45)


func _odswiez_napis() -> void:
	var proc := int(round(_wartosc * 100.0))
	if proc == _procent_tekst:
		return
	_procent_tekst = proc
	_procent.text = "%d%%" % proc
	var k := _kolor(_wartosc)
	_procent.add_theme_color_override("font_color", k)
	_procent.add_theme_color_override("font_outline_color", Color(k.r * 0.2, 0.02, 0.02, 0.9))
	_nazwa.add_theme_color_override("font_color", k.lerp(kolor_wysoka, 0.35))


# Im niższa poczytalność, tym mocniejsze drganie całego paska (skok co kilka klatek).
func _drganie(delta: float) -> void:
	var niska := 1.0 - clampf(_wartosc / maxf(prog_srednia, 0.01), 0.0, 1.0)
	if niska <= 0.0:
		if _root.position != _baza:
			_root.position = _baza
		return
	_jitter -= delta
	if _jitter > 0.0:
		return
	_jitter = randf_range(0.05, lerpf(0.55, 0.09, niska))
	var s := lerpf(0.0, 5.0, niska)
	_root.position = _baza + Vector2(
			roundf(randf_range(-s, s)),
			roundf(randf_range(-s * 0.5, s * 0.5)))
