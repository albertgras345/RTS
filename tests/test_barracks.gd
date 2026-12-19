extends SceneTree
## Barracks test: hosts a match (no clients) on a free port and plays it fast.
## Run: godot --headless --path . -s tests/test_barracks.gd
##  1. A finished barracks adds 5 troops 4 s later (not before), with no
##     weapon, armour or shield.
##  2. A barracks troop that dies is replaced 10 s later (not before).
##  3. Troops have their own cap: after demolishing it, losing a villager
##     and rebuilding it, the barracks makes nothing (its old 5 still live).

const BARRACKS_ID := 6
const TIME_SCALE := 4.0
const TIMEOUT := 60.0

var _game: Node
var _house: Barracks
var _start_workers := 0
var _killed_weapon := -1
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
	if network.host(17778) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	DebugSettings.free_buildings = true  # Not about costs (see test_debug_menu).


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta  # Scaled game time.
	match _phase:
		0:
			_start_workers = _workers()
			_check(BuildingTypes.LIST[BARRACKS_ID]["name"] == "Barracks", "barracks id moved")
			_game.request_place(BARRACKS_ID, Vector2i(60, 40), PackedStringArray())
			_house = _game.buildings.get_child(_game.buildings.get_child_count() - 1) as Barracks
			_check(_house != null, "barracks should be placed")
			if _house == null:
				return _finish()
			_next()
		1:  # Finish the house at once.
			while _house.needs_work():
				_house.work_block(_house.next_block_to_work(_house.centre()), 1000)
			_next()
		2:
			if _time - _mark < 3.5:
				_check(_workers() == _start_workers, "no troops before 4 s")
			elif _time - _mark > 4.5:
				_check(_workers() == _start_workers + 5, "5 troops after 4 s, got %d" % (_workers() - _start_workers))
				var counts := _weapons()
				_check(counts == [5, 0, 0, 0], "5 unarmed troops, got %s" % str(counts))
				_check(_naked(), "no armour or shield")
				var victim := _house_worker()
				_killed_weapon = victim.weapon if victim else -1
				_kill(victim)
				_next()
		3:
			if _time - _mark < 9.0:
				_check(_workers() == _start_workers + 4, "dead troop stays dead before 10 s")
			elif _time - _mark > 11.0:
				_check(_workers() == _start_workers + 5, "troop replaced after 10 s, got %d" % (_workers() - _start_workers))
				_check(_weapons() == [5, 0, 0, 0] and _naked(), "replacement is unarmed too, got %s" % str(_weapons()))
				# 3. Separate caps: demolish, lose a villager, rebuild. The
				# troop cap is full, so no troop takes the villager's room.
				_game.request_remove(_house.name)
				for unit in _game.units.get_children():
					if unit is Worker:
						unit.take_damage(100000, null)
						break
				_next()
		4:
			_house = _game.place_building(1, BARRACKS_ID, Vector2i(88, 40)) as Barracks
			while _house.needs_work():
				_house.work_block(_house.next_block_to_work(_house.centre()), 1000)
			_next()
		5:
			if _time - _mark > 6.0:
				_check(_workers() == _start_workers + 5, "rebuilt barracks at the troop cap makes nothing, got %d" % (_workers() - _start_workers))
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _next() -> void:
	_phase += 1
	_mark = _time


## Troops (not workers or carts) of player 1 that are alive.
func _workers() -> int:
	return _troops().size()


func _troops() -> Array:
	var list := []
	for unit in _game.units.get_children():
		if not (unit is Worker or unit is Cart) and not unit.is_queued_for_deletion():
			list.append(unit)
	return list


## Barracks troops per Equipment.Weapon.
func _weapons() -> Array:
	var counts := [0, 0, 0, 0]
	for unit in _troops():
		if unit.has_meta("home"):
			counts[unit.weapon] += 1
	return counts


func _house_worker() -> Unit:
	for unit in _game.units.get_children():
		if not (unit is Worker or unit is Cart) and unit.has_meta("home") and not unit.is_queued_for_deletion():
			return unit
	return null


func _kill(unit: Unit) -> void:
	_check(unit != null, "a worker to kill")
	if unit:
		unit.take_damage(10000, null)


func _naked() -> bool:
	for unit in _troops():
		if unit.has_meta("home") and (unit.armor != Equipment.Armor.NONE or unit.shield != Equipment.Shield.NONE):
			return false
	return true


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_barracks: PASS")
	else:
		print("test_barracks: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
