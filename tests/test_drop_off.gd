extends SceneTree
## Headless test of the forced drop-off.
## Run: godot --headless --path . -s tests/test_drop_off.gd
##  - a worker with a partial load can't drop wood in a quarry
##  - sent to a storage, it walks in, drops it all, the storage counts it,
##    and the worker is left idle

const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const MAX_FRAMES := 3000

var _storage: Storage
var _quarry: Camp
var _worker: Worker
var _received := 0
var _frames := 0
var _failures: PackedStringArray = []


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)
	world.add_child(NavGrid.new())
	_storage = BuildingTypes.STORAGE_SCENE.instantiate()
	_storage.owner_peer = 1
	_storage.size_cells = BuildingTypes.STORAGE_SIZE
	_storage.position = Vector2(Vector2i(4, 4)) * NavGrid.CELL
	world.add_child(_storage, true)
	_storage.received.connect(func(_p: int, _t: int, amount: int) -> void: _received += amount)
	_quarry = BuildingTypes.CAMP_SCENE.instantiate()
	_quarry.owner_peer = 1
	_quarry.size_cells = BuildingTypes.CAMP_SIZE
	_quarry.accepts = ResourceNode.Type.STONE
	_quarry.position = Vector2(Vector2i(16, 4)) * NavGrid.CELL
	world.add_child(_quarry, true)
	_worker = WORKER_SCENE.instantiate()
	_worker.owner_peer = 1
	_worker.hp = _worker.max_hp()
	_worker.position = NavGrid.centre_of(Vector2i(12, 14))
	world.add_child(_worker, true)
	_worker.carried_type = ResourceNode.Type.WOOD
	_worker.carried_amount = 6


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_check(not _worker.can_drop_in(_quarry), "wood must not be dropped in a quarry")
		_check(_worker.can_drop_in(_storage), "wood can be dropped in the storage")
		_worker.command_drop_off(_storage)
		return false
	if _worker.carried_amount > 0 and _frames < MAX_FRAMES:
		return false
	_check(_received == 6, "storage should receive 6 wood, got %d" % _received)
	_check(_storage.stored[ResourceNode.Type.WOOD] == 6, "storage should hold 6 wood")
	_check(_worker._job == Worker.Job.NONE, "worker should be idle after a forced drop-off")
	_check(_storage.interior_rect().has_point(_worker.position), "worker should be inside the storage")
	if _failures.is_empty():
		print("test_drop_off: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_drop_off: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
