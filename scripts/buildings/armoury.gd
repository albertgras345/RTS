class_name Armoury
extends Building
## Stores finished gear (see Gear). Carts bring it from the forge; troops
## walk in to pick up their loadout. Like any store, enemies who get inside
## (door or wall broken) can carry it off with a cart.

## Items held per Gear item. Replicated.
@export var gear := PackedInt32Array():
	set(value):
		gear = value
		queue_redraw()


func _ready() -> void:
	add_to_group("armouries")
	if gear.size() != Gear.count():
		gear = Gear.empty()
	super()


## Server only.
func store_gear(items: PackedInt32Array) -> void:
	var s := gear.duplicate()
	for item in mini(items.size(), s.size()):
		s[item] += items[item]
	gear = s


## Server only: takes one `item` if there is one.
func take_item(item: int) -> bool:
	if item < 0 or item >= gear.size() or gear[item] <= 0:
		return false
	var s := gear.duplicate()
	s[item] -= 1
	gear = s
	return true


## Server only: takes up to `amount` items, most plentiful first (a cart
## carrying them off). Returns what was taken, per Gear item.
func take_gear(amount: int) -> PackedInt32Array:
	var taken := Gear.empty()
	var left := gear.duplicate()
	while amount > 0 and Gear.total(left) > 0:
		var item := 0
		for i in left.size():
			if left[i] > left[item]:
				item = i
		left[item] -= 1
		taken[item] += 1
		amount -= 1
	gear = left
	return taken


func gear_total() -> int:
	return Gear.total(gear)


func label() -> String:
	var text := "Armoury"
	if gear_total() > 0:
		text += "\nGear %d" % gear_total()
	return text
