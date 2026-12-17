extends SceneTree
## Headless archer test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_archer.gd
## Exits with code 0 if every check passes, 1 otherwise.
##
## A: an archer shoots an enemy worker from range without walking up to it.
## B: an archer hits a charging soldier before the soldier reaches melee range.

const ARCHER_SCENE := preload("res://scenes/units/archer.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const MAX_FRAMES := 1800
## Scenarios are placed far apart so they can't see each other.
const B_ORIGIN := Vector2(5000, 5000)

var _world: Node2D
var _frames := 0
var _failures: PackedStringArray = []

var _archer_a: Archer
var _worker: Worker
var _archer_a_start := Vector2.ZERO
var _archer_a_max_drift := 0.0

var _archer_b: Archer
var _soldier: Unit
var _soldier_first_hit_dist := -1.0


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_archer_a = _spawn(ARCHER_SCENE, 1, 0, Vector2.ZERO)
	_archer_a_start = _archer_a.position
	_worker = _spawn(WORKER_SCENE, 2, 1, Vector2(150, 0))

	_archer_b = _spawn(ARCHER_SCENE, 1, 0, B_ORIGIN)
	_soldier = _spawn(UNIT_SCENE, 2, 1, B_ORIGIN + Vector2(200, 0))


func _spawn(scene: PackedScene, peer: int, team: int, pos: Vector2) -> Unit:
	var unit: Unit = scene.instantiate()
	unit.owner_peer = peer
	unit.team = team
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(_delta: float) -> bool:
	_frames += 1
	if is_instance_valid(_archer_a):
		_archer_a_max_drift = maxf(_archer_a_max_drift, _archer_a.position.distance_to(_archer_a_start))
	if _soldier_first_hit_dist < 0.0 and is_instance_valid(_soldier) and is_instance_valid(_archer_b) \
			and _soldier.hp < _soldier.max_hp():
		_soldier_first_hit_dist = _soldier.position.distance_to(_archer_b.position)

	var a_done := not is_instance_valid(_worker)
	var b_done := _soldier_first_hit_dist >= 0.0
	if not (a_done and b_done) and _frames < MAX_FRAMES:
		return false

	_check(a_done, "archer should kill the worker it can reach from range")
	_check(_archer_a_max_drift < 5.0,
			"archer should shoot from where it stands (drifted %.1f px)" % _archer_a_max_drift)
	_check(b_done, "archer should hit the soldier")
	_check(_soldier_first_hit_dist > Unit.ATTACK_RANGE,
			"first arrow should land before melee range (hit at %.1f px)" % _soldier_first_hit_dist)
	_finish()
	return true


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("test_archer: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_archer: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
