extends SceneTree
## Headless test: units can't leave the map. No network (offline peer =
## server). Run: godot --headless --path . -s tests/test_map_borders.gd
## Exits with code 0 if every check passes, 1 otherwise. On a small map:
## A: a unit ordered to a point left of the map stops at the left edge.
## B: a unit ordered past the bottom-right corner stops in that corner.
## C: a deer at the left edge runs from a troop that walks up to it from
##    the right, and slides along the edge instead of off it.
## D: two units on the same spot in a corner push apart without either
##    being pushed off the map.
## Every frame, every unit's position is checked against the map.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const ANIMAL_SCENE := preload("res://scenes/units/animal.tscn")
const MAP_CELLS := Vector2i(40, 30)
const TEST_TIME := 4.0

var _world: Node2D
var _nav: NavGrid
var _old_size := Vector2i.ZERO
var _time := 0.0
var _ordered := false
var _failures: PackedStringArray = []
var _escaped := {}

var _a: Unit
var _b: Unit
var _c_deer: Animal
var _c_troop: Unit
var _d_one: Unit
var _d_two: Unit


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_nav = NavGrid.new()
	_world.add_child(_nav)
	_old_size = NavGrid.map_size
	_nav.set_map_size(MAP_CELLS)

	_a = _spawn(1, Vector2(100, 66))
	_b = _spawn(1, Vector2(300, 200))
	_c_deer = Animal.create(ANIMAL_SCENE, Animal.Species.DEER, Vector2(8, 222), 0)
	_world.add_child(_c_deer, true)
	_c_troop = _spawn(1, Vector2(150, 222))
	_d_one = _spawn(1, Vector2(6, 354))
	_d_two = _spawn(1, Vector2(6, 354))


func _spawn(peer: int, pos: Vector2) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	unit.equip(Equipment.Weapon.NONE, Equipment.Armor.NONE, Equipment.Shield.NONE)
	unit.owner_peer = peer
	unit.team = 0
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(delta: float) -> bool:
	_time += delta
	if not _ordered:
		# Orders given here, not in _initialize: _ready() resets unit state.
		_ordered = true
		_a.command_move(Vector2(-300, 66))
		_b.command_move(Vector2(5000, 5000))
		_c_troop.command_move(Vector2(-50, 222))
		return false

	var limit := Vector2(MAP_CELLS) * NavGrid.CELL
	for unit: Unit in [_a, _b, _c_deer, _c_troop, _d_one, _d_two]:
		var p := unit.position
		if p.x < 0.0 or p.y < 0.0 or p.x > limit.x or p.y > limit.y:
			_escaped[unit.name] = p
	if _time < TEST_TIME:
		return false

	_check(_escaped.is_empty(), "units left the map: %s" % _escaped)
	_check(_a.position.distance_to(Vector2(NavGrid.CELL * 0.5, 66)) < 6.0,
			"A: should stop at the left edge (at %s)" % _a.position)
	_check(_b.position.distance_to(limit - Vector2.ONE * NavGrid.CELL * 0.5) < 6.0,
			"B: should stop in the bottom-right corner (at %s)" % _b.position)
	_check(absf(_c_deer.position.y - 222.0) > NavGrid.CELL,
			"C: the deer should slide along the edge, away from the troop (at %s)" % _c_deer.position)
	_check(_d_one.position.distance_to(_d_two.position) > 1.0, "D: the two units should push apart")
	_nav.set_map_size(_old_size)
	if _failures.is_empty():
		print("test_map_borders: PASS")
	else:
		for f in _failures:
			printerr("test_map_borders: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
