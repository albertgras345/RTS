extends SceneTree
## Cancel / demolish test: hosts a match (no clients) and plays it fast.
## Run: godot --headless --path . -s tests/test_demolish.gd
##  1. Cancelling a half-built camp removes it and frees its cells; the
##     worker building it just stops.
##  2. Demolishing a storage removes what it held from the stock, and its
##     cart moves to another storage of ours.

const CAMP_ID := 0
const STORAGE_ID := 4
const TIME_SCALE := 4.0
const TIMEOUT := 60.0

var _game: Node
var _camp: Building
var _storage_a: Storage
var _storage_b: Storage
var _worker: Worker
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _started := false
var _cell := Vector2i.ZERO
var _failures: PackedStringArray = []


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	if root.get_node("Network").host(17780) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	DebugSettings.free_buildings = true  # Not about costs (see test_debug_menu).
	_game._stock[1] = PackedInt32Array([0, 0, 0, 0])  # No starting stock: only the storages count.


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			for unit in _game.units.get_children():
				if unit is Worker:
					_worker = unit
					break
			_camp = _place(CAMP_ID, Vector2i(60, 40), PackedStringArray([_worker.name]))
			_camp.work_block(0, 1000)  # Half built: one block up.
			_check(not _nav().is_walkable(_camp.blocks()[0], 1), "a standing block blocks its cell")
			_next()
		1:
			if _time - _mark > 1.0:
				_cell = _camp.blocks()[0]
				_game.request_remove(_camp.name)
				_next()
		2:  # The next frame: it is gone.
			_check(not is_instance_valid(_camp), "cancelled camp should be gone")
			_check(_nav().is_walkable(_cell, 1), "its cells should be free again")
			_storage_a = _place(STORAGE_ID, Vector2i(72, 44), PackedStringArray()) as Storage
			_storage_b = _place(STORAGE_ID, Vector2i(100, 44), PackedStringArray()) as Storage
			for s: Building in [_storage_a, _storage_b]:
				while s.needs_work():
					s.work_block(s.next_block_to_work(s.centre()), 1000)
			_next()
		3:
			if _time - _mark > 3.0:  # Carts have arrived (2 s).
				_storage_a.store(ResourceNode.Type.WOOD, 50)
				_check(_stock()[ResourceNode.Type.WOOD] == 50, "stock should count the storage")
				_check(_worker.is_inside_tree(), "the worker survives the cancel")
				_next()
		4:
			var cart := _cart_of(_storage_a)
			_check(cart != null, "storage A should have a cart")
			_game.request_remove(_storage_a.name)
			_next()
		5:
			_check(not is_instance_valid(_storage_a), "demolished storage should be gone")
			_check(_stock()[ResourceNode.Type.WOOD] == 0, "its wood no longer counts, got %d" % _stock()[ResourceNode.Type.WOOD])
			_next()
		6:
			if _time - _mark > 2.0:
				var homes := 0
				for unit in _game.units.get_children():
					if unit is Cart and unit.home == _storage_b:
						homes += 1
				_check(homes == 2, "both carts should now belong to storage B, got %d" % homes)
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _place(id: int, origin: Vector2i, names: PackedStringArray) -> Building:
	_game.request_place(id, origin, names)
	var b: Building = _game.buildings.get_child(_game.buildings.get_child_count() - 1)
	_check(b != null and b.origin_cell() == origin, "building %d should be placed" % id)
	return b


func _cart_of(storage: Storage) -> Cart:
	for unit in _game.units.get_children():
		if unit is Cart and unit.home == storage:
			return unit
	return null


func _stock() -> PackedInt32Array:
	return _game._stock[1]


func _nav() -> NavGrid:
	return root.get_tree().get_first_node_in_group("nav_grid") as NavGrid


func _next() -> void:
	_phase += 1
	_mark = _time


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_demolish: PASS")
	else:
		print("test_demolish: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
