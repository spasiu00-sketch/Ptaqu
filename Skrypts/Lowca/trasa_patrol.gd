class_name TrasaPatrolu
extends Node3D
# Trasa patrolu wroga: dzieci typu Marker3D (kolejność w drzewie = kolejność trasy).
# Pojedynczy punkt może mieć skrypt punkt_trasy.gd (własny postój i rozglądanie),
# bez niego używane są wartości domyślne z tej trasy.
# Użycie: w Lowca przypisz ten węzeł w polu 'Trasa'.

enum Tryb { PETLA, PING_PONG, LOSOWY }

@export var tryb: Tryb = Tryb.PETLA
@export var ukryj_markery: bool = true

@export_group("Domyślnie dla punktów")
@export var postoj_min: float = 2.0
@export var postoj_max: float = 5.0
@export_range(0.0, 180.0, 5.0) var kat_rozgladania: float = 70.0   # w każdą stronę od kierunku dojścia


func _ready() -> void:
	if ukryj_markery:
		for p in punkty():
			p.visible = false


func punkty() -> Array[Node3D]:
	var wynik: Array[Node3D] = []
	for d in get_children():
		if d is Marker3D:
			wynik.append(d as Node3D)
	return wynik


func ile() -> int:
	return punkty().size()


func poz(indeks: int) -> Vector3:
	var p := punkty()
	if p.is_empty():
		return global_position
	return p[clampi(indeks, 0, p.size() - 1)].global_position


func najblizszy(od: Vector3) -> int:
	var p := punkty()
	var najlepszy := -1
	var dyst := INF
	for i in p.size():
		var d := p[i].global_position.distance_to(od)
		if d < dyst:
			dyst = d
			najlepszy = i
	return najlepszy


# Zwraca Vector2i(następny_indeks, nowy_kierunek). Kierunek ma znaczenie tylko dla PING_PONG.
func nastepny(obecny: int, kierunek: int) -> Vector2i:
	var n := ile()
	if n <= 1:
		return Vector2i(0, 1)
	match tryb:
		Tryb.LOSOWY:
			var i := randi() % n
			if i == obecny:
				i = (i + 1) % n
			return Vector2i(i, 1)
		Tryb.PING_PONG:
			var k := 1 if kierunek >= 0 else -1
			var i := obecny + k
			if i >= n or i < 0:
				k = -k
				i = obecny + k
			return Vector2i(i, k)
		_:
			return Vector2i((obecny + 1) % n, 1)


func czas_postoju(indeks: int) -> float:
	var p := punkty()
	if indeks >= 0 and indeks < p.size():
		var v = p[indeks].get("czas_postoju")
		if v != null and float(v) >= 0.0:
			return float(v)
	return randf_range(postoj_min, maxf(postoj_max, postoj_min))


func kat_postoju(indeks: int) -> float:
	var p := punkty()
	if indeks >= 0 and indeks < p.size():
		var v = p[indeks].get("kat_rozgladania")
		if v != null and float(v) >= 0.0:
			return float(v)
	return kat_rozgladania
