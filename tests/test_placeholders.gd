extends SceneTree
## Placeholder buildings test: hosts a match (no clients) on a free port.
## Run: godot --headless --path . -s tests/test_placeholders.gd
##  - the church and the forge are in the build menu list, after the stable
##  - each can be placed and built like any other building
##  - once finished they show their name and spawn nothing

const CHURCH_ID := 8
const FORGE_ID := 9
const WAIT := 3.0
const TIMEOUT := 30.0

var _game: Node
var _placed: Array[Building] = []
var _units_before := 0
var _time := 0.0
var _phase := 0
var _started := false
var _failures: PackedStringArray = []


func _setup() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	if root.get_node("Network").host(17781) != OK:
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
			_check(BuildingTypes.LIST[CHURCH_ID]["name"] == "Church", "church id moved")
			_check(BuildingTypes.LIST[FORGE_ID]["name"] == "Forge", "forge id moved")
			var spots: Array[Vector2i] = [Vector2i(60, 40), Vector2i(80, 40)]
			var ids: Array[int] = [CHURCH_ID, FORGE_ID]
			for i in ids.size():
				_game.request_place(ids[i], spots[i], PackedStringArray())
				var building := _game.buildings.get_child(_game.buildings.get_child_count() - 1) as Building
				_check(building != null and building.size_cells == BuildingTypes.size_of(ids[i]),
						"%s should be placed" % BuildingTypes.LIST[ids[i]]["name"])
				if building == null:
					return _finish()
				while building.needs_work():
					building.work_block(building.next_block_to_work(building.centre()), 1000)
				_placed.append(building)
			_check(_placed[0] is Church and _placed[1] is Forge, "wrong building classes")
			_units_before = _game.units.get_child_count()
			_phase = 1
		1:
			if _time > WAIT:
				for building in _placed:
					_check(building.is_complete, "%s should be finished" % building.label())
				_check(_placed[0].label() == "Church", "church label")
				_check(_placed[1].label() == "Forge", "forge label")
				_check(_game.units.get_child_count() == _units_before, "placeholders should spawn nothing")
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_placeholders: PASS")
	else:
		print("test_placeholders: FAIL: " + "; ".join(_failures))
	quit(0 if _failures.is_empty() else 1)
	return true
