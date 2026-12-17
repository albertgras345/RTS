extends SceneTree
## Headless AI test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_strategic_ai.gd
## A strategic AI base with workers, swordsmen and a bowman:
## - its workers gather and deposit on their own,
## - its army kills an enemy soldier standing near the base (out of aggro range),
## - once aggressive, its army hunts down an enemy far away.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const STOCKPILE_SCENE := preload("res://scenes/buildings/stockpile.tscn")
const AI_PEER := -1
const ENEMY_PEER := 1
const MAX_FRAMES := 8000

var _world: Node2D
var _frames := 0
var _deposits := 0
var _intruder: Unit
var _far_enemy: Unit


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)

	var pile: Stockpile = STOCKPILE_SCENE.instantiate()
	pile.owner_peer = AI_PEER
	_world.add_child(pile, true)
	for entry: Array in [[ResourceNode.Type.WOOD, Vector2(-110, -70)], [ResourceNode.Type.STONE, Vector2(120, -80)]]:
		var node: ResourceNode = RESOURCE_SCENE.instantiate()
		node.type = entry[0]
		node.position = entry[1]
		_world.add_child(node, true)

	for i in 2:
		var worker: Worker = _spawn(WORKER_SCENE, AI_PEER, Vector2(-40 + i * 24, 45))
		worker.deposited.connect(func(_p: int, _t: ResourceNode.Type, _a: int) -> void: _deposits += 1)
	for i in 2:
		_spawn(UNIT_SCENE, AI_PEER, Vector2(50 + i * 28, 50))
	var bowman := _spawn(UNIT_SCENE, AI_PEER, Vector2(64, 78))
	bowman.equip(Equipment.Weapon.BOW, Equipment.Armor.LEATHER, Equipment.Shield.NONE)

	# Inside DEFEND_RADIUS of the base but outside every AI unit's aggro range.
	_intruder = _spawn(UNIT_SCENE, ENEMY_PEER, Vector2(0, -280))
	# Far from the base: only an aggressive AI goes after it.
	_far_enemy = _spawn(WORKER_SCENE, ENEMY_PEER, Vector2(900, 0))

	var ai := StrategicAI.new()
	ai.peer_id = AI_PEER
	ai.base = Vector2.ZERO
	ai.attack_after = 4.0
	_world.add_child(ai)


func _spawn(scene: PackedScene, peer: int, pos: Vector2) -> Unit:
	var unit: Unit = scene.instantiate()
	unit.owner_peer = peer
	unit.team = 0 if peer == AI_PEER else 1
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(_delta: float) -> bool:
	_frames += 1
	var intruder_dead := not is_instance_valid(_intruder)
	var far_dead := not is_instance_valid(_far_enemy)
	if not (intruder_dead and far_dead and _deposits > 0) and _frames < MAX_FRAMES:
		return false

	var failures: PackedStringArray = []
	if _deposits == 0:
		failures.append("AI workers never deposited anything")
	if not intruder_dead:
		failures.append("AI army did not defend against the intruder near its base")
	if not far_dead:
		failures.append("aggressive AI army did not hunt down the far enemy")
	if failures.is_empty():
		print("test_strategic_ai: PASS (%d frames, %d deposits)" % [_frames, _deposits])
	else:
		for f in failures:
			printerr("test_strategic_ai: FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
	return true
