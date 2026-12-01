class_name Lowca
extends CharacterBody3D
# Wróg z AI: patroluje, słyszy hałas (sprint, kroki, trzaskanie drzwiami, rzucone przedmioty,
# lądowanie), widzi gracza (zasięg zależy od latarki i kucania), goni, szuka, atakuje
# i otwiera drzwi (InteraktywnyZawias).
# Latarka skierowana na wroga przez ~1,5 s ogłusza go na chwilę.
#
# USTAWIENIE:
#  1. Scena: CharacterBody3D (korzeń) z tym skryptem + CollisionShape3D (kapsuła) + Twój model jako dziecko.
#     Skrypt sam ustawia warstwę kolizji wroga na 2 (żeby nie odpalał triggerów jumpscare.gd).
#  2. W poziomie: NavigationRegion3D z wypieczoną siatką (drzwi wyłącz z wypiekania, inaczej zablokują ścieżkę).
#     Bez siatki wróg idzie "na wprost" i ślizga się po ścianach.
#  3. Patrol: najlepiej TrasaPatrolu (trasa_patrolu.gd) z Marker3D-dziećmi, przypisana w polu 'Trasa'.
#     Bez trasy: Marker3D w grupie "punkt_patrolu" albo pole 'Punkty Patrolu' (wtedy wybór losowy).
#  4. Ustaw wroga daleko od startu gracza; budzi się po 'Opoznienie Startu' sekundach.
#  5. W scenie gracza dodaj Node "HalasGracza" (halas_gracza.gd), żeby wróg słyszał lądowanie.
#
# API: wymus_poscig(), uspij(), obudz(), uslysz(pozycja, promien)
#  hałas z dowolnego miejsca: Halas.zrob(self, global_position, 12.0)
# Debug: F9 = wymuś pościg (tylko build debug)

enum Stan { USPIONY, PATROL, SLEDZENIE, POSCIG, SZUKANIE, ATAK, ODPOCZYNEK, OGLUSZONY }

const AudioLoop := preload("res://Skrypts/MENU/audio_loop.gd")

@export_group("Ogólne")
@export var aktywny: bool = true
@export var opoznienie_startu: float = 25.0
@export var trasa: TrasaPatrolu                          # trasa patrolu (puste = patrol losowy po punktach)
@export var punkty_patrolu: Array[Node3D] = []
@export var model: Node3D                               # puste = pierwszy Node3D-dziecko (nie kolizja)
@export var model_obrot_y: float = 0.0                  # 180, jeśli model patrzy tyłem do kierunku ruchu
@export_flags_3d_physics var maska_swiata: int = 1
@export_range(0.0, 1.0, 0.05) var sklonnosc_do_gracza: float = 0.3   # szansa, że patrol (bez trasy) wybierze punkt najbliżej gracza

@export_group("Ruch")
@export var predkosc_patrolu: float = 1.6
@export var predkosc_sledzenia: float = 2.4
@export var predkosc_poscigu: float = 4.6               # gracz: chód 4.0, sprint 7.0
@export var przyspieszenie: float = 14.0
@export var predkosc_obrotu: float = 6.0
@export var czas_zaklinowania: float = 4.0              # tyle s bez postępu w drodze = wybiera nowy cel (np. zablokowane drzwi)

@export_group("Wzrok")
@export var zasieg_wzroku: float = 10.0
@export var zasieg_z_latarka: float = 20.0
@export var mnoznik_kucania: float = 0.5
@export var kat_widzenia: float = 110.0
@export var wysokosc_oczu: float = 1.6
@export var czas_wykrycia: float = 0.6                  # tyle s w pełnym widoku, zanim zacznie gonić

@export_group("Słuch")
@export var zasieg_sprint: float = 16.0
@export var zasieg_chod: float = 8.0
@export var zasieg_kucanie: float = 2.5
@export_range(0.1, 1.0, 0.05) var tlumienie_scian: float = 0.6   # hałas za ścianą słychać w tym ułamku promienia

@export_group("Pościg i atak")
@export var czas_zgubienia: float = 6.0                 # tyle s bez widzenia = przechodzi do szukania
@export var czas_szukania: float = 12.0
@export var zasieg_ataku: float = 1.4
@export var opoznienie_ciosu: float = 0.45
@export var czas_ataku: float = 1.0
@export var obrazenia: float = 30.0
@export var odpoczynek_po_ataku: float = 3.5
@export var sanity_za_wykrycie: float = 8.0
@export var sanity_za_cios: float = 10.0

@export_group("Latarka")
@export var oslepianie_latarka: bool = true
@export var czas_do_oglusz: float = 1.5
@export var czas_ogluszenia: float = 3.0
@export var zasieg_oslepiania: float = 10.0
@export var kat_oslepiania: float = 22.0

@export_group("Teleport (gdy gracz uciekł daleko)")
@export var teleport_gdy_daleko: bool = true
@export var dystans_teleportu: float = 40.0
@export var czas_poza_kadrem: float = 15.0
@export var teleport_min: float = 18.0
@export var teleport_max: float = 35.0

@export_group("Animacje")
@export var anim_idle: StringName = &"idle"
@export var anim_chod: StringName = &"walk"
@export var anim_bieg: StringName = &"run"
@export var anim_atak: StringName = &"attack"
@export var anim_blend: float = 0.2

@export_group("Dźwięk")
@export var dzwiek_ambient: AudioStream
@export var dzwieki_kroki: Array[AudioStream] = []
@export var krok_dystans: float = 1.6
@export var dzwiek_wykrycia: AudioStream
@export var dzwiek_utraty: AudioStream
@export var dzwiek_ataku: AudioStream
@export var dzwiek_ogluszenia: AudioStream
@export var glosnosc_db: float = 0.0
@export var unit_size: float = 8.0
@export var max_dystans_dzwieku: float = 35.0

@export_group("Test")
@export var tryb_testowy: bool = true
@export var klawisz_testowy: Key = KEY_F9
@export var debug_stan: bool = false

var gracz: Gracz
var czujnosc: float = 0.0   # 0..1, po dojściu do 1 zaczyna się pościg

var _kamera: Camera3D
var _stan: Stan = Stan.USPIONY
var _t_stanu: float = 0.0
var _agent: NavigationAgent3D
var _nav_ok: bool = false
var _t_nav: float = 0.0
var _przelicz_t: float = 0.0
var _g: float = 9.8

var _widzi: bool = false
var _los: bool = false
var _dystans: float = 999.0
var _ostatnia_poz: Vector3 = Vector3.ZERO
var _bez_widzenia: float = 0.0
var _czeka: float = 0.0
var _cel_patrolu: Vector3 = Vector3.ZERO
var _ma_cel_patrolu: bool = false
var _czas_celu: float = 0.0
var _cel_szukania: Vector3 = Vector3.ZERO
var _zadano: bool = false
var _opoznienie: float = 0.0
var _szukaj_t: float = 0.0
var _slych_cd: float = 0.0
var _oslep: float = 0.0
var _odp_oslep: float = 0.0
var _czas_daleko: float = 0.0
var _dyst_kroku: float = 0.0

# trasa patrolu
var _idx_trasy: int = -1          # -1 = jeszcze nie wybrano (pierwszy cel = najbliższy punkt)
var _kier_trasy: int = 1
var _yaw_postoju: float = 0.0     # kierunek, w jakim wróg doszedł do punktu
var _kat_postoju: float = 0.0     # zakres rozglądania na tym punkcie (stopnie)
var _t_rozgl: float = 0.0

var _chce_isc: bool = false          # w tej klatce wróg próbuje dojść do celu
var _poz_postepu: Vector3 = Vector3.ZERO
var _t_postepu: float = 0.0

var _anim: AnimationPlayer
var _anim_teraz: StringName = &""
var _anim_cache: Dictionary = {}
var _sfx: AudioStreamPlayer3D
var _sfx_kroki: AudioStreamPlayer3D
var _amb: AudioStreamPlayer3D
var _san: Poczytalnosc


func _ready() -> void:
	add_to_group("wrog")
	_g = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	collision_layer = 0
	collision_mask = maska_swiata

	_agent = NavigationAgent3D.new()
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.9
	_agent.radius = 0.4
	add_child(_agent)

	_znajdz_model()
	_zbuduj_audio()
	visible = false
	_opoznienie = opoznienie_startu
	_znajdz_gracza.call_deferred()


func _znajdz_model() -> void:
	if model == null:
		for d in get_children():
			if d is Node3D and not (d is CollisionShape3D) and not (d is CollisionPolygon3D):
				model = d as Node3D
				break
	if model != null:
		model.rotation.y += deg_to_rad(model_obrot_y)
	var szukaj: Node = model if model != null else self
	var playery := szukaj.find_children("*", "AnimationPlayer", true, false)
	if not playery.is_empty():
		_anim = playery[0] as AnimationPlayer
	else:
		push_warning("Lowca: model nie ma AnimationPlayera, wróg będzie bez animacji")


func _znajdz_gracza() -> void:
	var korzen: Node = get_tree().current_scene
	if korzen == null:
		korzen = get_tree().root
	for n in korzen.find_children("*", "CharacterBody3D", true, false):
		if n is Gracz:
			gracz = n as Gracz
			break
	if gracz == null:
		return
	_kamera = gracz.camera
	add_collision_exception_with(gracz)
	_przelicz_nav()


# ---------- API ----------

func obudz() -> void:
	if _stan != Stan.USPIONY:
		return
	visible = true
	collision_layer = 2
	_ustaw_stan(Stan.PATROL)
	if _amb != null and not _amb.playing:
		_amb.play()


func uspij() -> void:
	_ustaw_stan(Stan.USPIONY)
	_opoznienie = INF   # bez tego _physics_process budzi wroga w następnej klatce
	visible = false
	collision_layer = 0
	velocity = Vector3.ZERO
	if _amb != null:
		_amb.stop()


func wymus_poscig() -> void:
	if gracz == null:
		return
	obudz()
	_ostatnia_poz = gracz.global_position
	_zacznij_poscig()


# Hałas w punkcie 'poz' o promieniu 'promien' (np. Halas.zrob). Ściany tłumią dźwięk.
func uslysz(poz: Vector3, promien: float) -> void:
	if _stan == Stan.USPIONY:
		return
	var d := global_position.distance_to(poz)
	if d > promien:
		return
	if d > promien * tlumienie_scian and not _dzwiek_dociera(poz):
		return
	_uslyszano(poz)


func _dzwiek_dociera(poz: Vector3) -> bool:
	if gracz == null:
		return true
	var cel := global_position + Vector3.UP * 1.2
	var od := poz + Vector3.UP
	var kier := cel - od
	var dl := kier.length()
	if dl < 1.0:
		return true
	od += kier / dl * 0.6   # start tuż za źródłem, żeby nie trafić w samo źródło (np. drzwi)
	var q := PhysicsRayQueryParameters3D.create(od, cel, maska_swiata, [get_rid(), gracz.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# 0..1: jak bardzo wróg zagraża graczowi (czyta to Poczytalnosc)
func zagrozenie() -> float:
	if _stan == Stan.USPIONY or gracz == null:
		return 0.0
	if _stan == Stan.POSCIG:
		return clampf(1.0 - _dystans / 30.0, 0.35, 1.0)
	if _widzi:
		return 0.5
	if _dystans < 8.0:
		return 0.15
	return 0.0


func _unhandled_input(event: InputEvent) -> void:
	if not tryb_testowy or not OS.is_debug_build():
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == klawisz_testowy:
		wymus_poscig()


# ---------- Pętla ----------

func _physics_process(delta: float) -> void:
	if gracz == null:
		_szukaj_t -= delta
		if _szukaj_t <= 0.0:
			_szukaj_t = 1.0
			_znajdz_gracza()
		return

	if _stan == Stan.USPIONY:
		if aktywny:
			_opoznienie -= delta
			if _opoznienie <= 0.0:
				obudz()
		return

	if not aktywny or gracz.is_dead():
		_stop(delta)
		_grawitacja(delta)
		move_and_slide()
		_animuj()
		return

	_t_nav -= delta
	if _t_nav <= 0.0:
		_t_nav = 2.0
		_przelicz_nav()

	_grawitacja(delta)
	_t_stanu += delta
	_zmysly(delta)
	_latarka_oslepia(delta)
	_sprawdz_sluch(delta)
	_aktualizuj_czujnosc(delta)

	_chce_isc = false
	match _stan:
		Stan.PATROL:
			_stan_patrol(delta)
		Stan.SLEDZENIE:
			_stan_sledzenie(delta)
		Stan.POSCIG:
			_stan_poscig(delta)
		Stan.SZUKANIE:
			_stan_szukanie(delta)
		Stan.ATAK:
			_stan_atak(delta)
		Stan.ODPOCZYNEK:
			_stan_odpoczynek(delta)
		Stan.OGLUSZONY:
			_stan_ogluszony(delta)

	if _stan == Stan.PATROL or _stan == Stan.SZUKANIE:
		_sprawdz_teleport(delta)

	move_and_slide()
	_po_ruchu(delta)
	_sprawdz_postep(delta)


func _grawitacja(delta: float) -> void:
	if is_on_floor():
		velocity.y = minf(velocity.y, 0.0)
	else:
		velocity.y -= _g * delta


# Wróg idzie do celu, ale stoi w miejscu (zablokowane drzwi, zaklinowanie): wybiera nowy cel.
func _sprawdz_postep(delta: float) -> void:
	if not _chce_isc:
		_t_postepu = 0.0
		_poz_postepu = global_position
		return
	if global_position.distance_to(_poz_postepu) > 0.6:
		_poz_postepu = global_position
		_t_postepu = 0.0
		return
	_t_postepu += delta
	if _t_postepu < maxf(czas_zaklinowania, 0.5):
		return
	_t_postepu = 0.0
	_poz_postepu = global_position
	if debug_stan:
		print("[lowca] zaklinowany w stanie ", Stan.keys()[_stan], ", wybiera nowy cel")
	match _stan:
		Stan.PATROL:
			_ma_cel_patrolu = false
			_czeka = 0.0
		Stan.SLEDZENIE, Stan.SZUKANIE:
			_ustaw_stan(Stan.PATROL)
		_:
			pass   # w pościgu zostaje: zgubienie gracza załatwia czas_zgubienia


# ---------- Stany ----------

func _ustaw_stan(s: Stan) -> void:
	if s == _stan:
		return
	_stan = s
	_t_stanu = 0.0
	_zadano = false
	_czeka = 0.0
	_bez_widzenia = 0.0
	_przelicz_t = 0.0
	_t_postepu = 0.0
	_anim_teraz = &""
	if s == Stan.SZUKANIE:
		_cel_szukania = _ostatnia_poz
	elif s == Stan.PATROL:
		_ma_cel_patrolu = false
		_idx_trasy = -1   # po pościgu / szukaniu wraca do najbliższego punktu trasy
	if debug_stan:
		print("[lowca] stan: ", Stan.keys()[s])


func _zacznij_poscig() -> void:
	if _stan == Stan.POSCIG or _stan == Stan.USPIONY:
		return
	_ustaw_stan(Stan.POSCIG)
	czujnosc = 1.0
	_graj_dzwiek(dzwiek_wykrycia)
	var p := _poczytalnosc()
	if p != null:
		p.szok(sanity_za_wykrycie, true)


func _stan_patrol(delta: float) -> void:
	if _czeka > 0.0:
		_czeka -= delta
		_stop(delta)
		_rozgladaj_na_punkcie(delta)
		return
	if not _ma_cel_patrolu:
		_cel_patrolu = _wybierz_cel_patrolu()
		_ma_cel_patrolu = true
		_czas_celu = 0.0
	_czas_celu += delta
	if _idz_do(_cel_patrolu, predkosc_patrolu, delta) or _czas_celu > 25.0:
		_zacznij_postoj()
		_ma_cel_patrolu = false


# Postój na punkcie: czas i zakres rozglądania z trasy (albo losowo, gdy trasy brak)
func _zacznij_postoj() -> void:
	_yaw_postoju = rotation.y
	_t_rozgl = 0.0
	if _trasa_ok() and _idx_trasy >= 0:
		_czeka = trasa.czas_postoju(_idx_trasy)
		_kat_postoju = trasa.kat_postoju(_idx_trasy)
	else:
		_czeka = randf_range(2.0, 5.0)
		_kat_postoju = 70.0


# Kołysanie wokół kierunku dojścia: stożek widzenia sam "skanuje" otoczenie
func _rozgladaj_na_punkcie(delta: float) -> void:
	_t_rozgl += delta
	rotation.y = _yaw_postoju + sin(_t_rozgl * 1.1) * deg_to_rad(_kat_postoju)


func _stan_sledzenie(delta: float) -> void:
	if _idz_do(_ostatnia_poz, predkosc_sledzenia, delta) or _t_stanu > 20.0:
		_ustaw_stan(Stan.SZUKANIE)


func _stan_poscig(delta: float) -> void:
	if _widzi:
		_bez_widzenia = 0.0
		_ostatnia_poz = gracz.global_position
	else:
		_bez_widzenia += delta

	if _los and _dystans_plaski() <= zasieg_ataku:
		_ustaw_stan(Stan.ATAK)
	elif _bez_widzenia >= czas_zgubienia:
		_graj_dzwiek(dzwiek_utraty)
		czujnosc = 0.3
		_ustaw_stan(Stan.SZUKANIE)
	else:
		_idz_do(_ostatnia_poz, _predkosc_poscigu(), delta)


func _stan_szukanie(delta: float) -> void:
	if _czeka > 0.0:
		_czeka -= delta
		_stop(delta)
		_rozgladaj(delta)
	elif _idz_do(_cel_szukania, predkosc_sledzenia, delta):
		_czeka = randf_range(1.0, 2.2)
		_cel_szukania = _punkt_na_siatce(
				_ostatnia_poz + Vector3(randf_range(-5.0, 5.0), 0.0, randf_range(-5.0, 5.0)))
	if _t_stanu >= czas_szukania + 4.0:
		_ustaw_stan(Stan.PATROL)


func _stan_atak(delta: float) -> void:
	_stop(delta)
	_obroc_do(gracz.global_position, delta)
	if not _zadano and _t_stanu >= opoznienie_ciosu:
		_zadano = true
		_zadaj_cios()
	if _t_stanu >= czas_ataku:
		_ustaw_stan(Stan.ODPOCZYNEK)


func _stan_odpoczynek(delta: float) -> void:
	_stop(delta)
	if _t_stanu >= odpoczynek_po_ataku:
		_ostatnia_poz = gracz.global_position
		_ustaw_stan(Stan.POSCIG if _widzi else Stan.SZUKANIE)


func _stan_ogluszony(delta: float) -> void:
	_stop(delta)
	if _t_stanu >= czas_ogluszenia:
		_ostatnia_poz = gracz.global_position
		_ustaw_stan(Stan.POSCIG if _widzi else Stan.SZUKANIE)


func _zadaj_cios() -> void:
	_graj_dzwiek(dzwiek_ataku)
	if _dystans_plaski() > zasieg_ataku * 1.5:
		return   # gracz zdążył odskoczyć
	gracz.take_damage(obrazenia)
	var p := _poczytalnosc()
	if p != null:
		p.zmniejsz(sanity_za_cios)
	# tween na graczu (nie na wrogu): jeśli wróg zniknie w trakcie, wstrząs i tak się wyzeruje
	var tw := gracz.create_tween()
	for i in 5:
		var losowy := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 0.12
		tw.tween_property(gracz, "shake_offset", losowy, 0.04)
	tw.tween_property(gracz, "shake_offset", Vector2.ZERO, 0.06)


func _oglusz() -> void:
	_oslep = 0.0
	_odp_oslep = czas_ogluszenia + 3.0
	_ustaw_stan(Stan.OGLUSZONY)
	_graj_dzwiek(dzwiek_ogluszenia)


# ---------- Zmysły ----------

func _promien_wolny(od: Vector3, do: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(od, do, maska_swiata, [get_rid(), gracz.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _zmysly(_delta: float) -> void:
	_dystans = global_position.distance_to(gracz.global_position)
	var oczy_poz := global_position + Vector3.UP * wysokosc_oczu
	var glowa := _kamera.global_position
	_los = false
	if _dystans < 45.0:
		_los = _promien_wolny(oczy_poz, glowa) \
				or _promien_wolny(oczy_poz, (glowa + gracz.global_position) * 0.5)
	_widzi = _los and _dystans <= _zasieg_wzroku() and _w_stozku(glowa)


func _zasieg_wzroku() -> float:
	var z := zasieg_wzroku
	var l := gracz.flashlight
	if l != null and l.is_on:
		z = zasieg_z_latarka
	if gracz.get("_crouching"):
		z *= mnoznik_kucania
	if _stan == Stan.POSCIG:
		z *= 1.5
	return z * lerpf(1.0, 1.5, _strach())


func _w_stozku(cel: Vector3) -> bool:
	var kier := cel - global_position
	kier.y = 0.0
	if kier.length() < 2.0:
		return true
	var przod := -global_transform.basis.z
	przod.y = 0.0
	return przod.normalized().angle_to(kier.normalized()) <= deg_to_rad(kat_widzenia * 0.5)


func _aktualizuj_czujnosc(delta: float) -> void:
	if _widzi:
		var bliskosc := 1.0 - clampf(_dystans / maxf(_zasieg_wzroku(), 0.1), 0.0, 1.0)
		czujnosc += delta / maxf(czas_wykrycia, 0.05) * lerpf(0.4, 1.6, bliskosc)
		if _stan == Stan.POSCIG:
			czujnosc = 1.0
	else:
		czujnosc = move_toward(czujnosc, 0.0, delta * 0.4)
	czujnosc = clampf(czujnosc, 0.0, 1.0)

	if _stan == Stan.PATROL or _stan == Stan.SLEDZENIE or _stan == Stan.SZUKANIE:
		if czujnosc >= 1.0:
			_ostatnia_poz = gracz.global_position
			_zacznij_poscig()
		elif _widzi and czujnosc > 0.25 and _stan == Stan.PATROL:
			_ostatnia_poz = gracz.global_position
			_ustaw_stan(Stan.SLEDZENIE)


func _promien_halasu() -> float:
	# noclip w debug menu zatrzymuje fizykę gracza: bez tego _h_speed zamarza i wróg słyszy go wiecznie
	if not gracz.is_physics_processing():
		return 0.0
	if float(gracz.get("_h_speed")) < 0.5:
		return 0.0
	if gracz.get("_sprinting"):
		return zasieg_sprint
	if gracz.get("_crouching"):
		return zasieg_kucanie
	return zasieg_chod


func _sprawdz_sluch(delta: float) -> void:
	_slych_cd -= delta
	if _slych_cd > 0.0:
		return
	var promien := _promien_halasu() * lerpf(1.0, 1.4, _strach())
	if promien <= 0.0 or _dystans > promien:
		return
	if not _los and _dystans > promien * 0.6:
		return   # ściany tłumią dźwięk
	_slych_cd = 0.4
	_uslyszano(gracz.global_position)


func _uslyszano(poz: Vector3) -> void:
	if _stan == Stan.ATAK or _stan == Stan.ODPOCZYNEK or _stan == Stan.OGLUSZONY or _stan == Stan.USPIONY:
		return
	if _stan == Stan.POSCIG:
		_ostatnia_poz = poz
		return
	_ostatnia_poz = poz + Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5))
	_ustaw_stan(Stan.SLEDZENIE)
	_t_stanu = 0.0


func _latarka_oslepia(delta: float) -> void:
	_odp_oslep = maxf(_odp_oslep - delta, 0.0)
	var l := gracz.flashlight
	var trafia := false
	if oslepianie_latarka and _odp_oslep <= 0.0 and _stan != Stan.OGLUSZONY and l != null and l.is_on:
		var cel := global_position + Vector3.UP * 1.0
		var od := _kamera.global_position
		var do_wroga := cel - od
		if do_wroga.length() <= zasieg_oslepiania:
			var kat := rad_to_deg((-_kamera.global_transform.basis.z).angle_to(do_wroga))
			trafia = kat <= kat_oslepiania and _promien_wolny(od, cel)
	if trafia:
		_oslep += delta
		if _oslep >= czas_do_oglusz:
			_oglusz()
	else:
		_oslep = maxf(_oslep - delta * 0.7, 0.0)


# ---------- Ruch ----------

func _przelicz_nav() -> void:
	if _agent == null:
		return
	var mapa := _agent.get_navigation_map()
	# Sam region jeszcze nic nie znaczy: region z niewypieczoną siatką ma zerowy zasięg
	# i agent nie znajdzie żadnej ścieżki (patrz _regiony_maja_siatke).
	_nav_ok = mapa.is_valid() \
			and NavigationServer3D.map_get_iteration_id(mapa) > 0 \
			and _regiony_maja_siatke(mapa)


# Czy jakikolwiek region mapy ma realną siatkę do chodzenia (a nie tylko węzeł w scenie).
# Bez tego wróg "myśli", że nawigacja działa, i idzie na wprost przez ściany.
func _regiony_maja_siatke(mapa: RID) -> bool:
	for r in NavigationServer3D.map_get_regions(mapa):
		var b: AABB = NavigationServer3D.region_get_bounds(r)
		if b.size.x > 0.0 and b.size.z > 0.0:
			return true
	return false


# Przyciąga punkt do siatki nawigacji (losowy punkt obok celu może leżeć w ścianie)
func _punkt_na_siatce(p: Vector3) -> Vector3:
	if not _nav_ok:
		return p
	return NavigationServer3D.map_get_closest_point(_agent.get_navigation_map(), p)


# Zwraca true, gdy dotarł (albo ścieżka się skończyła)
func _idz_do(cel: Vector3, predkosc: float, delta: float) -> bool:
	var plasko := Vector2(cel.x - global_position.x, cel.z - global_position.z).length()
	if plasko <= 1.0:
		_stop(delta)
		return true

	var kier := cel - global_position
	if _nav_ok:
		_przelicz_t -= delta
		if _przelicz_t <= 0.0 or _agent.target_position.distance_to(cel) > 1.5:
			_agent.target_position = cel
			_przelicz_t = 0.2
		if _agent.is_navigation_finished():
			_stop(delta)
			return true
		kier = _agent.get_next_path_position() - global_position

	kier.y = 0.0
	if kier.length() < 0.05:
		kier = Vector3(cel.x - global_position.x, 0.0, cel.z - global_position.z)
	_chce_isc = true
	_ruch(kier.normalized(), predkosc, delta)
	return false


func _ruch(kier: Vector3, predkosc: float, delta: float) -> void:
	var cel_v := kier * predkosc
	var h := Vector2(velocity.x, velocity.z).move_toward(Vector2(cel_v.x, cel_v.z), przyspieszenie * delta)
	velocity.x = h.x
	velocity.z = h.y
	_obroc(kier, delta)


func _stop(delta: float) -> void:
	var h := Vector2(velocity.x, velocity.z).move_toward(Vector2.ZERO, przyspieszenie * 1.5 * delta)
	velocity.x = h.x
	velocity.z = h.y


func _obroc(kier: Vector3, delta: float) -> void:
	if kier.length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-kier.x, -kier.z), 1.0 - exp(-predkosc_obrotu * delta))


func _obroc_do(poz: Vector3, delta: float) -> void:
	var kier := poz - global_position
	kier.y = 0.0
	_obroc(kier, delta)


func _rozgladaj(delta: float) -> void:
	rotation.y += sin(Time.get_ticks_msec() / 700.0) * delta * 1.2


func _predkosc_poscigu() -> float:
	return predkosc_poscigu * lerpf(1.0, 1.15, _strach())


func _dystans_plaski() -> float:
	return Vector2(gracz.global_position.x - global_position.x,
			gracz.global_position.z - global_position.z).length()


# ---------- Trasa i punkty patrolu ----------

func _trasa_ok() -> bool:
	return trasa != null and is_instance_valid(trasa) and trasa.ile() > 0


func _punkty() -> Array:
	var wynik: Array = []
	if _trasa_ok():
		for p in trasa.punkty():
			wynik.append(p)
		return wynik
	for p in punkty_patrolu:
		if p != null:
			wynik.append(p)
	if wynik.is_empty():
		wynik = get_tree().get_nodes_in_group("punkt_patrolu")
	return wynik


func _wybierz_cel_patrolu() -> Vector3:
	if _trasa_ok():
		if _idx_trasy < 0:
			_idx_trasy = trasa.najblizszy(global_position)
			_kier_trasy = 1
		else:
			var n := trasa.nastepny(_idx_trasy, _kier_trasy)
			_idx_trasy = n.x
			_kier_trasy = n.y
		if debug_stan:
			print("[lowca] cel trasy: punkt ", _idx_trasy)
		return trasa.poz(_idx_trasy)

	var pts := _punkty()
	if not pts.is_empty():
		if randf() < sklonnosc_do_gracza:
			var najblizszy: Node3D = pts[0]
			for p in pts:
				var n2 := p as Node3D
				if n2.global_position.distance_to(gracz.global_position) \
						< najblizszy.global_position.distance_to(gracz.global_position):
					najblizszy = n2
			return najblizszy.global_position
		var daleko := pts.filter(func(p: Node3D) -> bool:
			return p.global_position.distance_to(global_position) > 4.0)
		if daleko.is_empty():
			daleko = pts
		return (daleko.pick_random() as Node3D).global_position

	if _nav_ok and NavigationServer3D.has_method("map_get_random_point"):
		return NavigationServer3D.call("map_get_random_point", _agent.get_navigation_map(), 1, true)
	return global_position + Vector3(randf_range(-8.0, 8.0), 0.0, randf_range(-8.0, 8.0))


func _sprawdz_teleport(delta: float) -> void:
	if not teleport_gdy_daleko:
		return
	if _dystans > dystans_teleportu and not _kamera.is_position_in_frustum(global_position + Vector3.UP):
		_czas_daleko += delta
		if _czas_daleko >= czas_poza_kadrem:
			_przenies_blisko()
	else:
		_czas_daleko = 0.0


func _przenies_blisko() -> void:
	_czas_daleko = 0.0
	var kandydaci: Array[Vector3] = []
	for p in _punkty():
		var poz: Vector3 = (p as Node3D).global_position
		var d := poz.distance_to(gracz.global_position)
		if d < teleport_min or d > teleport_max:
			continue
		if _kamera.is_position_in_frustum(poz + Vector3.UP):
			continue
		if _promien_wolny(poz + Vector3.UP * 1.5, _kamera.global_position):
			continue
		kandydaci.append(poz)
	if kandydaci.is_empty():
		return
	global_position = kandydaci.pick_random()
	velocity = Vector3.ZERO
	_ustaw_stan(Stan.PATROL)
	_ma_cel_patrolu = false


# ---------- Po ruchu: drzwi, kroki, animacja ----------

func _po_ruchu(delta: float) -> void:
	for i in get_slide_collision_count():
		var d := get_slide_collision(i).get_collider() as InteraktywnyZawias
		if d != null:
			d.popchnij(3.0)   # zablokowane drzwi i szuflady same odmówią

	var h := Vector2(velocity.x, velocity.z).length()
	if h > 0.3 and is_on_floor():
		_dyst_kroku += h * delta
		if _dyst_kroku >= krok_dystans:
			_dyst_kroku = 0.0
			_krok()
	_animuj()


func _krok() -> void:
	if dzwieki_kroki.is_empty():
		return
	_sfx_kroki.stream = dzwieki_kroki.pick_random()
	_sfx_kroki.pitch_scale = randf_range(0.9, 1.1)
	_sfx_kroki.play()


func _animuj() -> void:
	if _anim == null:
		return
	var h := Vector2(velocity.x, velocity.z).length()
	var nazwa: StringName = anim_idle
	if _stan == Stan.ATAK:
		nazwa = anim_atak
	elif h > predkosc_sledzenia + 0.6:
		nazwa = anim_bieg
	elif h > 0.3:
		nazwa = anim_chod
	var klucz := _rozwiaz_anim(nazwa)
	if klucz == &"" or klucz == _anim_teraz:
		return
	_anim_teraz = klucz
	_anim.play(klucz, anim_blend)


func _rozwiaz_anim(nazwa: StringName) -> StringName:
	if nazwa == &"":
		return &""
	if _anim_cache.has(nazwa):
		return _anim_cache[nazwa]
	var wynik: StringName = &""
	if _anim.has_animation(nazwa):
		wynik = nazwa
	else:
		var szukana := String(nazwa).to_lower()
		for a in _anim.get_animation_list():
			if String(a).to_lower().contains(szukana):
				wynik = StringName(a)
				break
	if wynik == &"":
		push_warning("Lowca: nie znaleziono animacji '%s' (dostępne: %s)" % [nazwa, _anim.get_animation_list()])
	elif nazwa != anim_atak:
		var an := _anim.get_animation(wynik)
		if an != null:
			an.loop_mode = Animation.LOOP_LINEAR
	_anim_cache[nazwa] = wynik
	return wynik


# ---------- Dźwięk i pomocnicze ----------

func _zrob_3d() -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.volume_db = glosnosc_db
	p.unit_size = unit_size
	p.max_distance = max_dystans_dzwieku
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(p)
	p.position.y = 1.2
	return p


func _zbuduj_audio() -> void:
	_sfx = _zrob_3d()
	_sfx_kroki = _zrob_3d()
	_sfx_kroki.position.y = 0.1
	if dzwiek_ambient != null:
		_amb = _zrob_3d()
		_amb.stream = dzwiek_ambient
		if not AudioLoop.zapetl(dzwiek_ambient):
			_amb.finished.connect(_amb.play)


func _graj_dzwiek(s: AudioStream) -> void:
	if s == null:
		return
	_sfx.stream = s
	_sfx.play()


func _poczytalnosc() -> Poczytalnosc:
	if not is_instance_valid(_san):
		_san = get_tree().get_first_node_in_group("poczytalnosc") as Poczytalnosc
	return _san


func _strach() -> float:
	var p := _poczytalnosc()
	return p.poziom_strachu() if p != null else 0.0	
