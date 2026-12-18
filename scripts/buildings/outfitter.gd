class_name Outfitter
extends Node
## Server only: troops fetching their barracks' loadout from an armoury.
## A troop sent here walks into the nearest own working armoury that holds
## something of its loadout, takes every piece it lacks that is there, hands
## back what the loadout replaces, and walks on to its barracks' rally
## point. Barracks troops that no player has ordered yet go back for missing
## pieces by themselves once an armoury has them (checked every RECHECK s).
## Any new order cancels the errand (Game._owned_units).

const RECHECK := 2.0

## Set by the game before adding to the tree.
var game: Node
## Troop -> [armoury, loadout [weapon, armour, shield], barracks or null].
var _errands: Dictionary = {}
## Barracks troops not yet ordered by their player: Unit -> true.
var _fresh: Dictionary = {}
var _timer := 0.0


## Server only: `unit` walks to an armoury for `loadout`. Returns false
## (doing nothing) if it has it all already or no armoury has any of it.
func send(unit: Unit, loadout: Array, from: Barracks = null) -> bool:
	var armoury := best_armoury(unit, loadout)
	if armoury == null:
		return false
	_errands[unit] = [armoury, loadout, from]
	unit.command_move(armoury.centre())
	return true


## Server only: a new troop from `barracks`, still under its control.
func add_fresh(unit: Unit) -> void:
	_fresh[unit] = true


## Server only: the player gave the troop an order.
func cancel(unit: Unit) -> void:
	_errands.erase(unit)
	_fresh.erase(unit)


func is_fetching(unit: Unit) -> bool:
	return _errands.has(unit)


## Items of `loadout` that `unit` doesn't carry yet.
static func missing(unit: Unit, loadout: Array) -> Array[int]:
	var have := Gear.items_of_loadout([unit.weapon, unit.armor, unit.shield])
	var out: Array[int] = []
	for item in Gear.items_of_loadout(loadout):
		if item not in have:
			out.append(item)
	return out


## Nearest own working armoury holding at least one missing item, or null.
static func best_armoury(unit: Unit, loadout: Array) -> Armoury:
	var need := missing(unit, loadout)
	if need.is_empty():
		return null
	var best: Armoury = null
	var best_dist := INF
	for armoury: Armoury in unit.get_tree().get_nodes_in_group("armouries"):
		if armoury.owner_peer != unit.owner_peer or not armoury.is_working() or armoury.is_queued_for_deletion():
			continue
		var has_some := false
		for item in need:
			if armoury.gear[item] > 0:
				has_some = true
		var dist := unit.position.distance_squared_to(armoury.centre())
		if has_some and dist < best_dist:
			best = armoury
			best_dist = dist
	return best


func _physics_process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	for unit in _errands.keys():  # Untyped: entries may have been freed.
		var errand: Array = _errands[unit]
		var armoury = errand[0]
		if not is_instance_valid(unit) or unit.is_queued_for_deletion() \
				or not is_instance_valid(armoury) or armoury.is_queued_for_deletion():
			_errands.erase(unit)
			continue
		if armoury.interior_rect().has_point(unit.position):
			_errands.erase(unit)
			outfit(unit, armoury, errand[1])
			var from = errand[2]
			if is_instance_valid(from) and game:
				game.send_to_rally(unit, from)
		elif unit.is_idle():
			unit.command_move(armoury.centre())  # Pushed off the path: go on.
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = RECHECK
	for unit in _fresh.keys():
		if not is_instance_valid(unit) or unit.is_queued_for_deletion():
			_fresh.erase(unit)
			continue
		var from = unit.get_meta("home") if unit.has_meta("home") else null
		if _errands.has(unit) or not unit.is_idle() or not is_instance_valid(from) or not from is Barracks:
			continue
		send(unit, from.wanted(), from)


## Server only: `unit`, standing in `armoury`, takes the pieces of `loadout`
## it lacks that are there and hands back what they replace. A piece the
## loadout leaves empty is handed back too. The result is always a valid
## loadout: a shield that doesn't fit the weapon goes back.
static func outfit(unit: Unit, armoury: Armoury, loadout: Array) -> void:
	var now := [unit.weapon, unit.armor, unit.shield]
	var kinds := [Gear.Kind.WEAPON, Gear.Kind.ARMOR, Gear.Kind.SHIELD]
	var returned := Gear.empty()
	for slot in 3:
		if loadout[slot] == now[slot]:
			continue
		var wanted := Gear.item_of(kinds[slot], loadout[slot])
		if wanted != Gear.NONE and not armoury.take_item(wanted):
			continue  # Not there: keep what it has.
		var old := Gear.item_of(kinds[slot], now[slot])
		if old != Gear.NONE:
			returned[old] += 1
		now[slot] = loadout[slot]
	if not Equipment.is_valid(now[0], now[1], now[2], unit.mounted) and now[2] != Equipment.Shield.NONE:
		returned[Gear.item_of(Gear.Kind.SHIELD, now[2])] += 1
		now[2] = Equipment.Shield.NONE
	if not Equipment.is_valid(now[0], now[1], now[2], unit.mounted):
		var weapon := Gear.item_of(Gear.Kind.WEAPON, now[0])
		if weapon != Gear.NONE:
			returned[weapon] += 1
		var before := Gear.item_of(Gear.Kind.WEAPON, unit.weapon)
		if before != Gear.NONE:
			returned[before] -= 1  # It keeps its old weapon after all.
		now[0] = unit.weapon
	if unit.equip(now[0], now[1], now[2]):
		armoury.store_gear(returned)
