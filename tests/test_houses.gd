extends SceneTree
## House test: hosts a match (no clients) on a free port and plays it fast.
## Run: godot --headless --path . -s tests/test_houses.gd
##  1. A finished house adds 2 villagers, 4 s later (not before).
##  2. A house villager that dies comes back 15 s later (not before).
##  3. A starting villager that dies does not come back.

const HOUSE_ID := 5
const TIME_SCALE := 4.0
const TIMEOUT := 60.0

var _game: Node
var _house: House
var _start_workers := 0
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _failures: PackedStringArray = []
var _started := false


## Autoloads (Network) only exist once the tree runs, so set up on the
## first frame and load the scene then.
func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	var network := root.get_node("Network")
	if network.host(17777) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta  # Scaled game time.
	match _phase:
		0:
			_start_workers = _workers()
			_check(BuildingTypes.LIST[HOUSE_ID]["name"] == "House", "house id moved")
			_game.request_place(HOUSE_ID, Vector2i(30, 20), PackedStringArray())
			_house = _game.buildings.get_child(_game.buildings.get_child_count() - 1) as House
			_check(_house != null, "house should be placed")
			if _house == null:
				return _finish()
			_next()
		1:  # Finish the house at once.
			while _house.needs_work():
				_house.work_block(_house.next_block_to_work(_house.centre()), 1000)
			_next()
		2:
			if _time - _mark < 3.5:
				_check(_workers() == _start_workers, "no villagers before 4 s")
			elif _time - _mark > 4.5:
				_check(_workers() == _start_workers + 2, "2 villagers after 4 s, got %d" % (_workers() - _start_workers))
				_kill(_house_worker())
				_kill(_starting_worker())
				_next()
		3:
			if _time - _mark < 14.0:
				_check(_workers() == _start_workers, "dead villagers stay dead before 15 s")
			elif _time - _mark > 16.0:
				_check(_workers() == _start_workers + 1, "only the house villager comes back, got %d" % (_workers() - _start_workers))
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _next() -> void:
	_phase += 1
	_mark = _time


func _workers() -> int:
	var n := 0
	for unit in _game.units.get_children():
		if unit is Worker and not unit.is_queued_for_deletion():
			n += 1
	return n


func _house_worker() -> Unit:
	for unit in _game.units.get_children():
		if unit is Worker and unit.has_meta("home"):
			return unit
	return null


func _starting_worker() -> Unit:
	for unit in _game.units.get_children():
		if unit is Worker and not unit.has_meta("home"):
			return unit
	return null


func _kill(unit: Unit) -> void:
	_check(unit != null, "a worker to kill")
	if unit:
		unit.take_damage(10000, null)


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_houses: PASS")
	else:
		print("test_houses: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
