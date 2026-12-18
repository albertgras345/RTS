extends SceneTree
## Debug menu and building prices test: hosts a match (no clients).
## Run: godot --headless --path . -s tests/test_debug_menu.gd
##  1. Every building type has a price.
##  2. "Free buildings" on (default): placing with an empty stock works.
##  3. Off: an empty stock can't place; after "give resources" it can, and
##     the price comes out of the stock and out of the storage.
##  4. "No population cap" lifts the caps.
##  5. "Finish my buildings" completes a blueprint.
##  6. "Spawn workers" adds 5 workers.
##  7. Timer scale 0.25: a house's villagers come after 1 s, not 4 s.

const HOUSE_ID := 5
const STORAGE_ID := 4
const TIME_SCALE := 4.0
const TIMEOUT := 30.0

var _game: Node
var _debug: Node
var _house: Building
var _start_workers := 0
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
	_debug = main.get_node("DebugMenu")
	var network := root.get_node("Network")
	if network.host(17781) != OK:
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
			_static_checks()
			_next()
		1:
			_start_workers = _workers()
			_debug.request_settings({"timer_scale": 0.25})
			_check(is_equal_approx(DebugSettings.timer_scale, 0.25), "timer scale set")
			_house = _place(HOUSE_ID, Vector2i(60, 40))
			_check(_house != null, "house placed")
			if _house == null:
				return _finish()
			_debug.request_finish_buildings()
			_check(_house.is_complete, "finish my buildings completes the house")
			_next()
		2:
			if _time - _mark < 0.8:
				_check(_workers() == _start_workers, "no villagers before 1 s")
			elif _time - _mark > 1.4:
				_check(_workers() == _start_workers + 2,
					"2 villagers after 1 s with timers x0.25, got %d" % (_workers() - _start_workers))
				_debug.request_spawn(false, Vector2(600, 400))
				_check(_workers() == _start_workers + 7, "spawn adds 5 workers")
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _static_checks() -> void:
	for id in BuildingTypes.LIST.size():
		_check(Prices.BUILDINGS.has(BuildingTypes.LIST[id]["name"]),
			"%s has a price" % BuildingTypes.LIST[id]["name"])
	_check(BuildingTypes.LIST[HOUSE_ID]["name"] == "House", "house id moved")
	_check(BuildingTypes.LIST[STORAGE_ID]["name"] == "Storage", "storage id moved")
	_check(Prices.text(Prices.of_building(STORAGE_ID)) == "Wood 100, Stone 50", "price text")

	# Paid (default): the starting stock pays, then nothing is left.
	_check(not DebugSettings.free_buildings, "free buildings off by default")
	_check(not DebugSettings.free_upgrades, "free upgrades off by default")
	_check(_game.stock_of(1) == Prices.starting_stock(), "players start with the starting stock")
	_game._stock[1] = PackedInt32Array([100, 50, 0, 0])  # Exactly one storage.
	var storage := _place(STORAGE_ID, Vector2i(60, 60)) as Storage
	_check(storage != null, "storage paid from the stock")
	_check(_place(STORAGE_ID, Vector2i(90, 60)) == null, "can't place without stock")

	# Free: no stock needed.
	_debug.request_settings({"free_buildings": true})
	_check(_place(0, Vector2i(60, 90)) != null, "free camp placed with an empty stock")
	_debug.request_settings({"free_buildings": false})

	# Give, then pay; the price also leaves the storage.
	_debug.request_give(1000)
	_check(_game.stock_of(1)[0] == 1000, "give resources adds 1000 wood")
	if storage:
		var s := PackedInt32Array([500, 500, 0, 0])
		storage.stored = s
	_check(_place(STORAGE_ID, Vector2i(90, 60)) != null, "can place after give")
	var stock: PackedInt32Array = _game.stock_of(1)
	_check(stock[0] == 900 and stock[1] == 950, "storage price paid, stock %s" % stock)
	if storage:
		_check(storage.stored[0] == 400 and storage.stored[1] == 450, "price taken out of the storage")

	# Walls cost per block; units have prices.
	var wall := BuildingTypes.wall_id()
	var four := Vector2i(4 * StoneWall.BLOCK, StoneWall.THICKNESS)
	_check(Prices.of_building(wall, four)[1] == 4 * Prices.of_building(wall, Vector2i(StoneWall.BLOCK, StoneWall.THICKNESS))[1],
		"a 4-block wall costs 4 blocks")
	_check(Prices.of_unit("Troop")[ResourceNode.Type.FOOD] > 0, "troops cost food")

	# Population caps.
	_debug.request_settings({"no_pop_cap": true})
	_check(_game.pop_cap_of(1, true) > 1000, "no pop cap lifts the troop cap")
	_debug.request_settings({"no_pop_cap": false})
	_check(_game.pop_cap_of(1, true) == 5, "troop cap back to 5")


func _place(type_id: int, origin: Vector2i) -> Building:
	var before: int = _game.buildings.get_child_count()
	_game.request_place(type_id, origin, PackedStringArray())
	if _game.buildings.get_child_count() == before:
		return null
	return _game.buildings.get_child(_game.buildings.get_child_count() - 1) as Building


func _next() -> void:
	_phase += 1
	_mark = _time


func _workers() -> int:
	var n := 0
	for unit in _game.units.get_children():
		if unit is Worker and not unit.is_queued_for_deletion():
			n += 1
	return n


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_debug_menu: PASS")
	else:
		print("test_debug_menu: FAIL: " + "; ".join(_failures))
	DebugSettings.reset()
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
