extends SceneTree
## Headless economy test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_economy.gd
## A worker harvests a tree and walks the wood to its stockpile, twice.

const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const STOCKPILE_SCENE := preload("res://scenes/buildings/stockpile.tscn")
const MAX_FRAMES := 6000

var _frames := 0
var _deposited := 0
var _deposits := 0
var _wrong_owner := false
var _tree: ResourceNode
var _enemy_pile: Stockpile


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)

	var pile: Stockpile = STOCKPILE_SCENE.instantiate()
	pile.owner_peer = 1
	pile.position = Vector2(0, 0)
	world.add_child(pile, true)

	# Closer to the tree, but not ours: must be ignored.
	_enemy_pile = STOCKPILE_SCENE.instantiate()
	_enemy_pile.owner_peer = 2
	_enemy_pile.position = Vector2(150, 60)
	world.add_child(_enemy_pile, true)

	_tree = RESOURCE_SCENE.instantiate()
	_tree.type = ResourceNode.Type.WOOD
	_tree.position = Vector2(200, 0)
	world.add_child(_tree, true)

	var worker: Worker = WORKER_SCENE.instantiate()
	worker.owner_peer = 1
	worker.hp = worker.max_hp()
	worker.position = Vector2(40, 40)
	world.add_child(worker, true)
	worker.deposited.connect(_on_deposited)
	worker.command_gather(_tree)


func _on_deposited(peer_id: int, type: ResourceNode.Type, amount: int) -> void:
	if peer_id != 1 or type != ResourceNode.Type.WOOD:
		_wrong_owner = true
	_deposited += amount
	_deposits += 1


func _process(_delta: float) -> bool:
	_frames += 1
	if _deposits < 2 and _frames < MAX_FRAMES:
		return false
	var failures: PackedStringArray = []
	if _deposits < 2:
		failures.append("expected 2 trips, got %d" % _deposits)
	if _deposited != Worker.CAPACITY * 2:
		failures.append("expected %d wood, got %d" % [Worker.CAPACITY * 2, _deposited])
	if _wrong_owner:
		failures.append("deposit went to the wrong player or type")
	if is_instance_valid(_tree) and _tree.amount > ResourceNode.START_AMOUNT[0] - Worker.CAPACITY * 2:
		failures.append("tree was not depleted by what was carried")
	if failures.is_empty():
		print("test_economy: PASS (%d frames, %d wood)" % [_frames, _deposited])
	else:
		for f in failures:
			printerr("test_economy: FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
	return true
