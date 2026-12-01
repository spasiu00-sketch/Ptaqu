class_name DebugTrasy
extends Node3D
# Podgląd trasy Łowcy: rysuje punkty, połączenia, ścieżkę nawigacji i kierunki.
# Sterowany z debug menu (F1 -> karta "Trasa"). Tekst diagnozy jest w 'info_tekst'.
# Węzeł tworzy debug menu automatycznie; można też dodać ręcznie (Node3D + ten skrypt).
#
# KOLORY:
#  zielony krzyżyk   = punkt trasy leży na siatce nawigacji (OK)
#  czerwony krzyżyk  = punkt jest daleko od siatki (wróg tam nie dojdzie, pójdzie na wprost)
#  szara linia       = kolejność punktów trasy
#  żółta linia       = ścieżka z siatki nawigacji do aktualnego celu
#  cyjan             = prosta linia wróg -> cel
#  magenta           = w którą stronę wróg PATRZY (jego -Z)
#  biała             = w którą stronę wróg FAKTYCZNIE SIĘ PORUSZA
#  Jeśli magenta i biała różnią się o 180°, ustaw 'Model Obrot Y' = 180 w Lowca.

@export var wlaczony: bool = false
@export var log_co: float = 0.0                 # co ile s pisze diagnozę do konsoli (0 = wcale)
@export var prog_od_siatki: float = 1.0         # punkt dalej niż tyle m od siatki = czerwony

const COL_OK := Color(0.2, 1.0, 0.3)
const COL_ZLY := Color(1.0, 0.15, 0.1)
const COL_TRASA := Color(0.55, 0.55, 0.55)
const COL_SCIEZKA := Color(1.0, 0.9, 0.1)
const COL_PROSTA := Color(0.1, 0.9, 1.0)
const COL_PATRZY := Color(1.0, 0.2, 1.0)
const COL_RUCH := Color(1.0, 1.0, 1.0)

var info_tekst: String = ""

var _lowca: Lowca
var _mesh: ImmediateMesh
var _mi: MeshInstance3D
var _t_log: float = 0.0
var _t_szukania: float = 0.0


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY

	_mesh = ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	mat.render_priority = 100

	_mi = MeshInstance3D.new()
	_mi.mesh = _mesh
	_mi.material_override = mat
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi.extra_cull_margin = 16384.0
	_mi.visible = false
	add_child(_mi)


func _znajdz_lowce() -> void:
	_lowca = get_parent() as Lowca
	if _lowca == null:
		for w in get_tree().get_nodes_in_group("wrog"):
			if w is Lowca:
				_lowca = w as Lowca
				break


func _process(delta: float) -> void:
	if not wlaczony:
		if _mi.visible:
			_mi.visible = false
			_mesh.clear_surfaces()
		info_tekst = ""
		return
	_mi.visible = true

	if not is_instance_valid(_lowca):
		_lowca = null
		_t_szukania -= delta
		if _t_szukania <= 0.0:
			_t_szukania = 1.0
			_znajdz_lowce()
		_mesh.clear_surfaces()
		info_tekst = "nie znaleziono Lowca (grupa 'wrog')"
		return

	var info := PackedStringArray()
	var problemy := PackedStringArray()
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var poz := _lowca.global_position
	var stan_idx := int(_lowca.get("_stan"))
	var stan_nazwa: String = Lowca.Stan.keys()[stan_idx]
	var nav_ok := bool(_lowca.get("_nav_ok"))
	var agent := _lowca.get("_agent") as NavigationAgent3D
	var mapa: RID = agent.get_navigation_map() if agent != null else RID()

	# --- stan ogólny ---
	info.append("STAN: %s | aktywny: %s | widzi: %s | czujność %.2f" % [
		stan_nazwa, _lowca.aktywny, bool(_lowca.get("_widzi")), _lowca.czujnosc])
	if stan_idx == Lowca.Stan.USPIONY:
		info.append("  śpi, budzi się za %.0f s" % maxf(float(_lowca.get("_opoznienie")), 0.0))
	if not _lowca.visible:
		problemy.append("wróg niewidoczny (jeszcze śpi albo model ukryty)")

	# --- siatka nawigacji ---
	var regiony := 0
	if mapa.is_valid():
		regiony = NavigationServer3D.map_get_regions(mapa).size()
	info.append("SIATKA: %s | regionów: %d | iteracja mapy: %d" % [
		"OK" if nav_ok else "BRAK", regiony,
		NavigationServer3D.map_get_iteration_id(mapa) if mapa.is_valid() else 0])
	if not nav_ok:
		problemy.append("brak siatki nawigacji -> wróg idzie NA WPROST do celu (przez ściany). Wypiecz NavigationRegion3D")
	elif regiony == 0:
		problemy.append("mapa nawigacji nie ma żadnego regionu")

	# --- trasa ---
	var trasa := _lowca.trasa
	var cel: Vector3 = _lowca.get("_cel_patrolu")
	var ma_cel := bool(_lowca.get("_ma_cel_patrolu"))
	var idx := int(_lowca.get("_idx_trasy"))

	if trasa == null or not is_instance_valid(trasa):
		info.append("TRASA: nie przypisana (patrol losowy)")
		problemy.append("pole 'Trasa' w Lowca jest PUSTE (po zmianie sceny przypisz je ponownie)")
	else:
		var punkty := trasa.punkty()
		info.append("TRASA: %s | tryb %s | punktów: %d | obecny idx: %d" % [
			trasa.name, TrasaPatrolu.Tryb.keys()[trasa.tryb], punkty.size(), idx])
		if punkty.is_empty():
			problemy.append("TrasaPatrolu nie ma dzieci typu Marker3D")

		var poza := 0
		for i in punkty.size():
			var p := punkty[i].global_position
			var kolor := COL_OK
			if mapa.is_valid() and nav_ok:
				var najbl := NavigationServer3D.map_get_closest_point(mapa, p)
				var d := p.distance_to(najbl)
				if d > prog_od_siatki:
					kolor = COL_ZLY
					poza += 1
					problemy.append("punkt %d (%s) leży %.1f m od siatki" % [i, punkty[i].name, d])
			_krzyzyk(p, kolor, 0.4)
			if i == idx:
				_krzyzyk(p + Vector3.UP * 0.6, Color.WHITE, 0.25)
			if i + 1 < punkty.size():
				_linia(p + Vector3.UP * 0.1, punkty[i + 1].global_position + Vector3.UP * 0.1, COL_TRASA)
		if poza == 0 and not punkty.is_empty() and nav_ok:
			info.append("  wszystkie punkty leżą na siatce")

	# --- aktualny cel i ścieżka ---
	var cel_aktywny := ma_cel or stan_idx in [Lowca.Stan.SLEDZENIE, Lowca.Stan.POSCIG, Lowca.Stan.SZUKANIE]
	if stan_idx == Lowca.Stan.SLEDZENIE or stan_idx == Lowca.Stan.POSCIG:
		cel = _lowca.get("_ostatnia_poz")
	elif stan_idx == Lowca.Stan.SZUKANIE:
		cel = _lowca.get("_cel_szukania")

	if cel_aktywny:
		info.append("CEL: %.1f %.1f %.1f | dystans płaski %.1f m | postój %.1f s" % [
			cel.x, cel.y, cel.z,
			Vector2(cel.x - poz.x, cel.z - poz.z).length(), float(_lowca.get("_czeka"))])
		_linia(poz + Vector3.UP * 0.2, cel + Vector3.UP * 0.2, COL_PROSTA)
		_krzyzyk(cel, COL_PROSTA, 0.6)

		if nav_ok and mapa.is_valid():
			var sciezka := NavigationServer3D.map_get_path(mapa, poz, cel, true)
			if sciezka.size() < 2:
				problemy.append("BRAK ścieżki do celu (cel poza siatką albo odcięty drzwiami)")
			else:
				info.append("ŚCIEŻKA: %d węzłów" % sciezka.size())
				for i in sciezka.size() - 1:
					_linia(sciezka[i] + Vector3.UP * 0.15, sciezka[i + 1] + Vector3.UP * 0.15, COL_SCIEZKA)
	else:
		info.append("CEL: brak (stoi / czeka na punkcie)")

	# --- kierunki: patrzy vs idzie ---
	var przod := -_lowca.global_transform.basis.z
	przod.y = 0.0
	_linia(poz + Vector3.UP * 1.0, poz + Vector3.UP * 1.0 + przod.normalized() * 2.0, COL_PATRZY)

	var v := Vector3(_lowca.velocity.x, 0.0, _lowca.velocity.z)
	info.append("PRĘDKOŚĆ: %.2f m/s | zaklinowanie: %.1f / %.1f s" % [
		v.length(), float(_lowca.get("_t_postepu")), _lowca.czas_zaklinowania])
	if v.length() > 0.3:
		_linia(poz + Vector3.UP * 1.2, poz + Vector3.UP * 1.2 + v.normalized() * 2.0, COL_RUCH)
		var kat := rad_to_deg(przod.normalized().angle_to(v.normalized()))
		info.append("KĄT patrzy vs idzie: %.0f°" % kat)
		if kat > 120.0:
			problemy.append("wróg idzie TYŁEM do kierunku patrzenia -> ustaw 'Model Obrot Y' = 180")
		elif kat > 35.0 and stan_idx != Lowca.Stan.ATAK:
			problemy.append("wróg idzie w innym kierunku niż patrzy (kąt %.0f°)" % kat)

	_mesh.surface_end()

	# --- tekst ---
	if problemy.is_empty():
		info.append("PROBLEMY: brak")
	else:
		info.append("PROBLEMY:")
		for p in problemy:
			info.append("  ! " + p)
	info_tekst = "\n".join(info)

	if log_co > 0.0:
		_t_log -= delta
		if _t_log <= 0.0:
			_t_log = log_co
			print("[debug trasy] ", " | ".join(info))


# ---------- Rysowanie ----------

func _linia(a: Vector3, b: Vector3, kolor: Color) -> void:
	_mesh.surface_set_color(kolor)
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_color(kolor)
	_mesh.surface_add_vertex(b)


func _krzyzyk(p: Vector3, kolor: Color, r: float) -> void:
	_linia(p - Vector3(r, 0, 0), p + Vector3(r, 0, 0), kolor)
	_linia(p - Vector3(0, 0, r), p + Vector3(0, 0, r), kolor)
	_linia(p, p + Vector3(0, r * 2.0, 0), kolor)
