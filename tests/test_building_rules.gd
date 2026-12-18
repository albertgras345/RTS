extends SceneTree
## Building rules test: hosts a match (no clients) and plays it fast.
## Run: godot --headless --path . -s tests/test_building_rules.gd
##  1. Door rotation: door_side LEFT puts the door in the left wall.
##     Buildings may touch each other but not overlap.
##  2. Placement: an enemy unit in the way blocks it; our own unit in the
##     way is fine and walks out of the footprint.
##  3. A house raises the worker cap by 2 (not the troop cap); half its blocks down stops it
##     working, repairs bring it back, 80% down destroys it and the cap
##     drops again.
##  4. A blueprint nobody has built falls at the first enemy hit.
##  5. A destroyed storage drops its goods on the ground; a cart told to
##     fetch them brings them to our other storage.
##  6. A storage replaces its dead cart 5 s later.

const HOUSE_ID := 5
const STORAGE_ID := 4
const TIME_SCALE := 4.0
const TIMEOUT := 90.0
const ENEMY := 99

var _game: Node
var _house: Building
var _store_a: Storage
var _store_b: Storage
var _own: Unit
var _enemy: Unit
var _cart: Cart
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _started := false
var _failures: PackedStringArray = []


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	if root.get_node("Network").host(17781) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			# 1. Rotation.
			var left := _game.place_building(1, HOUSE_ID, Vector2i(80, 60), Building.Side.LEFT) as Building
			_check(left != null and left.blocks()[left.door_index()] == Vector2i(80, 64), "door should be in the left wall")
			_check(_game.can_place(HOUSE_ID, Vector2i(88, 60), 1), "a building may touch another building")
			_check(not _game.can_place(HOUSE_ID, Vector2i(87, 60), 1), "buildings must not overlap")
			_game.request_remove(left.name)
			# 2. Placement: an enemy in the way blocks, our own unit doesn't.
			_enemy = _game._spawn_unit(_game.UNIT_SCENE, ENEMY, 3, NavGrid.centre_of(Vector2i(62, 42)))
			_check(not _game.can_place(HOUSE_ID, Vector2i(60, 40), 1), "an enemy unit should block placement")
			_enemy.position = NavGrid.centre_of(Vector2i(120, 80))
			for unit in _game.units.get_children():
				if unit.owner_peer == 1 and unit.can_equip():
					_own = unit
					break
			_own.position = NavGrid.centre_of(Vector2i(62, 42))
			_house = _game.place_building(1, HOUSE_ID, Vector2i(60, 40))
			_check(_house != null, "our own unit should not block placement")
			_next()
		1:
			if _time - _mark > 3.0:
				var area := Rect2(_house.position, Vector2(_house.size_cells) * NavGrid.CELL)
				_check(not area.has_point(_own.position), "our unit should have walked out")
				# 3. Population cap and damage states.
				var cap: int = _game.pop_cap_of(1, false)
				var troop_cap: int = _game.pop_cap_of(1, true)
				while _house.needs_work():
					_house.work_block(_house.next_block_to_work(_house.centre()), 1000)
				_check(_game.pop_cap_of(1, false) == cap + 2, "house should add 2 to the worker cap")
				_check(_game.pop_cap_of(1, true) == troop_cap, "house should not change the troop cap")
				var n := _house.blocks().size()
				for i in int(ceil(n * 0.5)):
					_house.damage_block(i, 10000)
				_check(not _house.is_working(), "half down: not working")
				_house.work_block(0, 10000)
				_check(_house.is_working(), "repaired: working again")
				for i in int(ceil(n * 0.8)):
					_house.damage_block(i, 10000)
				_check(_house.is_queued_for_deletion(), "80% down: destroyed")
				_mark_cap = cap
				_next()
		2:
			_check(_game.pop_cap_of(1, false) == _mark_cap, "cap drops back when the house is gone")
			# 4. Blueprint falls at the first hit.
			var plan: Building = _game.place_building(1, HOUSE_ID, Vector2i(60, 40))
			plan.damage_block(0, 1)
			_check(plan.is_queued_for_deletion(), "an empty blueprint falls at the first hit")
			# 5. Storages.
			_store_a = _game.place_building(1, STORAGE_ID, Vector2i(72, 44)) as Storage
			_store_b = _game.place_building(1, STORAGE_ID, Vector2i(100, 44)) as Storage
			for s: Building in [_store_a, _store_b]:
				while s.needs_work():
					s.work_block(s.next_block_to_work(s.centre()), 1000)
			_next()
		3:
			if _time - _mark > 3.0:
				_store_a.store(ResourceNode.Type.STONE, 30)
				var n := _store_a.blocks().size()
				for i in int(ceil(n * 0.8)):
					_store_a.damage_block(i, 100000)
				_next()
		4:
			var piles: Array = _game.piles.get_children()
			_check(piles.size() == 1 and piles[0].stored[ResourceNode.Type.STONE] == 30, "30 stone should be on the ground")
			for unit in _game.units.get_children():
				if unit is Cart and unit.home == _store_b:
					_cart = unit
					break
			if piles.size() == 1 and _cart:
				_game.request_pickup(PackedStringArray([_cart.name]), piles[0].name)
			_next()
		5:
			if _store_b.stored[ResourceNode.Type.STONE] == 30:
				# 6. Kill its carts (its own and the one that moved in): a new
				# one 5 s later.
				for unit in _game.units.get_children():
					if unit is Cart and unit.home == _store_b:
						unit.take_damage(100000, null)
				_next()
			elif _time - _mark > 30.0:
				_check(false, "the cart never brought the stone")
				return _finish()
		6:
			if _time - _mark > 4.0 and _time - _mark < 4.5:
				_check(_carts_of(_store_b) == 0, "no new cart before 5 s")
			elif _time - _mark > 6.0:
				_check(_carts_of(_store_b) == 1, "one new cart after 5 s, got %d" % _carts_of(_store_b))
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


var _mark_cap := 0


func _carts_of(storage: Storage) -> int:
	var n := 0
	for unit in _game.units.get_children():
		if unit is Cart and unit.home == storage and not unit.is_queued_for_deletion():
			n += 1
	return n


func _next() -> void:
	_phase += 1
	_mark = _time


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_building_rules: PASS")
	else:
		print("test_building_rules: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
