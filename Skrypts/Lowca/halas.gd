class_name Halas
extends RefCounted
# Wspólny punkt do robienia hałasu, który słyszą wrogowie (grupa "wrog", metoda uslysz()).
# Użycie z dowolnego skryptu:
#   Halas.zrob(self, global_position, 12.0)
# 'zrodlo' to dowolny węzeł w drzewie (potrzebny tylko do dostępu do SceneTree).


static func zrob(zrodlo: Node, poz: Vector3, promien: float) -> void:
	if zrodlo == null or promien <= 0.0 or not zrodlo.is_inside_tree():
		return
	zrodlo.get_tree().call_group("wrog", "uslysz", poz, promien)
