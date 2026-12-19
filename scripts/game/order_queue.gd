class_name OrderQueue
extends Node2D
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
## until the resource runs out. A worker that started gathering on its own
## after finishing a camp counts as done, so its queued buildings come first.
## A shift order given to a unit already in an
## endless job (a gathering worker, a cart on its rounds) starts at once.
## Any order without Shift clears the unit's queue (see Game._owned_units).
##
## The owner sees the queue: while one of its units with queued orders is
## selected, a line runs from the unit through each waypoint. The server sends
## the waypoints to the unit's owner whenever the queue changes.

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
## Path line and waypoint look.
const PATH_COLOUR := Color(0.95, 0.85, 0.45, 0.75)
const PATH_WIDTH := 1.5
const WAYPOINT_RADIUS := 3.5
## The last waypoint goes once the unit is this close to it (a gathering
## worker is never idle, but it got there).
const ARRIVED := 24.0

## Server only: unit -> Array of [method, args] still to do. Untyped keys:
## units can be freed while queued.
var _queues: Dictionary = {}
## Server only: unit -> where the queued order it is carrying out now goes,
## until that order is done (for the waypoints the owner sees).
var _running: Dictionary = {}
## Local: unit name -> waypoints of our own units' queues, current first.
var _paths: Dictionary[String, PackedVector2Array] = {}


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
	else:
		_send_path(unit)


## Server only: forget a unit's queued orders (a new order without Shift).
func clear(unit: Unit) -> void:
	var had := _queues.has(unit) or _running.has(unit)
	_queues.erase(unit)
	_running.erase(unit)
	if had:
		_send_path(unit)


## Server only: how many orders `unit` still has waiting.
func queued_count(unit: Unit) -> int:
	return (_queues.get(unit, []) as Array).size()


## Local: the waypoints of one of our units (empty when it has none).
func path_of(unit: Unit) -> PackedVector2Array:
	return _paths.get(String(unit.name), PackedVector2Array())


func _ready() -> void:
	z_index = 20  # Above units and buildings.


func _process(_delta: float) -> void:
	if not _paths.is_empty():
		queue_redraw()


func _physics_process(_delta: float) -> void:
	if (_queues.is_empty() and _running.is_empty()) or not multiplayer.has_multiplayer_peer() \
			or not multiplayer.is_server():
		return
	for unit in _running.keys():  # Untyped: the unit may have been freed.
		if not is_instance_valid(unit) or unit.is_queued_for_deletion():
			_running.erase(unit)
		elif not _queues.has(unit) and (_is_done(unit) or (_running[unit] is Vector2
				and unit.position.distance_to(_running[unit]) < ARRIVED)):
			_running.erase(unit)
			_send_path(unit)
	for unit in _queues.keys():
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
	_running[unit] = _point_of(order[0], order[1])
	game.run_queued_order(unit, order[0], order[1])
	_send_path(unit)


## Server only: where an order sends the unit (or where its target is now).
func _point_of(method: StringName, args: Array) -> Variant:
	if args.is_empty():
		return null
	match method:
		&"request_move":
			return args[0] if args[0] is Vector2 else null
		&"request_building_order":
			return args[1] if args.size() > 1 and args[1] is Vector2 else null
	var parent: Node = null
	match method:
		&"request_attack", &"request_mount":
			parent = game.units
		&"request_gather":
			parent = game.resources
		&"request_pickup":
			parent = game.piles
	if parent == null:
		return null
	var target := parent.get_node_or_null(NodePath(String(args[0]))) as Node2D
	if target == null:
		return null
	return target.position


## Server only: tells the unit's owner where its queued orders go.
func _send_path(unit: Unit) -> void:
	var peer := unit.owner_peer
	if peer != 1 and peer not in multiplayer.get_peers():
		return  # The AI, or a player who left.
	var points := PackedVector2Array()
	var current: Variant = _running.get(unit)
	if current is Vector2:
		points.append(current)
	for order: Array in _queues.get(unit, []):
		var point: Variant = _point_of(order[0], order[1])
		if point is Vector2:
			points.append(point)
	_receive_path.rpc_id(peer, unit.name, points)


## Runs on the unit's owner: the waypoints to draw for it.
@rpc("authority", "call_local", "reliable")
func _receive_path(unit_name: String, points: PackedVector2Array) -> void:
	if points.is_empty():
		_paths.erase(unit_name)
	else:
		_paths[unit_name] = points
	queue_redraw()


func _draw() -> void:
	if game == null:
		return
	for unit_name: String in _paths.keys():
		var unit := game.units.get_node_or_null(NodePath(unit_name)) as Unit
		if unit == null:
			_paths.erase(unit_name)
			continue
		if not unit.selected:
			continue
		var line := PackedVector2Array([unit.position])
		line.append_array(_paths[unit_name])
		draw_polyline(line, PATH_COLOUR, PATH_WIDTH, true)
		for point in _paths[unit_name]:
			draw_circle(point, WAYPOINT_RADIUS, PATH_COLOUR)


## The unit's current order is over: time for the next one.
func _is_done(unit: Unit) -> bool:
	if game.is_mounting(unit):
		return false
	if unit is Cart:
		return (unit as Cart).state() == Cart.State.IDLE
	if unit is Worker and (unit as Worker).is_auto_gathering():
		return true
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
