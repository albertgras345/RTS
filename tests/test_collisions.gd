extends SceneTree
## Headless collision test: who pushes whom. No network (offline peer =
## server). Run: godot --headless --path . -s tests/test_collisions.gd
## Exits with code 0 if every check passes, 1 otherwise. Five scenarios,
## far enough apart not to see each other:
## A: two allies walk head-on through each other: both arrive, and neither
##    is pushed off its straight line.
## B: an ally walks straight through an archer standing in its way: the
##    archer isn't moved.
## C: a troop stands in a one-cell gap in a wall and an enemy walks at it.
##    The troop goes out to meet it (idle troops chase what comes near),
##    but the enemy never gets past it nor through the gap, and the troop
##    is never pushed back.
## D: eight swordsmen on one target each get their own spot round it, and
##    once they're in place the spots and the swordsmen stay still.
## E: in a crowd of 100 troops, each pushing check only looks at a few
##    units close by, not all of them.
## Rows are cell centres (y = 102, 294): paths run through cell centres.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield
const TEST_TIME := 5.0
## How far (px) a walking unit may drift off its line, or a standing one move.
const MAX_DRIFT := 2.0
## The wall in C: one column of wall blocks (Building.WALL_BLOCK cells
## square) with a single open block. In cells: the block's first column/row.
const WALL_X := 80
const WALL_ROWS := Vector2i(50, 70)
const GAP_ROW := 60
## D: when to start watching the attackers, and how still they must be.
const SETTLE_TIME := 4.0
const MAX_SPOT_MOVE := 1.0
## E: most units a pushing check may look at, on average.
const MAX_NEIGHBOURS := 25.0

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

var _d_target: Unit
var _d_attackers: Array[Unit] = []
var _d_spots: Array[Vector2] = []
var _d_places: Array[Vector2] = []
var _d_max_spot_move := 0.0
var _d_max_moved := 0.0
var _d_min_apart := INF

var _e_crowd: Array[Unit] = []
var _e_neighbours := -1.0
var _e_ms := 0.0


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_nav = NavGrid.new()
	_world.add_child(_nav)
	for row in range(WALL_ROWS.x, WALL_ROWS.y + Building.WALL_BLOCK):
		if row < GAP_ROW or row >= GAP_ROW + Building.WALL_BLOCK:
			for dx in Building.WALL_BLOCK:
				_nav.set_block(Vector2i(WALL_X + dx, row), NavGrid.Block.WALL, 0)

	_a_left = _spawn(1, Vector2(100, 102), W.NONE, A.NONE)
	_a_right = _spawn(1, Vector2(400, 102), W.NONE, A.NONE)

	_b_archer = _spawn(1, Vector2(250, 294), W.BOW, A.HARDENED_LEATHER)
	_b_archer_start = _b_archer.position
	_b_walker = _spawn(1, Vector2(100, 294), W.NONE, A.NONE)

	_c_holder = _spawn(1, Vector2(WALL_X, GAP_ROW) * NavGrid.CELL + Vector2.ONE * NavGrid.CELL * Building.WALL_BLOCK / 2.0, W.SWORD, A.MAIL)
	_c_holder_start = _c_holder.position
	_c_enemy = _spawn(2, _c_holder_start - Vector2(170, 0), W.NONE, A.NONE)
	for unit: Unit in [_c_holder, _c_enemy]:
		unit.hp = 1000000  # Must outlive the test.

	_d_target = _spawn(2, Vector2(1600, 204), W.NONE, A.MAIL)
	_d_target.hp = 1000000
	for i in 8:
		var attacker := _spawn(1, Vector2(1450, 99 + i * 30), W.SWORD, A.MAIL)
		attacker.hp = 1000000
		_d_attackers.append(attacker)

	for i in 100:
		@warning_ignore("integer_division")
		_e_crowd.append(_spawn(1, Vector2(1350 + (i % 10) * 30, 700 + (i / 10) * 30), W.NONE, A.NONE))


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
		_a_left.command_move(Vector2(400, 102))
		_a_right.command_move(Vector2(100, 102))
		_b_walker.command_move(Vector2(400, 294))
		_c_enemy.command_move(_c_holder_start + Vector2(180, 0))
		for attacker in _d_attackers:
			attacker.command_attack(_d_target)
		_check_crowd()
		return false

	for unit: Unit in [_a_left, _a_right]:
		_a_max_drift = maxf(_a_max_drift, absf(unit.position.y - 102.0))
	_b_max_archer_moved = maxf(_b_max_archer_moved, _b_archer.position.distance_to(_b_archer_start))
	_c_max_pushed_back = maxf(_c_max_pushed_back, _c_holder.position.x - _c_holder_start.x)
	_c_enemy_max_x = maxf(_c_enemy_max_x, _c_enemy.position.x)
	if _c_enemy.position.x > _c_holder.position.x - (_c_holder.radius() + _c_enemy.radius()) * 0.5:
		_c_enemy_passed = true
	_watch_surround()
	if _time < TEST_TIME:
		return false

	_check(_a_left.position.distance_to(Vector2(400, 102)) < 6.0
			and _a_right.position.distance_to(Vector2(100, 102)) < 6.0,
			"A: both allies should arrive (at %s and %s)" % [_a_left.position, _a_right.position])
	_check(_a_max_drift <= MAX_DRIFT, "A: allies walking through each other were pushed %.1f px off their line" % _a_max_drift)
	_check(_b_walker.position.distance_to(Vector2(400, 294)) < 6.0, "B: the walker should arrive (at %s)" % _b_walker.position)
	_check(_b_max_archer_moved <= MAX_DRIFT, "B: an ally walking past moved the archer %.1f px" % _b_max_archer_moved)
	_check(not _c_enemy_passed, "C: the enemy got past the troop")
	_check(_c_enemy_max_x < WALL_X * NavGrid.CELL,
			"C: the enemy got into the gap (reached x %.0f)" % _c_enemy_max_x)
	_check(_c_max_pushed_back <= MAX_DRIFT, "C: the troop was pushed back %.1f px" % _c_max_pushed_back)
	_check(not _d_spots.is_empty(), "D: never watched the attackers")
	_check(_d_max_spot_move <= MAX_SPOT_MOVE, "D: spots round the target moved %.1f px while nothing moved" % _d_max_spot_move)
	_check(_d_max_moved <= MAX_DRIFT, "D: attackers in place still moved %.1f px" % _d_max_moved)
	_check(_d_min_apart >= Unit.RADIUS * 1.5, "D: two attackers got spots %.1f px apart" % _d_min_apart)
	_check(_e_neighbours >= 0.0 and _e_neighbours <= MAX_NEIGHBOURS,
			"E: each pushing check looked at %.1f units on average" % _e_neighbours)
	print("test_collisions: pushing apart 100 troops took %.2f ms" % _e_ms)
	if _failures.is_empty():
		print("test_collisions: PASS")
	else:
		for f in _failures:
			printerr("test_collisions: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


## D: from SETTLE_TIME on, the attackers' spots (and the attackers) stay put.
func _watch_surround() -> void:
	if _time < SETTLE_TIME:
		return
	var first := _d_spots.is_empty()
	for i in _d_attackers.size():
		var attacker := _d_attackers[i]
		var spot := TacticalAI.fighting_position(attacker, _d_target)
		if first:
			_d_spots.append(spot)
			_d_places.append(attacker.position)
		else:
			_d_max_spot_move = maxf(_d_max_spot_move, spot.distance_to(_d_spots[i]))
			_d_max_moved = maxf(_d_max_moved, attacker.position.distance_to(_d_places[i]))
	if first:
		for i in _d_spots.size():
			for j in range(i + 1, _d_spots.size()):
				_d_min_apart = minf(_d_min_apart, _d_spots[i].distance_to(_d_spots[j]))


## E: how many units each pushing check looks at, and how long pushing the
## whole crowd apart takes.
func _check_crowd() -> void:
	var tree := root.get_tree()
	var looked := 0
	for unit in _e_crowd:
		looked += UnitGrid.near(tree, unit.position, unit.radius() + UnitGrid.max_radius(tree)).size()
	_e_neighbours = float(looked) / _e_crowd.size()
	var start := Time.get_ticks_usec()
	for unit in _e_crowd:
		unit._separate()
	_e_ms = (Time.get_ticks_usec() - start) / 1000.0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
