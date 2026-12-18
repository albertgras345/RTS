class_name Forge
extends Building
## Makes gear (see Gear), one item at a time. Carts bring it wood, food and
## metal from the storage (its inputs, kept up to INPUT_TARGET); each item
## uses its Gear.cost out of them and takes Gear.time. Finished
## gear waits here (up to OUTPUT_CAP items) until a cart takes it to an
## armoury. What it makes is set from the info panel: one item, or AUTO.
## Only items of a tier its owner has unlocked (Game.gear_tier) are made.

## `order` value: pick by itself (see _auto_pick).
const AUTO := -1
## Inputs carts keep it stocked with, in ResourceNode.Type order.
const INPUT_TARGET: Array[int] = [40, 0, 30, 80]
## It stops making gear while this many items wait for a cart.
const OUTPUT_CAP := 10

## Resources held for making gear. Replicated.
@export var inputs := PackedInt32Array():
	set(value):
		inputs = value
		queue_redraw()
## Finished gear per Gear item, waiting for a cart. Replicated.
@export var output := PackedInt32Array():
	set(value):
		output = value
		queue_redraw()
## What to make: a Gear item or AUTO. Replicated.
@export var order := AUTO
## The item being made now, or Gear.NONE, and seconds left on it. Replicated.
@export var making := Gear.NONE
@export var making_left := 0.0


func _ready() -> void:
	add_to_group("forges")
	if inputs.size() != ResourceNode.TYPE_NAMES.size():
		var empty := PackedInt32Array()
		empty.resize(ResourceNode.TYPE_NAMES.size())
		inputs = empty
	if output.size() != Gear.count():
		output = Gear.empty()
	super()


func _process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or not is_working():
		return  # A broken forge stops; it carries on once repaired.
	if making == Gear.NONE:
		_start_next()
	else:
		making_left = maxf(making_left - delta, 0.0)
		if making_left <= 0.0:
			var made := output.duplicate()
			made[making] += 1
			output = made
			making = Gear.NONE


## Server only: starts the next item if there is room and inputs for it.
func _start_next() -> void:
	if Gear.total(output) >= OUTPUT_CAP:
		return
	var item := order if order != AUTO else _auto_pick()
	if item == Gear.NONE or not can_make(item) or not has_inputs(item):
		return
	var cost := Gear.cost(item)
	var left := inputs.duplicate()
	for type in cost.size():
		left[type] -= cost[type]
	inputs = left
	making = item
	making_left = Gear.time(item) * DebugSettings.timer_scale


## Server only: whether our owner may make `item` (its tier is unlocked).
func can_make(item: int) -> bool:
	if item < 0 or item >= Gear.count():
		return false
	var game := get_tree().get_first_node_in_group("game")
	var unlocked: int = game.gear_tier(owner_peer, Gear.track(item)) if game else Gear.BASE_TIER
	return Gear.tier(item) <= unlocked


func has_inputs(item: int) -> bool:
	var cost := Gear.cost(item)
	for type in cost.size():
		if cost[type] > inputs[type]:
			return false
	return true


## Auto: of the items we may make and have inputs for, the one our
## barracks' loadouts lack most (one per troop slot, minus what is in stock
## here and in our armouries); when none lacks anything, the one with the
## fewest in stock. Ties go to the cheaper tier, then to the list order.
func _auto_pick() -> int:
	var stock := output.duplicate()
	for armoury: Armoury in get_tree().get_nodes_in_group("armouries"):
		if armoury.owner_peer == owner_peer:
			for item in Gear.count():
				stock[item] += armoury.gear[item]
	var demand := Gear.empty()
	for barracks: Building in get_tree().get_nodes_in_group("buildings"):
		if barracks is Barracks and barracks.owner_peer == owner_peer and barracks.is_complete:
			for item in Gear.items_of_loadout((barracks as Barracks).wanted()):
				demand[item] += (barracks as Barracks).slots
	var best := Gear.NONE
	for item in Gear.count():
		if not can_make(item) or not has_inputs(item):
			continue
		if best == Gear.NONE or _better(item, best, stock, demand):
			best = item
	return best


func _better(item: int, than: int, stock: PackedInt32Array, demand: PackedInt32Array) -> bool:
	var lack := maxi(demand[item] - stock[item], 0)
	var lack_than := maxi(demand[than] - stock[than], 0)
	if lack != lack_than:
		return lack > lack_than
	if stock[item] != stock[than]:
		return stock[item] < stock[than]
	return Gear.tier(item) < Gear.tier(than)


## Server only: what carts should still bring, per ResourceNode.Type: up to
## INPUT_TARGET, or twice what the chosen item costs if that is more.
func wants() -> PackedInt32Array:
	var target := PackedInt32Array(INPUT_TARGET)
	if order != AUTO:
		var cost := Gear.cost(order)
		for type in target.size():
			target[type] = maxi(target[type], cost[type] * 2)
	var need := PackedInt32Array()
	need.resize(target.size())
	for type in target.size():
		need[type] = maxi(target[type] - inputs[type], 0)
	return need


## Server only: a cart unloads resources into the inputs.
func store(type: ResourceNode.Type, amount: int) -> void:
	if amount <= 0:
		return
	var s := inputs.duplicate()
	s[type] += amount
	inputs = s


## Server only: takes up to `amount` finished items, most plentiful first.
## Returns what was taken, per Gear item.
func take_gear(amount: int) -> PackedInt32Array:
	var taken := Gear.empty()
	var left := output.duplicate()
	while amount > 0 and Gear.total(left) > 0:
		var item := 0
		for i in left.size():
			if left[i] > left[item]:
				item = i
		left[item] -= 1
		taken[item] += 1
		amount -= 1
	output = left
	return taken


func gear_total() -> int:
	return Gear.total(output)


func label() -> String:
	var text := "Forge"
	if making != Gear.NONE:
		text += "\n%s %.0f s" % [Gear.name_of(making), making_left]
	if Gear.total(output) > 0:
		text += "\nReady %d" % Gear.total(output)
	return text
