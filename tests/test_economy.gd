extends SceneTree
## Headless economy test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_economy.gd
## A worker harvests a tree and walks the wood into its camp (through the
## door), twice. The enemy camp next to the tree must be ignored, and so
## must our own quarry nearby (it only takes stone).

const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const CAMP_SCENE := preload("res://scenes/buildings/camp.tscn")
const MAX_FRAMES := 6000

var _frames := 0
var _deposited := 0
var _deposits := 0
var _wrong_owner := false
var _tree: ResourceNode
var _enemy_camp: Camp
var _camp: Camp
var _quarry: Camp


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)

	var nav := NavGrid.new()
	world.add_child(nav)

	_camp = _make_camp(1, Vector2i(2, 2))
	_camp.accepts = ResourceNode.Type.WOOD
	world.add_child(_camp, true)

	_quarry = _make_camp(1, Vector2i(18, 1))
	_quarry.accepts = ResourceNode.Type.STONE
	world.add_child(_quarry, true)

	# Closer to the tree, but not ours: must be ignored.
	_enemy_camp = _make_camp(2, Vector2i(10, 6))
	world.add_child(_enemy_camp, true)

	_tree = RESOURCE_SCENE.instantiate()
	_tree.type = ResourceNode.Type.WOOD
	_tree.position = NavGrid.centre_of(Vector2i(14, 3))
	world.add_child(_tree, true)

	var worker: Worker = WORKER_SCENE.instantiate()
	worker.owner_peer = 1
	worker.hp = worker.max_hp()
	worker.position = NavGrid.centre_of(Vector2i(4, 4))  # inside our camp
	world.add_child(worker, true)
	worker.deposited.connect(_on_deposited)
	worker.command_gather(_tree)


func _make_camp(peer: int, origin: Vector2i) -> Camp:
	var camp: Camp = CAMP_SCENE.instantiate()
	camp.owner_peer = peer
	camp.size_cells = Vector2i(6, 5)
	camp.position = Vector2(origin) * NavGrid.CELL
	return camp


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
	if _camp.stored[ResourceNode.Type.WOOD] != _deposited:
		failures.append("camp should hold %d wood, holds %d" % [_deposited, _camp.stored[ResourceNode.Type.WOOD]])
	if _enemy_camp.total() != 0:
		failures.append("enemy camp received resources")
	if _quarry.total() != 0:
		failures.append("wood went into the quarry")
	if is_instance_valid(_tree) and _tree.amount > ResourceNode.START_AMOUNT[0] - Worker.CAPACITY * 2:
		failures.append("tree was not depleted by what was carried")
	if failures.is_empty():
		print("test_economy: PASS (%d frames, %d wood)" % [_frames, _deposited])
	else:
		for f in failures:
			printerr("test_economy: FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
	return true
