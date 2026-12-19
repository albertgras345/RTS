extends SceneTree
## Headless tannery test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_tannery.gd
##  1. A cart with an own tannery fetches a wolf and a deer carcass lying
##     nearby on its own and drops them in the tannery's queue.
##  2. The tannery drains them slowly: the wolf gives food and metal, the
##     deer only food; the cart takes the output to the storage.
##  3. Workers can't drop anything in a tannery.
##  4. A dead wolf leaves a carcass now.

const CART_SCENE := preload("res://scenes/units/cart.tscn")
const CARCASS_SCENE := preload("res://scenes/economy/carcass.tscn")
const MAX_FRAMES := 12000

var _storage: Storage
var _tannery: Tannery
var _cart: Cart
var _received: PackedInt32Array = [0, 0, 0, 0]
var _most_queued := 0
var _frames := 0
var _failures: PackedStringArray = []


func _initialize() -> void:
	DebugSettings.timer_scale = 0.05  # Drain twenty times faster.
	var world := Node2D.new()
	root.add_child(world)
	world.add_child(NavGrid.new())
	_storage = _make(BuildingTypes.STORAGE_SCENE, Vector2i(4, 4), BuildingTypes.STORAGE_SIZE) as Storage
	world.add_child(_storage, true)
	_storage.received.connect(func(_p: int, type: int, amount: int) -> void: _received[type] += amount)
	_tannery = BuildingTypes.instantiate(_tannery_id(), Vector2i(20, 4), 1, 0) as Tannery
	_tannery.start_complete = true
	world.add_child(_tannery, true)
	for entry: Array in [[Animal.Species.WOLF, Vector2(300, 320)], [Animal.Species.DEER, Vector2(160, 340)]]:
		var carcass: Carcass = CARCASS_SCENE.instantiate()
		carcass.species = entry[0]
		carcass.amount = Animal.FOOD[entry[0]]
		carcass.position = entry[1]
		world.add_child(carcass, true)
	_cart = CART_SCENE.instantiate()
	_cart.owner_peer = 1
	_cart.hp = _cart.max_hp()
	_cart.position = _storage.centre()
	_cart.home = _storage
	world.add_child(_cart, true)


func _tannery_id() -> int:
	for id in BuildingTypes.LIST.size():
		if BuildingTypes.LIST[id]["name"] == "Tannery":
			return id
	return -1


func _make(scene: PackedScene, origin: Vector2i, size: Vector2i) -> Building:
	var b: Building = scene.instantiate()
	b.owner_peer = 1
	b.size_cells = size
	b.position = Vector2(origin) * NavGrid.CELL
	return b


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_check(_tannery_id() >= 0, "the tannery is in the build list")
		_check(not _tannery.accepts_type(ResourceNode.Type.FOOD), "workers can't drop food in a tannery")
		_check(Animal.FOOD[Animal.Species.WOLF] > 0, "a wolf leaves a carcass")
		_check(BuildingPanel.describe(_tannery).contains("Carcasses"), "the info panel lists the carcasses")
	_most_queued = maxi(_most_queued, _tannery.queued())
	var wolf := Animal.FOOD[Animal.Species.WOLF]
	var deer := Animal.FOOD[Animal.Species.DEER]
	@warning_ignore("integer_division")
	var food := wolf / 2 + deer
	@warning_ignore("integer_division")
	var metal := wolf / 2
	if _received[ResourceNode.Type.FOOD] == food and _received[ResourceNode.Type.METAL] == metal:
		_check(_most_queued >= 1, "carcasses waited in the tannery's queue")
		_check(_carcasses_left() == 0, "both carcasses were hauled")
		_check(_tannery.queued() == 0 and _tannery.total() == 0, "the tannery is empty at the end")
		_finish()
		return true
	if _frames >= MAX_FRAMES:
		_check(false, "timed out (food %d / %d, metal %d / %d, queue %d, carcasses left %d, cart state %d)" % [
				_received[ResourceNode.Type.FOOD], food, _received[ResourceNode.Type.METAL], metal,
				_tannery.queued(), _carcasses_left(), _cart.state()])
		_finish()
		return true
	return false


func _carcasses_left() -> int:
	var count := 0
	for node in get_nodes_in_group("resources"):
		if node is Carcass and not node.is_queued_for_deletion():
			count += 1
	return count


func _finish() -> void:
	if _failures.is_empty():
		print("test_tannery: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_tannery: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
