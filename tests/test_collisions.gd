extends SceneTree
## Headless collision test: who pushes whom. No network (offline peer =
## server). Run: godot --headless --path . -s tests/test_collisions.gd
## Exits with code 0 if every check passes, 1 otherwise. Three scenarios,
## far enough apart not to see each other:
## A: two allies walk head-on through each other: both arrive, and neither
##    is pushed off its straight line.
## B: an ally walks straight through an archer standing in its way: the
##    archer isn't moved.
## C: a troop stands in a one-cell gap in a wall and an enemy walks at it.
##    The troop goes out to meet it (idle troops chase what comes near),
##    but the enemy never gets past it nor through the gap, and the troop
##    is never pushed back.
## Rows are cell centres (y = 108, 300): paths run through cell centres.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield
const TEST_TIME := 4.0
## How far (px) a walking unit may drift off its line, or a standing one move.
const MAX_DRIFT := 2.0
## The wall in C: one column of cells with a single open cell.
const WALL_X := 40
const WALL_ROWS := Vector2i(25, 35)
const GAP_ROW := 30

var _world: Node2D
var _nav: NavGrid
var _time := 0.0
var _ordered := false
var _failures: PackedStringArray = []

var _a_left: Unit
var _a_right: Unit
var _a_max_drift := 0.0

var _b_archer: Unit
var _b_archer_start := Vector2.ZERO
var _b_walker: Unit
var _b_max_archer_moved := 0.0

var _c_holder: Unit
var _c_holder_start := Vector2.ZERO
var _c_enemy: Unit
var _c_max_pushed_back := 0.0
var _c_enemy_max_x := -INF
var _c_enemy_passed := false


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_nav = NavGrid.new()
	_world.add_child(_nav)
	for row in range(WALL_ROWS.x, WALL_ROWS.y + 1):
		if row != GAP_ROW:
			_nav.set_block(Vector2i(WALL_X, row), NavGrid.Block.WALL, 0)

	_a_left = _spawn(1, Vector2(100, 108), W.NONE, A.NONE)
	_a_right = _spawn(1, Vector2(400, 108), W.NONE, A.NONE)

	_b_archer = _spawn(1, Vector2(250, 300), W.BOW, A.HARDENED_LEATHER)
	_b_archer_start = _b_archer.position
	_b_walker = _spawn(1, Vector2(100, 300), W.NONE, A.NONE)

	_c_holder = _spawn(1, NavGrid.centre_of(Vector2i(WALL_X, GAP_ROW)), W.SWORD, A.MAIL)
	_c_holder_start = _c_holder.position
	_c_enemy = _spawn(2, _c_holder_start - Vector2(170, 0), W.NONE, A.NONE)
	for unit: Unit in [_c_holder, _c_enemy]:
		unit.hp = 1000000  # Must outlive the test.


func _spawn(peer: int, pos: Vector2, weapon: Equipment.Weapon, armor: Equipment.Armor) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	unit.equip(weapon, armor, S.NONE)
	unit.owner_peer = peer
	unit.team = 0 if peer == 1 else 1
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(delta: float) -> bool:
	_time += delta
	if not _ordered:
		# Orders given here, not in _initialize: _ready() resets unit state.
		_ordered = true
		_a_left.command_move(Vector2(400, 108))
		_a_right.command_move(Vector2(100, 108))
		_b_walker.command_move(Vector2(400, 300))
		_c_enemy.command_move(_c_holder_start + Vector2(180, 0))
		return false

	for unit: Unit in [_a_left, _a_right]:
		_a_max_drift = maxf(_a_max_drift, absf(unit.position.y - 108.0))
	_b_max_archer_moved = maxf(_b_max_archer_moved, _b_archer.position.distance_to(_b_archer_start))
	_c_max_pushed_back = maxf(_c_max_pushed_back, _c_holder.position.x - _c_holder_start.x)
	_c_enemy_max_x = maxf(_c_enemy_max_x, _c_enemy.position.x)
	if _c_enemy.position.x > _c_holder.position.x - (_c_holder.radius() + _c_enemy.radius()) * 0.5:
		_c_enemy_passed = true
	if _time < TEST_TIME:
		return false

	_check(_a_left.position.distance_to(Vector2(400, 108)) < 6.0
			and _a_right.position.distance_to(Vector2(100, 108)) < 6.0,
			"A: both allies should arrive (at %s and %s)" % [_a_left.position, _a_right.position])
	_check(_a_max_drift <= MAX_DRIFT, "A: allies walking through each other were pushed %.1f px off their line" % _a_max_drift)
	_check(_b_walker.position.distance_to(Vector2(400, 300)) < 6.0, "B: the walker should arrive (at %s)" % _b_walker.position)
	_check(_b_max_archer_moved <= MAX_DRIFT, "B: an ally walking past moved the archer %.1f px" % _b_max_archer_moved)
	_check(not _c_enemy_passed, "C: the enemy got past the troop")
	_check(_c_enemy_max_x < WALL_X * NavGrid.CELL,
			"C: the enemy got into the gap (reached x %.0f)" % _c_enemy_max_x)
	_check(_c_max_pushed_back <= MAX_DRIFT, "C: the troop was pushed back %.1f px" % _c_max_pushed_back)
	if _failures.is_empty():
		print("test_collisions: PASS")
	else:
		for f in _failures:
			printerr("test_collisions: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
