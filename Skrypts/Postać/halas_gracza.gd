class_name HalasGracza
extends Node
# Hałas gracza, którego nie robią kroki: lądowanie po skoku / upadku.
#
# USTAWIENIE: w scenie gracza dodaj zwykły Node o nazwie "HalasGracza" jako DZIECKO Gracza
# i przypisz ten skrypt. Nie trzeba zmieniać żadnego innego pliku.

@export var wlaczony: bool = true
@export var min_predkosc_ladowania: float = 5.0    # m/s w dół; zwykły skok z miejsca (4,5) jest cichy
@export var mnoznik_zasiegu: float = 2.2           # zasięg = prędkość upadku * mnożnik
@export var min_zasieg: float = 8.0
@export var max_zasieg: float = 16.0
@export_range(0.0, 1.0, 0.05) var mnoznik_kucania: float = 0.6
@export var debug_halas: bool = false

var gracz: Gracz

var _w_powietrzu: bool = false
var _poprzednia_v: float = 0.0


func _ready() -> void:
	gracz = get_parent() as Gracz
	if gracz == null:
		push_warning("HalasGracza: węzeł musi być dzieckiem Gracza")
		set_physics_process(false)


# Dziecko liczy się po rodzicu, więc gracz ma już policzony ruch w tej klatce.
func _physics_process(_delta: float) -> void:
	var na_ziemi := gracz.is_on_floor()

	if na_ziemi and _w_powietrzu and wlaczony and not gracz.is_dead():
		var predkosc := -_poprzednia_v
		if predkosc >= min_predkosc_ladowania:
			var zasieg := clampf(predkosc * mnoznik_zasiegu, min_zasieg, max_zasieg)
			if gracz.get("_crouching"):
				zasieg *= mnoznik_kucania
			Halas.zrob(gracz, gracz.global_position, zasieg)
			if debug_halas:
				print("[halas] lądowanie %.1f m/s, zasięg %.1f m" % [predkosc, zasieg])

	_w_powietrzu = not na_ziemi
	_poprzednia_v = gracz.velocity.y
