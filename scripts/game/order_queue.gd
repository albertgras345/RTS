class_name OrderQueue
extends Node
## Shift + right click queues orders: each unit carries out its queued
## orders one after another. Game adds this node as its child "OrderQueue",
## so it has the same path on every peer.
##
## Server-authoritative like the rest: the client sends the same request it
## would send without Shift (request_move, request_attack...), wrapped in
## request_enqueue(). The server checks ownership, keeps the queue and
## replays each order through Game's normal request function, for that one
## unit, once the unit has finished its previous order.
##
## When is an order finished? When the unit is idle (Unit.is_idle()); a cart
## when it is back to IDLE. Gathering never ends while there is wood (or
## stone...) nearby, so a queued gather is the last thing the worker does
## until the resource runs out. A shift order given to a unit already in an
## endless job (a gathering worker, a cart on its rounds) starts at once.
## Any order without Shift clears the unit's queue (see Game._owned_units).

## Game request functions that can be queued. Each one takes the unit
## names first, then the arguments listed here.
const QUEUEABLE: Array[StringName] = [
	&"request_move", &"request_attack", &"request_gather", &"request_pickup",
	&"request_building_order", &"request_mount",
]
## Most orders one unit can have waiting.
const MAX_QUEUED := 16

## The Game node this queue belongs to (set by Game).
var game: Node = null
## Server only: unit -> Array of [method, args] still to do. Untyped keys:
## units can be freed while queued.
var _queues: Dictionary = {}


## Runs on the server. Same as calling `method`.rpc_id(1, unit_names, args...)
## but each unit starts it only after the orders it already has.
@rpc("any_peer", "call_local", "reliable")
func request_enqueue(method: StringName, unit_names: PackedStringArray, args: Array) -> void:
	if not multiplayer.is_server() or method not in QUEUEABLE:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var owned: Array[Unit] = []
	for unit_name in unit_names:
		var unit := game.units.get_node_or_null(NodePath(unit_name)) as Unit
		if unit and unit.owner_peer == sender and not unit.is_queued_for_deletion():
			owned.append(unit)
	if owned.is_empty():
		return
	# A queued move keeps the group's formation: plan the slots now.
	var slots: Dictionary[Unit, Vector2] = {}
	if method == &"request_move" and args.size() == 1 and args[0] is Vector2:
		slots = Formation.plan(owned, args[0])
	for unit in owned:
		var unit_args := [slots[unit]] if slots.has(unit) else args
		add(unit, method, unit_args)


## Server only: queue one order for one unit (used by request_enqueue and
## by Game for shift-placed buildings). Starts it now if the unit is free.
func add(unit: Unit, method: StringName, args: Array) -> void:
	if not _queues.has(unit):
		_queues[unit] = []
	var queue: Array = _queues[unit]
	if queue.size() >= MAX_QUEUED:
		return
	queue.append([method, args])
	if queue.size() == 1 and _is_free(unit):
		_run_next(unit)


## Server only: forget a unit's queued orders (a new order without Shift).
func clear(unit: Unit) -> void:
	_queues.erase(unit)


## Server only: how many orders `unit` still has waiting.
func queued_count(unit: Unit) -> int:
	return (_queues.get(unit, []) as Array).size()


func _physics_process(_delta: float) -> void:
	if _queues.is_empty() or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	for unit in _queues.keys():  # Untyped: the unit may have been freed.
		if not is_instance_valid(unit) or unit.is_queued_for_deletion():
			_queues.erase(unit)
		elif _is_done(unit):
			_run_next(unit)


func _run_next(unit: Unit) -> void:
	var queue: Array = _queues.get(unit, [])
	if queue.is_empty():
		_queues.erase(unit)
		return
	var order: Array = queue.pop_front()
	if queue.is_empty():
		_queues.erase(unit)
	game.run_queued_order(unit, order[0], order[1])


## The unit's current order is over: time for the next one.
func _is_done(unit: Unit) -> bool:
	if game.is_mounting(unit):
		return false
	if unit is Cart:
		return (unit as Cart).state() == Cart.State.IDLE
	return unit.is_idle()


## Nothing worth waiting for: idle, or busy with a job that never ends.
func _is_free(unit: Unit) -> bool:
	if game.is_mounting(unit):
		return false
	if unit is Cart:
		return (unit as Cart).state() != Cart.State.MANUAL
	if unit is Worker and (unit as Worker).is_gathering():
		return true
	return unit.is_idle()
