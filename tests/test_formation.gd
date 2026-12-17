extends SceneTree
## Headless formation test (pure layout, nothing moves).
## Run: godot --headless --path . -s tests/test_formation.gd
## A mixed group sent east must line up facing east: soldiers in front,
## archers behind them, workers at the back, centred on the clicked point.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const POINT := Vector2(600, 0)

var _world: Node2D
var _failures: PackedStringArray = []


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	var soldiers: Array[Unit] = []
	var archers: Array[Unit] = []
	var workers: Array[Unit] = []
	for i in 3:
		soldiers.append(_spawn(UNIT_SCENE.instantiate(), Vector2(0, i * 30)))
	for i in 2:
		# Troops with a bow, standing ahead of the swordsmen.
		var archer: Unit = UNIT_SCENE.instantiate()
		archer.equip(Equipment.Weapon.BOW, Equipment.Armor.HARDENED_LEATHER, Equipment.Shield.NONE)
		archers.append(_spawn(archer, Vector2(30, i * 30)))
	workers.append(_spawn(WORKER_SCENE.instantiate(), Vector2(60, 0)))

	var group: Array[Unit] = []
	group.append_array(workers)
	group.append_array(archers)
	group.append_array(soldiers)
	var slots := Formation.plan(group, POINT)

	_check(slots.size() == group.size(), "every unit gets a slot")
	var centre := Vector2.ZERO
	for unit in group:
		centre += slots[unit]
	centre /= group.size()
	_check(centre.distance_to(POINT) <= Formation.SPACING, "formation centred on the point")
	var positions := slots.values()
	for i in positions.size():
		for j in range(i + 1, positions.size()):
			_check((positions[i] as Vector2).distance_to(positions[j]) >= Formation.SPACING - 0.1,
					"slots %d and %d too close" % [i, j])
	for archer in archers:
		for soldier in soldiers:
			_check(slots[archer].x < slots[soldier].x, "archers stand behind soldiers")
		for worker in workers:
			_check(slots[worker].x < slots[archer].x, "workers stand behind archers")

	var single: Array[Unit] = [soldiers[0]]
	_check(Formation.plan(single, POINT)[soldiers[0]] == POINT, "a lone unit goes to the exact point")

	if _failures.is_empty():
		print("test_formation: PASS")
	else:
		for f in _failures:
			printerr("test_formation: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)


func _spawn(unit: Unit, pos: Vector2) -> Unit:
	unit.owner_peer = 1
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
