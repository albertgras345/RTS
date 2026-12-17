extends SceneTree
## Headless combat test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_combat.gd
## Exits with code 0 if every check passes, 1 otherwise.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
## Armour and shields make a duel of two default troops last ~10 s.
const MAX_FRAMES := 2400

var _world: Node2D
var _frames := 0
var _failures: PackedStringArray = []
var _a: Unit
var _b: Unit
var _far: Unit


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_a = _spawn(1, 0, Vector2(0, 0))
	_b = _spawn(2, 1, Vector2(100, 0))       # inside aggro range of _a
	_far = _spawn(2, 1, Vector2(2000, 2000)) # far away, must not be touched


func _spawn(peer: int, team: int, pos: Vector2) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	unit.owner_peer = peer
	unit.team = team
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(_delta: float) -> bool:
	_frames += 1
	var a_alive := is_instance_valid(_a)
	var b_alive := is_instance_valid(_b)
	if (a_alive and b_alive) and _frames < MAX_FRAMES:
		return false
	_check(not (a_alive and b_alive), "one of the two nearby enemies should die")
	_check(is_instance_valid(_far) and _far.hp == Unit.MAX_HP, "far unit must be untouched")
	var survivor := _a if a_alive else _b
	if survivor:
		_check(survivor.hp < Unit.MAX_HP, "survivor should have taken damage")
	_finish()
	return true


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("test_combat: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_combat: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
