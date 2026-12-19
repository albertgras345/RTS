extends SceneTree
## Shift + right click order queue test: hosts a match (no clients) and
## plays it fast.
## Run: godot --headless --path . -s tests/test_order_queue.gd
##  1. Two queued moves: the worker walks to the first point, then the second.
##  2. An order without Shift drops what was queued.
##  3. Two shift-placed houses: the worker builds the first, then the second.
##  4. The owner gets the waypoints of the queue, and they go when it is done.
##  5. A camp then a house, both shift-placed: once the camp is done the
##     worker builds the house instead of gathering for the camp.
##  6. Only order requests can be queued (no surrender through the queue).

const HOUSE_ID := 5
const LUMBER_CAMP_ID := 0
const TIME_SCALE := 4.0
const TIMEOUT := 60.0

var _game: Node
var _queue: OrderQueue
var _worker: Worker
var _names: PackedStringArray
var _first := Vector2.ZERO
var _second := Vector2.ZERO
var _closest_to_first := INF
var _houses: Array[Building] = []
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _failures: PackedStringArray = []
var _started := false


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	var network := root.get_node("Network")
	if network.host(17781) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	_queue = _game.get_node("OrderQueue") as OrderQueue
	_check(_queue != null, "game has an OrderQueue child")
	for unit in _game.units.get_children():
		if unit is Worker:
			_worker = unit
			break
	_check(_worker != null, "a starting worker")
	if _worker:
		_names = PackedStringArray([_worker.name])


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta  # Scaled game time.
	match _phase:
		0:  # Queue two moves.
			_first = NavGrid.centre_of(Vector2i(28, 36))
			_second = NavGrid.centre_of(Vector2i(40, 36))
			_game._send_order(&"request_move", _names, [_first], true)
			_game._send_order(&"request_move", _names, [_second], true)
			_check(_queue.queued_count(_worker) == 1, "first move starts, second waits")
			var path := _queue.path_of(_worker)
			_check(path.size() == 2 and path[0] == _first and path[1] == _second,
					"the owner sees both waypoints, got %s" % path)
			_next()
		1:
			_closest_to_first = minf(_closest_to_first, _worker.position.distance_to(_first))
			if _worker.position.distance_to(_second) < 8.0 and _worker.is_idle():
				_check(_closest_to_first < 8.0, "worker went through the first point")
				_check(_queue.queued_count(_worker) == 0, "queue empty at the end")
				_check(_queue.path_of(_worker).is_empty(), "no waypoints once the queue is done")
				_next()
			elif _time - _mark > 20.0:
				_check(false, "worker never reached the second point")
				return _finish()
		2:  # Queue two moves, then order without Shift.
			_game._send_order(&"request_move", _names, [_first], true)
			_game._send_order(&"request_move", _names, [_second], true)
			_game._send_order(&"request_move", _names, [_worker.position + Vector2(0, -24)], false)
			_check(_queue.queued_count(_worker) == 0, "an order without Shift clears the queue")
			_check(_queue.path_of(_worker).is_empty(), "an order without Shift clears the waypoints")
			_next()
		3:
			if _time - _mark > 3.0:
				_check(_worker.position.distance_to(_first) > 60.0, "cleared queue is not carried out")
				_game.request_place(HOUSE_ID, Vector2i(60, 40), _names, 0, Vector2i.ZERO, true)
				_houses.append(_last_building())
				_game.request_place(HOUSE_ID, Vector2i(72, 40), _names, 0, Vector2i.ZERO, true)
				_houses.append(_last_building())
				_check(_houses[0] != _houses[1], "two houses placed")
				_check(_worker.building_site() == _houses[0], "worker starts the first house")
				_check(_queue.queued_count(_worker) == 1, "second house waits")
				_next()
		4:  # Finish the first house at once: the worker moves on.
			if _time - _mark > 1.0:
				_check(_worker.building_site() == _houses[0], "still on the first house")
				var house := _houses[0]
				while house.needs_work():
					house.work_block(house.next_block_to_work(house.centre()), 1000)
				_next()
		5:
			if _worker.building_site() == _houses[1]:
				_next()
			elif _time - _mark > 5.0:
				_check(false, "worker never started the second house")
				return _finish()
		6:  # A camp, then a house: the queue beats gathering for the camp.
			var second := _houses[1]
			while second.needs_work():
				second.work_block(second.next_block_to_work(second.centre()), 1000)
			_houses.clear()
			# Put the camp by the nearest wood, so there is wood to gather.
			var wood := _nearest_wood()
			_check(wood != null, "some wood on the map")
			if wood == null:
				return _finish()
			var tree_cell := NavGrid.cell_of(wood.position)
			var before := _last_building()
			for offset: Vector2i in [Vector2i(4, 0), Vector2i(-12, 0), Vector2i(0, 4), Vector2i(0, -12),
					Vector2i(8, 8), Vector2i(-16, -16), Vector2i(12, 0), Vector2i(-20, 0)]:
				_game.request_place(LUMBER_CAMP_ID, tree_cell + offset, _names, 0, Vector2i.ZERO, true)
				if _last_building() != before:
					break
			_houses.append(_last_building())
			_game.request_place(HOUSE_ID, Vector2i(72, 56), _names, 0, Vector2i.ZERO, true)
			_houses.append(_last_building())
			_check(_houses[0] is Camp and _houses[0] != _houses[1], "camp and house placed")
			_next()
		7:  # Finish the camp at once.
			if _worker.building_site() == _houses[0]:
				var camp := _houses[0]
				while camp.needs_work():
					camp.work_block(camp.next_block_to_work(camp.centre()), 1000)
				_next()
			elif _time - _mark > 10.0:
				_check(false, "worker never started the camp")
				return _finish()
		8:
			if _worker.building_site() == _houses[1]:
				_check(_queue.queued_count(_worker) == 0, "nothing left in the queue")
				_next()
			elif _time - _mark > 5.0:
				_check(false, "worker gathered instead of building the queued house (gathering: %s)"
						% _worker.is_gathering())
				return _finish()
		9:  # Not an order: ignored.
			var before: int = _game.units.get_child_count()
			_queue.request_enqueue(&"request_surrender", _names, [])
			_check(_game.units.get_child_count() == before, "surrender can't be queued")
			_check(not _worker.is_queued_for_deletion(), "units still there")
			return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _nearest_wood() -> ResourceNode:
	var best: ResourceNode = null
	for node: ResourceNode in _game.resources.get_children():
		if node.type == ResourceNode.Type.WOOD and (best == null
				or node.position.distance_to(_worker.position) < best.position.distance_to(_worker.position)):
			best = node
	return best


func _last_building() -> Building:
	return _game.buildings.get_child(_game.buildings.get_child_count() - 1) as Building


func _next() -> void:
	_phase += 1
	_mark = _time


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_order_queue: PASS")
	else:
		print("test_order_queue: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
