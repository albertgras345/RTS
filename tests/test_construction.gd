extends SceneTree
## Headless construction test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_construction.gd
##  - a blueprint starts with no standing blocks and doesn't block paths
##  - two workers build it block by block until it's complete
##  - nobody ends up stuck inside a wall
##  - the builders of a lumber camp go and gather wood once it's done
##  - a damaged block gets repaired when workers are sent back

const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const MAX_FRAMES := 20000

var _nav: NavGrid
var _site: Building
var _workers: Array[Worker] = []
var _failures: PackedStringArray = []
var _frames := 0
var _phase := 0
var _built_at := 0


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)
	_nav = NavGrid.new()
	world.add_child(_nav)
	_site = BuildingTypes.instantiate(0, Vector2i(10, 10), 1, 0)  # Lumber camp
	world.add_child(_site, true)
	var tree: ResourceNode = RESOURCE_SCENE.instantiate()
	tree.type = ResourceNode.Type.WOOD
	tree.position = NavGrid.centre_of(Vector2i(20, 12))
	world.add_child(tree, true)
	for i in 2:
		var w: Worker = WORKER_SCENE.instantiate()
		w.owner_peer = 1
		w.hp = w.max_hp()
		# One starts inside the footprint, one outside.
		w.position = NavGrid.centre_of(Vector2i(11 + i * 6, 11))
		world.add_child(w, true)
		_workers.append(w)


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			_check(not _site.is_complete, "blueprint should not start complete")
			_check(not _site.standing.has(1), "blueprint should have no standing blocks")
			_check(_nav.is_walkable(_site.blocks()[0], 2), "blueprint cells should be walkable")
			for w in _workers:
				w.command_build(_site)
			_phase = 1
		1:
			if _site.is_complete:
				_built_at = _frames
				_phase = 10  # Let every builder notice first.
		10:
			if _frames >= _built_at + 5:
				_check(not _site.standing.has(0), "complete building should have every block standing")
				_check(not _nav.is_walkable(_site.blocks()[0], 2), "finished wall should block enemies")
				for w in _workers:
					_check(_nav.is_walkable(NavGrid.cell_of(w.position), 1), "a worker is stuck inside a wall")
					_check(w._job in [Worker.Job.TO_RESOURCE, Worker.Job.GATHERING], "builders should go gather wood after finishing the camp")
				_site.damage_block(1, Building.WALL_HP)  # Knock one block down.
				_check(not _site.is_block_standing(1), "block should fall at 0 hp")
				for w in _workers:
					w.command_build(_site)
				_phase = 2
		2:
			if _site.is_block_standing(1) and _site.block_hp[1] == Building.WALL_HP:
				_finish()
				return true
	if _frames >= MAX_FRAMES:
		_check(false, "timed out in phase %d" % _phase)
		_finish()
		return true
	return false


func _finish() -> void:
	if _failures.is_empty():
		print("test_construction: PASS (built in %d frames, repaired by %d)" % [_built_at, _frames])
	else:
		for f in _failures:
			printerr("test_construction: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
