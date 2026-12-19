extends SceneTree
## Rally point test: hosts a match (no clients) on a free port and plays it fast.
## Run: godot --headless --path . -s tests/test_rally.gd
##  1. A right click on the house itself leaves it without a rally point.
##  2. Villagers from a house with a rally point walk to it.
##  3. Troops from a barracks with a rally point walk to it.
##  4. A horse from a stable with a rally point walks to it.
##  5. A storage (makes no units) ignores rally requests.

const HOUSE_ID := 5
const BARRACKS_ID := 6
const STABLE_ID := 7
const STORAGE_ID := 4
const TIME_SCALE := 4.0
const TIMEOUT := 90.0
## How close to the rally point a unit must end up (px).
const NEAR := 48.0

var _game: Node
var _house: Building
var _barracks: Building
var _stable: Building
var _storage: Building
var _house_rally := Vector2.ZERO
var _barracks_rally := Vector2.ZERO
var _stable_rally := Vector2.ZERO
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
	if root.get_node("Network").host(17790) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	DebugSettings.free_buildings = true  # Not about costs (see test_debug_menu).


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			_check(BuildingTypes.LIST[HOUSE_ID]["name"] == "House", "house id moved")
			_check(BuildingTypes.LIST[BARRACKS_ID]["name"] == "Barracks", "barracks id moved")
			_check(BuildingTypes.LIST[STABLE_ID]["name"] == "Stable", "stable id moved")
			_check(BuildingTypes.LIST[STORAGE_ID]["name"] == "Storage", "storage id moved")
			_house = _place(HOUSE_ID, Vector2i(60, 40))
			_barracks = _place(BARRACKS_ID, Vector2i(60, 54))
			_stable = _place(STABLE_ID, Vector2i(80, 54))
			_storage = _place(STORAGE_ID, Vector2i(80, 36))
			if _house == null or _barracks == null or _stable == null or _storage == null:
				_check(false, "buildings should be placed")
				return _finish()
			# A click on the house itself: no rally point.
			_game.request_rally(_house.name, _house.centre())
			_check(_house.rally_point == Vector2.INF, "a click on the building should clear the rally point")
			_house_rally = NavGrid.centre_of(Vector2i(48, 36))
			_barracks_rally = NavGrid.centre_of(Vector2i(48, 60))
			_stable_rally = NavGrid.centre_of(Vector2i(100, 60))
			_game.request_rally(_house.name, _house_rally)
			_game.request_rally(_barracks.name, _barracks_rally)
			_game.request_rally(_stable.name, _stable_rally)
			_check(_house.rally_point == _house_rally, "house should keep its rally point")
			_game.request_rally(_storage.name, NavGrid.centre_of(Vector2i(100, 36)))
			_check(_storage.rally_point == Vector2.INF, "storage should not take a rally point")
			for building in [_house, _barracks, _stable]:
				while building.needs_work():
					building.work_block(building.next_block_to_work(building.centre()), 1000)
			_next()
		1:
			# Houses and barracks fill after 4 s, the stable breeds at 8 s.
			# Checked before the third horse (24 s), which would still be walking.
			if _time - _mark > 21.0:
				var villagers := _made_by(_house)
				var troops := _made_by(_barracks)
				var horses := _made_by(_stable)
				_check(villagers.size() == 2, "2 villagers, got %d" % villagers.size())
				_check(not troops.is_empty(), "barracks should make troops")
				_check(not horses.is_empty(), "stable should breed a horse")
				for unit in villagers:
					_check(unit.position.distance_to(_house_rally) <= NEAR, "villager should reach the rally point")
				for unit in troops:
					_check(unit.position.distance_to(_barracks_rally) <= NEAR * 1.5, "troop should reach the rally point")
				for unit in horses:
					_check(unit.position.distance_to(_stable_rally) <= NEAR, "horse should reach the rally point")
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _place(type_id: int, origin: Vector2i) -> Building:
	var count: int = _game.buildings.get_child_count()
	_game.request_place(type_id, origin, PackedStringArray())
	if _game.buildings.get_child_count() == count:
		return null
	return _game.buildings.get_child(count) as Building


## Units spawned by `building` (houses and barracks tag them with "home";
## the stable tags its horses the same way).
func _made_by(building: Building) -> Array:
	var list := []
	for unit in _game.units.get_children():
		if unit.has_meta("home") and unit.get_meta("home") == building and not unit.is_queued_for_deletion():
			list.append(unit)
	return list


func _next() -> void:
	_phase += 1
	_mark = _time


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_rally: PASS")
	else:
		print("test_rally: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
