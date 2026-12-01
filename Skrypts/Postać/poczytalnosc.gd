class_name Poczytalnosc
extends Node
# Poczytalność gracza: jeden wskaźnik, który spina oczy, stwora, glitch, migotanie lamp i szepty.
#
# USTAWIENIE: w scenie gracza dodaj zwykły Node o nazwie "Poczytalnosc" jako DZIECKO Gracza
# i przypisz ten skrypt. Nie trzeba zmieniać żadnego innego pliku.
#
# Spada: w ciemności, gdy widać oczy, gdy w pobliżu jest wróg (grupa "wrog", patrz lowca.gd).
# Rośnie: gdy stoisz w świetle lampy (bez ściany między lampą a Tobą). Latarka (naładowana) = bez zmian.
# Im niższa poczytalność, tym: częstsze oczy / stwór / glitche / migotanie lamp, szepty,
# szybsze bicie serca, zniekształcony obraz. Przy 0 gracz powoli traci życie.
#
# Skutki skalują pola innych skryptów od ich wartości bazowej. Jeśli ktoś zmieni takie pole
# z zewnątrz (np. debug menu), nowa wartość zostaje bazą.
#
# API dla innych skryptów:
#   poczytalnosc.zmniejsz(10.0)   poczytalnosc.zwieksz(20.0)   poczytalnosc.ustaw(50.0)
#   poczytalnosc.szok(8.0)        # spadek + krótki glitch (np. jumpscare)
#   poczytalnosc.poziom_strachu() # 0.0 (spokój) ... 1.0 (obłęd)
# Debug (tylko build debug): F7 = -10, F8 = +10

signal zmieniono(aktualna: float, maksimum: float)
signal wyczerpana

const AudioLoop := preload("res://Skrypts/MENU/audio_loop.gd")
const EkranPoczytalnosciScript := preload("res://Skrypts/Postać/poczytalnosc_ekran.gd")

const SHADER_NAKLADKI := """
shader_type canvas_item;

uniform sampler2D ekran : hint_screen_texture, repeat_disable, filter_linear;
uniform float sila : hint_range(0.0, 1.0) = 0.0;
uniform float puls : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - 0.5;
	float d = length(dir);

	float fala = smoothstep(0.5, 1.0, sila);
	uv += vec2(sin(uv.y * 18.0 + TIME * 2.0), cos(uv.x * 14.0 + TIME * 1.7)) * 0.0035 * fala;

	float ab = sila * 0.006 * (0.4 + d);
	vec3 col;
	col.r = texture(ekran, uv + dir * ab).r;
	col.g = texture(ekran, uv).g;
	col.b = texture(ekran, uv - dir * ab).b;

	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(lum), sila * 0.5);
	col = mix(col, col * vec3(0.85, 1.0, 0.9), sila * 0.5);

	float v = smoothstep(0.3, 0.85, d);
	col *= 1.0 - v * sila * (0.5 + 0.3 * puls);

	COLOR = vec4(col, 1.0);
}
"""

@export var wlaczona: bool = true
@export var maksimum: float = 100.0
@export_range(0.0, 100.0, 1.0) var start_procent: float = 100.0

@export_group("Zmiany na sekundę")
@export var spadek_w_ciemnosci: float = 0.45
@export var spadek_przy_oczach: float = 0.6
@export var spadek_przy_wrogu: float = 4.0          # mnożone przez zagrożenie 0..1 z lowca.gd
@export var regeneracja_w_swietle: float = 1.2
@export var min_energia_lampy: float = 0.2          # słabsza lampa (np. w trakcie migotania) nie liczy się jako światło
@export_range(0.1, 1.0, 0.05) var zasieg_lampy_mnoznik: float = 0.7
@export var lampa_wymaga_widocznosci: bool = true   # true = ściana między lampą a graczem blokuje regenerację
@export_flags_3d_physics var maska_scian: int = 1
@export var obrazenia_przy_zerze: float = 1.0       # HP na sekundę, gdy poczytalność = 0 (0 = wyłączone)

@export_group("Ekran")
@export var ekran_wlaczony: bool = true              # pasek poczytalności w lewym dolnym rogu

@export_group("Skutki")
@export var skutki_wlaczone: bool = true            # false = poczytalność liczy się, ale nic nie wpływa na grę
@export var oczy_mnoznik_przerwy: float = 0.15      # przerwa między oczami przy obłędzie (ułamek bazowej)
@export var stwor_mnoznik_szansy: float = 5.0
@export var lampy_mnoznik_przerwy: float = 0.25
@export var glitche_na_minute_max: float = 3.0
@export var latarka_zuzycie_max: float = 1.5        # mnożnik zużycia baterii przy obłędzie
@export var nakladka_wlaczona: bool = true

@export_group("Dźwięk")
@export var szepty: Array[AudioStream] = []
@export var szept_przerwa_max: float = 25.0
@export var szept_przerwa_min: float = 6.0
@export var szept_glosnosc_min_db: float = -20.0
@export var szept_glosnosc_max_db: float = -4.0
@export var dzwiek_serca: AudioStream
@export var serce_glosnosc_db: float = -8.0

var gracz: Gracz
var wartosc: float = 100.0
var zmiana_na_s: float = 0.0        # ostatnio policzona zmiana na sekundę (do podglądu w debugu)

var _t: float = 0.0                 # niepoczytalność 0..1
var _w_swietle: bool = false
var _lampy: Array[Light3D] = []
var _migoty: Array[MigotanieSwiatla] = []
var _stwor: CzarnyStwor
var _glitch_node: GlitchKamery
var _bazy: Dictionary = {}

var _t_lampy: float = 0.0
var _t_cele: float = 0.0
var _t_efekty: float = 0.0
var _t_dmg: float = 0.0
var _szept_t: float = 15.0
var _czas: float = 0.0
var _zero_wyslane: bool = false
var _skutki_byly: bool = false

var _ekran: EkranPoczytalnosci
var _warstwa: CanvasLayer
var _kopia: BackBufferCopy
var _rect: ColorRect
var _mat: ShaderMaterial
var _szept: AudioStreamPlayer3D
var _serce: AudioStreamPlayer


func _ready() -> void:
	add_to_group("poczytalnosc")
	gracz = get_parent() as Gracz
	if gracz == null:
		push_warning("Poczytalnosc: węzeł musi być dzieckiem Gracza")
		set_process(false)
		return
	wartosc = maksimum * clampf(start_procent, 0.0, 100.0) / 100.0
	_t = 1.0 - wartosc / maxf(maksimum, 0.001)
	_zbuduj_nakladke()
	_zbuduj_ekran()
	_zbuduj_audio()
	_odswiez_cele.call_deferred()


# ---------- API ----------

func zmniejsz(ile: float) -> void:
	ustaw(wartosc - ile)


func zwieksz(ile: float) -> void:
	ustaw(wartosc + ile)


func ustaw(nowa: float) -> void:
	wartosc = clampf(nowa, 0.0, maksimum)
	_t = 1.0 - wartosc / maxf(maksimum, 0.001)
	zmieniono.emit(wartosc, maksimum)
	if wartosc <= 0.0 and not _zero_wyslane:
		_zero_wyslane = true
		wyczerpana.emit()
	elif wartosc > 0.0:
		_zero_wyslane = false


func szok(ile: float, z_glitchem: bool = true) -> void:
	zmniejsz(ile)
	if z_glitchem:
		var g := _pobierz_glitch()
		if g != null:
			g.trigger(0.25, 0.8)


func poziom_strachu() -> float:
	return _t


func procent() -> float:
	return wartosc / maxf(maksimum, 0.001) * 100.0


# ---------- Wejście (debug) ----------

func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F7:
			zmniejsz(10.0)
			print("[poczytalnosc] %.0f" % wartosc)
		elif event.physical_keycode == KEY_F8:
			zwieksz(10.0)
			print("[poczytalnosc] %.0f" % wartosc)


# ---------- Pętla ----------

func _process(delta: float) -> void:
	if not wlaczona or gracz == null or not is_instance_valid(gracz) or gracz.is_dead():
		zmiana_na_s = 0.0
		_ustaw_nakladke(0.0)
		return
	_czas += delta

	_t_lampy -= delta
	if _t_lampy <= 0.0:
		_t_lampy = 0.25
		_w_swietle = _czy_w_swietle()

	_t_cele -= delta
	if _t_cele <= 0.0:
		_t_cele = 4.0
		_odswiez_cele()

	zmiana_na_s = _zmiana_na_sekunde()
	ustaw(wartosc + zmiana_na_s * delta)

	if skutki_wlaczone:
		_skutki_byly = true
		_t_efekty -= delta
		if _t_efekty <= 0.0:
			_t_efekty = 0.5
			_zastosuj_efekty()
		_glitch_losowy(delta)
		_szept_tick(delta)
		_serce_tick()
		_ustaw_nakladke(_t)
	else:
		if _skutki_byly:
			_skutki_byly = false
			_przywroc_bazy()
			if _serce != null and _serce.playing:
				_serce.stop()
		_ustaw_nakladke(0.0)

	if obrazenia_przy_zerze > 0.0 and wartosc <= 0.0:
		_t_dmg += delta
		if _t_dmg >= 3.0:
			_t_dmg = 0.0
			gracz.take_damage(obrazenia_przy_zerze * 3.0)
	else:
		_t_dmg = 0.0


func _zmiana_na_sekunde() -> float:
	var zagrozenie := _zagrozenie()
	var zmiana := 0.0
	var latarka := gracz.flashlight
	if _w_swietle:
		zmiana = regeneracja_w_swietle
	elif latarka != null and latarka.is_on:
		var procent_baterii := latarka.battery / maxf(latarka.max_battery, 0.001) * 100.0
		zmiana = 0.0 if procent_baterii >= latarka.flicker_below else -spadek_w_ciemnosci * 0.5
	else:
		zmiana = -spadek_w_ciemnosci

	if zmiana > 0.0 and zagrozenie > 0.2:
		zmiana = 0.0
	zmiana -= float(_oczy_aktywne()) * spadek_przy_oczach
	zmiana -= zagrozenie * spadek_przy_wrogu
	return zmiana


func _zagrozenie() -> float:
	var maks := 0.0
	for w in get_tree().get_nodes_in_group("wrog"):
		if w.has_method("zagrozenie"):
			maks = maxf(maks, float(w.call("zagrozenie")))
	return maks


func _oczy_aktywne() -> int:
	var oczy = gracz.oczy
	if oczy == null or not is_instance_valid(oczy):
		return 0
	var sloty = oczy.get("_sloty")
	if not (sloty is Array):
		return 0
	var ile := 0
	for s in sloty:
		if s is Dictionary and s.get("aktywny", false) and not s.get("zanika", false):
			ile += 1
	return mini(ile, 1)


func _czy_w_swietle() -> bool:
	var poz := gracz.global_position + Vector3.UP * 1.0
	for l in _lampy:
		if not is_instance_valid(l) or not l.is_visible_in_tree() or l.light_energy < min_energia_lampy:
			continue
		var zasieg := 0.0
		if l is OmniLight3D:
			zasieg = (l as OmniLight3D).omni_range
		elif l is SpotLight3D:
			zasieg = (l as SpotLight3D).spot_range
		else:
			continue
		if l.global_position.distance_to(poz) > zasieg * zasieg_lampy_mnoznik:
			continue
		if lampa_wymaga_widocznosci and not _bez_przeszkod(l.global_position, poz):
			continue
		return true
	return false


# Czy między lampą a graczem nie ma ściany (start 0,4 m od lampy, żeby nie trafić w jej oprawę)
func _bez_przeszkod(od: Vector3, cel: Vector3) -> bool:
	var kier := cel - od
	var d := kier.length()
	if d < 0.8:
		return true
	var start := od + kier / d * 0.4
	var q := PhysicsRayQueryParameters3D.create(start, cel, maska_scian, [gracz.get_rid()])
	return gracz.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# ---------- Cele efektów ----------

func _korzen() -> Node:
	var s := get_tree().current_scene
	return s if s != null else get_tree().root


func _odswiez_cele() -> void:
	if gracz == null:
		return
	var korzen := _korzen()

	_lampy.clear()
	_migoty.clear()
	for n in korzen.find_children("*", "Light3D", true, false):
		var l := n as Light3D
		if l == null or l is Flashlight or l is DirectionalLight3D or gracz.is_ancestor_of(l):
			continue
		_lampy.append(l)
		if l is MigotanieSwiatla:
			_migoty.append(l as MigotanieSwiatla)

	if not is_instance_valid(_stwor):
		_stwor = null
		for n in gracz.get_children():
			if n is CzarnyStwor:
				_stwor = n as CzarnyStwor
				break

	if not is_instance_valid(_glitch_node):
		_glitch_node = null
		for n in korzen.find_children("*", "CanvasLayer", true, false):
			if n is GlitchKamery:
				_glitch_node = n as GlitchKamery
				break


func _pobierz_glitch() -> GlitchKamery:
	if is_instance_valid(_glitch_node):
		return _glitch_node
	var korzen := _korzen()
	if korzen == null:
		return null
	_glitch_node = GlitchKamery.new()
	korzen.add_child(_glitch_node)
	return _glitch_node


# Ustawia pole = baza * mnoznik. Bazą jest wartość sprzed skalowania; jeśli ktoś zmienił pole
# z zewnątrz (inna niż ostatnio zapisana przez nas), ta nowa wartość zostaje nową bazą.
func _skaluj(obj: Object, pole: StringName, mnoznik: float, dolny: float = -INF, gorny: float = INF) -> void:
	var id := obj.get_instance_id()
	if not _bazy.has(id):
		_bazy[id] = {}
	var d: Dictionary = _bazy[id]
	var teraz := float(obj.get(pole))
	var wpis: Dictionary = d.get(pole, {})
	if wpis.is_empty() or not is_equal_approx(teraz, float(wpis["zapis"])):
		wpis = {"baza": teraz, "zapis": teraz}
	obj.set(pole, clampf(float(wpis["baza"]) * mnoznik, dolny, gorny))
	wpis["zapis"] = float(obj.get(pole))
	d[pole] = wpis


# Przywraca bazowe wartości (przy wyłączeniu skutków), o ile nikt ich w międzyczasie nie zmienił
func _przywroc_bazy() -> void:
	for id in _bazy:
		var obj := instance_from_id(id)
		if obj == null:
			continue
		var d: Dictionary = _bazy[id]
		for pole in d:
			var wpis: Dictionary = d[pole]
			if is_equal_approx(float(obj.get(pole)), float(wpis["zapis"])):
				obj.set(pole, wpis["baza"])
				wpis["zapis"] = float(wpis["baza"])


func _zastosuj_efekty() -> void:
	var t := _t

	var oczy = gracz.oczy
	if oczy != null and is_instance_valid(oczy):
		var m := lerpf(1.0, oczy_mnoznik_przerwy, t)
		_skaluj(oczy, &"min_przerwa", m)
		_skaluj(oczy, &"max_przerwa", m)

	if is_instance_valid(_stwor):
		_skaluj(_stwor, &"szansa", lerpf(1.0, stwor_mnoznik_szansy, t), 0.0, 1.0)

	var k := lerpf(1.0, lampy_mnoznik_przerwy, t)
	for m2 in _migoty:
		if not is_instance_valid(m2):
			continue
		_skaluj(m2, &"spokoj_min", k)
		_skaluj(m2, &"spokoj_max", k)
		_skaluj(m2, &"szansa_ciemnosci", lerpf(1.0, 2.0, t), 0.0, 1.0)

	var latarka := gracz.flashlight
	if latarka != null:
		_skaluj(latarka, &"drain_per_second", lerpf(1.0, latarka_zuzycie_max, t))


func _glitch_losowy(delta: float) -> void:
	if _t < 0.3:
		return
	var szansa_na_s := _t * _t * glitche_na_minute_max / 60.0
	if randf() < szansa_na_s * delta:
		var g := _pobierz_glitch()
		if g != null:
			g.trigger(randf_range(0.1, 0.3), randf_range(0.4, 0.9))


# ---------- Ekran ----------

func _zbuduj_ekran() -> void:
	if not ekran_wlaczony:
		return
	_ekran = EkranPoczytalnosciScript.new()
	_ekran.name = "EkranPoczytalnosci"
	_ekran.poczytalnosc = self
	add_child(_ekran)


# ---------- Nakładka ----------

func _zbuduj_nakladke() -> void:
	if not nakladka_wlaczona:
		return
	_warstwa = CanvasLayer.new()
	_warstwa.layer = 1
	add_child(_warstwa)

	var shader := Shader.new()
	shader.code = SHADER_NAKLADKI
	_mat = ShaderMaterial.new()
	_mat.shader = shader

	_kopia = BackBufferCopy.new()
	_kopia.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_kopia.visible = false
	_warstwa.add_child(_kopia)

	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	_rect.visible = false
	_warstwa.add_child(_rect)


func _ustaw_nakladke(sila: float) -> void:
	if _rect == null:
		return
	var aktywna := sila > 0.03
	_rect.visible = aktywna
	_kopia.visible = aktywna
	if not aktywna:
		return
	var puls := 0.5 + 0.5 * sin(_czas * lerpf(1.5, 5.0, sila) * PI)
	_mat.set_shader_parameter("sila", sila)
	_mat.set_shader_parameter("puls", puls)


# ---------- Dźwięk ----------

func _zbuduj_audio() -> void:
	_szept = AudioStreamPlayer3D.new()
	_szept.top_level = true
	_szept.unit_size = 4.0
	add_child(_szept)

	_serce = AudioStreamPlayer.new()
	_serce.volume_db = -60.0
	add_child(_serce)
	if dzwiek_serca != null and not AudioLoop.zapetl(dzwiek_serca):
		_serce.finished.connect(_serce.play)


func _szept_tick(delta: float) -> void:
	if szepty.is_empty() or _t < 0.3:
		return
	_szept_t -= delta
	if _szept_t > 0.0 or _szept.playing:
		return
	var k := clampf((_t - 0.3) / 0.7, 0.0, 1.0)
	_szept_t = randf_range(0.7, 1.3) * lerpf(szept_przerwa_max, szept_przerwa_min, k)
	var kier := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
	_szept.global_position = gracz.global_position + kier * randf_range(1.5, 3.5) + Vector3.UP * 1.4
	_szept.stream = szepty.pick_random()
	_szept.volume_db = lerpf(szept_glosnosc_min_db, szept_glosnosc_max_db, _t)
	_szept.pitch_scale = randf_range(0.85, 1.05)
	_szept.play()


func _serce_tick() -> void:
	if dzwiek_serca == null:
		return
	# serce zmęczenia (gracz) ma pierwszeństwo: dwa bicia naraz się nakładały
	var serce_gracza := gracz.heart_player
	if serce_gracza != null and serce_gracza.playing:
		if _serce.playing:
			_serce.stop()
		return
	var k := clampf((_t - 0.5) / 0.5, 0.0, 1.0)
	if k > 0.01:
		if not _serce.playing:
			_serce.stream = dzwiek_serca
			_serce.play()
		_serce.volume_db = lerpf(-40.0, serce_glosnosc_db, k)
		_serce.pitch_scale = lerpf(0.9, 1.3, k)
	elif _serce.playing:
		_serce.stop()
