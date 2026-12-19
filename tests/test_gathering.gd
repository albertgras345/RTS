extends SceneTree
## Headless test of how gatherers spread out (GatherSpots), no network.
## Run: godot --headless --path . -s tests/test_gathering.gd
## Exits with code 0 if every check passes, 1 otherwise.
## - 8 workers sent to the middle tree of a 3 x 3 grove spread over at least
##   4 trees, no more than 3 on one, and don't stand on each other.
## - 6 workers sent into the middle of a 3 x 3 rock mine its outer blocks
##   from walkable cells, also spread out.

const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const CAMP_SCENE := preload("res://scenes/buildings/camp.tscn")
## Physics frames to let everyone walk there and start gathering (a load
## takes 5 s, so nobody has left for the camp yet).
const SETTLE_FRAMES := 240
const GROVE_CENTRE := Vector2(600, 300)
const TREE_GAP := 40.0
const ROCK_CENTRE := Vector2i(25, 30)  # Map tile.
## Workers may overlap a little, never stand on each other.
const MIN_GAP := 14.0

var _failures := 0
var _start := 0
var _nav: NavGrid
var _lumberjacks: Array[Worker] = []
var _miners: Array[Worker] = []


func _initialize() -> void:
	_nav = NavGrid.new()
	root.add_child(_nav)

	var camp: Camp = CAMP_SCENE.instantiate()
	camp.owner_peer = 1
	camp.accepts = ResourceNode.Type.WOOD
	camp.size_cells = Vector2i(6, 5)
	camp.position = Vector2(4, 20) * NavGrid.CELL
	root.add_child(camp, true)

	var middle: ResourceNode = null
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var tree := _make(ResourceNode.Type.WOOD, GROVE_CENTRE + Vector2(dx, dy) * TREE_GAP)
			if dx == 0 and dy == 0:
				middle = tree
	var core: ResourceNode = null
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var block := _make(ResourceNode.Type.STONE, GameMap.tile_centre(ROCK_CENTRE + Vector2i(dx, dy)))
			if dx == 0 and dy == 0:
				core = block

	for i in 8:
		_lumberjacks.append(_make_worker(Vector2(150 + i * 4, 280 + i * 3)))
	for i in 6:
		_miners.append(_make_worker(GameMap.tile_centre(ROCK_CENTRE) + Vector2(-200 + i * 4, 0)))
	_start = Engine.get_physics_frames()
	# A frame later, so every block has marked its cells solid.
	(func() -> void:
		for worker in _lumberjacks:
			worker.command_gather(middle)
		for worker in _miners:
			worker.command_gather(core)
	).call_deferred()


func _make(type: ResourceNode.Type, at: Vector2) -> ResourceNode:
	var node: ResourceNode = RESOURCE_SCENE.instantiate()
	node.type = type
	node.position = at
	root.add_child(node, true)
	return node


func _make_worker(at: Vector2) -> Worker:
	var worker: Worker = WORKER_SCENE.instantiate()
	worker.owner_peer = 1
	worker.hp = worker.max_hp()
	worker.position = at
	root.add_child(worker, true)
	return worker


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + what)


func _process(_delta: float) -> bool:
	if Engine.get_physics_frames() - _start < SETTLE_FRAMES:
		return false
	_check_group(_lumberjacks, "grove", 4, 3)
	_check_group(_miners, "rock", 3, 2)
	for worker in _miners:
		_check(_nav.is_walkable(NavGrid.cell_of(worker.position), 1), "a miner stands inside the rock")
	if _failures == 0:
		print("test_gathering: PASS")
	quit(0 if _failures == 0 else 1)
	return true


## Every worker is gathering, on at least `min_nodes` resources, at most
## `max_per_node` on one, and none on top of another.
func _check_group(workers: Array[Worker], what: String, min_nodes: int, max_per_node: int) -> void:
	var per_node: Dictionary[ResourceNode, int] = {}
	for worker in workers:
		_check(worker._job == Worker.Job.GATHERING, "%s: a worker is not gathering (job %d)" % [what, worker._job])
		var node := GatherSpots.node_of(worker)
		if node:
			per_node[node] = per_node.get(node, 0) + 1
	_check(per_node.size() >= min_nodes, "%s: workers on %d resources, want %d+" % [what, per_node.size(), min_nodes])
	for node: ResourceNode in per_node:
		_check(per_node[node] <= max_per_node, "%s: %d workers on one resource" % [what, per_node[node]])
	for i in workers.size():
		for j in range(i + 1, workers.size()):
			var gap := workers[i].position.distance_to(workers[j].position)
			_check(gap >= MIN_GAP, "%s: two workers %.1f px apart" % [what, gap])
