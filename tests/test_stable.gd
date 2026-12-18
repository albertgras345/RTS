extends SceneTree
## Stable test: hosts a match (no clients) on a free port and plays it fast.
## Run: godot --headless --path . -s tests/test_stable.gd
##  1. A finished stable breeds one horse every 8 s and stops at 5.
##  2. A troop ordered onto a horse walks there and mounts it: the horse is
##     used up, the troop is mounted and faster.
##  3. With 4 riderless horses left, the stable breeds again.

const STABLE_ID := 7
const TIME_SCALE := 4.0
const TIMEOUT := 120.0

var _game: Node
var _stable: Stable
var _troop: Unit
var _foot_speed := 0.0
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
	if root.get_node("Network").host(17779) != OK:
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
			_check(BuildingTypes.LIST[STABLE_ID]["name"] == "Stable", "stable id moved")
			_game.request_place(STABLE_ID, Vector2i(30, 20), PackedStringArray())
			_stable = _game.buildings.get_child(_game.buildings.get_child_count() - 1) as Stable
			_check(_stable != null, "stable should be placed")
			if _stable == null:
				return _finish()
			while _stable.needs_work():
				_stable.work_block(_stable.next_block_to_work(_stable.centre()), 1000)
			_next()
		1:
			var t := _time - _mark
			if t > 6.0 and t < 7.0:
				_check(_horses().size() == 0, "no horse before 8 s")
			elif t > 8.8 and t < 9.5:
				_check(_horses().size() == 1, "1 horse after 8 s, got %d" % _horses().size())
			elif t > 50.0:
				_check(_horses().size() == 5, "stops at 5 horses, got %d" % _horses().size())
				for unit in _game.units.get_children():
					if unit.can_mount() and not unit.is_queued_for_deletion():
						_troop = unit
						break
				_foot_speed = _troop.speed()
				_game.request_mount(PackedStringArray([_troop.name]), _horses()[0].name)
				_next()
		2:
			if is_instance_valid(_troop) and _troop.mounted:
				_check(_horses().size() == 4, "the mounted horse is used up, got %d" % _horses().size())
				_check(_troop.speed() > _foot_speed, "mounted troop should be faster")
				_next()
			elif _time - _mark > 20.0:
				_check(false, "troop never mounted")
				return _finish()
		3:
			if _time - _mark > 9.0:
				_check(_horses().size() == 5, "breeds again below 5, got %d" % _horses().size())
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _next() -> void:
	_phase += 1
	_mark = _time


func _horses() -> Array:
	var list := []
	for unit in _game.units.get_children():
		if unit is Horse and not unit.is_queued_for_deletion():
			list.append(unit)
	return list


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_stable: PASS")
	else:
		print("test_stable: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
