extends Node
## Global 20-slot Inventory Autoload. Persists across scene transitions.

signal zmieniono

const ROZMIAR := 20


class Slot:
	var item: Item
	var ilosc: int
	var state: Dictionary = {}

	func _init(p_item: Item, p_ilosc: int, p_state: Dictionary = {}) -> void:
		item = p_item
		ilosc = p_ilosc
		state = p_state.duplicate()


var sloty: Array[Slot] = []


func _ready() -> void:
	sloty.resize(ROZMIAR)
	sloty.fill(null)


func reset() -> void:
	sloty.fill(null)
	zmieniono.emit()


func przenies(z: int, do: int) -> void:
	if z == do or z < 0 or z >= ROZMIAR or do < 0 or do >= ROZMIAR:
		return
	var a: Slot = sloty[z]
	var b: Slot = sloty[do]
	if a == null:
		return

	if b != null and is_same_item(a.item, b.item):
		var space := _max_per_slot(a.item) - b.ilosc
		if space > 0:
			var moved := mini(space, a.ilosc)
			b.ilosc += moved
			a.ilosc -= moved
			if a.ilosc <= 0:
				sloty[z] = null
			zmieniono.emit()
			return

	sloty[z] = b
	sloty[do] = a
	zmieniono.emit()


func _max_per_slot(item: Item) -> int:
	return item.max_stack if item.stackowalny else 1


func is_same_item(a: Item, b: Item) -> bool:
	if a == null or b == null:
		return false
	return a == b or (a.resource_path != "" and a.resource_path == b.resource_path)


func ma_miejsce(item: Item, ilosc: int = 1) -> bool:
	if item == null:
		return false
	var per_slot := _max_per_slot(item)
	var free_space := 0
	for slot in sloty:
		if slot == null:
			free_space += per_slot
		elif is_same_item(slot.item, item):
			free_space += maxi(per_slot - slot.ilosc, 0)
	return free_space >= ilosc


func dodaj(item: Item, ilosc: int = 1, state: Dictionary = {}) -> bool:
	if item == null or ilosc <= 0 or not ma_miejsce(item, ilosc):
		return false
	var per_slot := _max_per_slot(item)

	if item.stackowalny:
		for slot in sloty:
			if ilosc <= 0:
				break
			if slot != null and is_same_item(slot.item, item) and slot.ilosc < per_slot:
				var added := mini(per_slot - slot.ilosc, ilosc)
				slot.ilosc += added
				ilosc -= added

	for i in ROZMIAR:
		if ilosc <= 0:
			break
		if sloty[i] == null:
			var added := mini(per_slot, ilosc)
			sloty[i] = Slot.new(item, added, state)
			ilosc -= added

	zmieniono.emit()
	return true


func usun(indeks: int, ilosc: int = 1) -> void:
	if indeks < 0 or indeks >= ROZMIAR or sloty[indeks] == null:
		return
	sloty[indeks].ilosc -= ilosc
	if sloty[indeks].ilosc <= 0:
		sloty[indeks] = null
	zmieniono.emit()


func usun_item(item: Item, ilosc: int = 1) -> bool:
	if item == null or ilosc <= 0 or ile(item) < ilosc:
		return false
	for i in range(ROZMIAR - 1, -1, -1):
		if ilosc <= 0:
			break
		var slot: Slot = sloty[i]
		if slot != null and is_same_item(slot.item, item):
			var removed := mini(slot.ilosc, ilosc)
			usun(i, removed)
			ilosc -= removed
	return true


func find_slot(item: Item) -> Slot:
	for slot in sloty:
		if slot != null and is_same_item(slot.item, item):
			return slot
	return null


func ile(item: Item) -> int:
	var total := 0
	for slot in sloty:
		if slot != null and is_same_item(slot.item, item):
			total += slot.ilosc
	return total


func ma(item: Item) -> bool:
	return ile(item) > 0
