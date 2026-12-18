extends SceneTree
## Headless strategic AI test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_strategic_ai.gd
## Exits with code 0 if every check passes, 1 otherwise.
## An AI base (workers, troops, resource clusters) on a NavGrid, plus a few
## idle enemy troops far away:
## - the AI builds a camp and its workers bring goods into it,
## - its army kills an enemy troop standing near its base,
## - once aggressive, its army marches on the far enemies.
##
## game.gd can't be loaded in -s mode (it uses the Network autoload), so
## FakeGame below offers the three things the AI uses from it.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const AI_PEER := -1
const ENEMY_PEER := 1
const BASE_CELL := Vector2i(55, 25)
const ENEMY_CELL := Vector2i(12, 10)
const MAX_TIME := 150.0
## The AI turns aggressive this early in the test.
const ATTACK_AFTER := 40.0
## An AI troop this close to an enemy counts as having reached it.
const CONTACT := 220.0
## Same clusters as game.gd's BASE_LAYOUT, in cells from the base centre.
const LAYOUT := [
	[ResourceNode.Type.WOOD, [Vector2i(-10, -8), Vector2i(-11, -5), Vector2i(-9, -10), Vector2i(-6, -10)]],
	[ResourceNode.Type.STONE, [Vector2i(10, -8), Vector2i(10, -5)]],
	[ResourceNode.Type.METAL, [Vector2i(10, 4), Vector2i(10, 7)]],
	[ResourceNode.Type.FOOD, [Vector2i(-11, 4), Vector2i(-11, 7)]],
]


## Stand-in for game.gd: same placement rules as Game.can_place().
class FakeGame extends Node2D:
	var buildings := Node2D.new()
	var resources := Node2D.new()

	func _init() -> void:
		add_child(resources)
		add_child(buildings)

	func can_place(type_id: int, origin: Vector2i, _peer_id := 0, _size := Vector2i.ZERO, gap := 0) -> bool:
		var rect := Rect2i(origin, BuildingTypes.size_of(type_id))
		if not Rect2i(Vector2i.ZERO, NavGrid.map_size).encloses(rect):
			return false
		for building: Building in buildings.get_children():
			if building.footprint().grow(gap).intersects(rect):
				return false
		var world_rect := Rect2(Vector2(rect.position) * NavGrid.CELL, Vector2(rect.size) * NavGrid.CELL)
		for node: ResourceNode in resources.get_children():
			if world_rect.grow(node.radius()).has_point(node.position):
				return false
		return true

	func place_building(peer_id: int, type_id: int, origin: Vector2i) -> Building:
		if not can_place(type_id, origin):
			return null
		var building := BuildingTypes.instantiate(type_id, origin, peer_id, 1)
		buildings.add_child(building, true)
		return building


var _game: FakeGame
var _ai: StrategicAI
var _time := 0.0
var _intruder: Unit
var _camp_done := false
var _goods_in := false
var _intruder_dead := false
var _contact := false


func _initialize() -> void:
	Engine.time_scale = 4.0  # Same physics, fewer real seconds.
	_game = FakeGame.new()
	root.add_child(_game)
	_game.add_child(NavGrid.new())
	for entry: Array in LAYOUT:
		for offset: Vector2i in entry[1]:
			var node: ResourceNode = RESOURCE_SCENE.instantiate()
			node.type = entry[0]
			node.position = NavGrid.centre_of(BASE_CELL + offset)
			_game.resources.add_child(node, true)

	for i in 3:
		_spawn(UNIT_SCENE, AI_PEER, BASE_CELL + Vector2i(i - 1, -1))
	for i in 8:
		_spawn(WORKER_SCENE, AI_PEER, BASE_CELL + Vector2i(i - 4, 1))
	for i in 3:
		_spawn(UNIT_SCENE, ENEMY_PEER, ENEMY_CELL + Vector2i(i, 0))
	# Inside DEFEND_RADIUS of the AI base, outside its troops' aggro range.
	_intruder = _spawn(UNIT_SCENE, ENEMY_PEER, BASE_CELL + Vector2i(0, 11))

	_ai = StrategicAI.new()
	_ai.peer_id = AI_PEER
	_ai.base_cell = BASE_CELL
	_ai.game = _game
	_ai.attack_after = ATTACK_AFTER
	_game.add_child(_ai)


func _spawn(scene: PackedScene, peer: int, cell: Vector2i) -> Unit:
	var unit: Unit = scene.instantiate()
	unit.owner_peer = peer
	unit.team = 1 if peer == AI_PEER else 0
	unit.hp = unit.max_hp()
	unit.position = NavGrid.centre_of(cell)
	_game.add_child(unit, true)
	return unit


func _process(delta: float) -> bool:
	_time += delta
	for building: Building in _game.buildings.get_children():
		if building is Camp and building.is_complete:
			_camp_done = true
			var stored := 0
			for amount in (building as Camp).stored:
				stored += amount
			_goods_in = _goods_in or stored > 0
	_intruder_dead = _intruder_dead or not is_instance_valid(_intruder)
	if _ai.is_aggressive() and not _contact:
		_contact = _ai_troop_near_enemy()

	var done := _camp_done and _goods_in and _intruder_dead and _contact
	if not done and _time < MAX_TIME:
		return false

	var failures: PackedStringArray = []
	if not _camp_done:
		failures.append("AI never finished a camp")
	if not _goods_in:
		failures.append("AI workers never brought goods into a camp")
	if not _intruder_dead:
		failures.append("AI army did not defend against the intruder near its base")
	if not _contact:
		failures.append("aggressive AI army never reached the far enemies")
	if failures.is_empty():
		print("test_strategic_ai: PASS (%.0f s of game time, %d buildings)" % [_time, _game.buildings.get_child_count()])
	else:
		for f in failures:
			printerr("test_strategic_ai: FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
	return true


func _ai_troop_near_enemy() -> bool:
	for a: Unit in get_nodes_in_group("units"):
		if a.owner_peer != AI_PEER or a is Worker:
			continue
		for e: Unit in get_nodes_in_group("units"):
			if e.owner_peer == ENEMY_PEER and a.position.distance_to(e.position) < CONTACT:
				return true
	return false
