extends SceneTree
## Headless cart test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_carts.gd
##  1. The cart hauls 60 wood from an own camp in two trips (capacity 40)
##     and the storage counts it.
##  2. A priority pickup from an enemy camp with its walls up fails: the
##     cart can't get in and goes back to its loop with nothing stolen.
##  3. Once the enemy door is broken, the same order steals the stone.
##  4. Choosing a camp: a small food heap beats a full wood camp while the
##     storage is full of wood but has no food.

const CART_SCENE := preload("res://scenes/units/cart.tscn")
const MAX_FRAMES := 12000

var _storage: Storage
var _own_camp: Camp
var _enemy_camp: Camp
var _cart: Cart
var _received: PackedInt32Array = [0, 0, 0, 0]
var _frames := 0
var _phase := 0
var _phase_start := 0
var _failures: PackedStringArray = []


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)
	world.add_child(NavGrid.new())
	_storage = _make(BuildingTypes.STORAGE_SCENE, 1, Vector2i(4, 4), BuildingTypes.STORAGE_SIZE) as Storage
	world.add_child(_storage, true)
	_storage.received.connect(func(_p: int, type: int, amount: int) -> void: _received[type] += amount)
	_own_camp = _make(BuildingTypes.CAMP_SCENE, 1, Vector2i(16, 4), BuildingTypes.CAMP_SIZE) as Camp
	_own_camp.accepts = ResourceNode.Type.WOOD
	world.add_child(_own_camp, true)
	_enemy_camp = _make(BuildingTypes.CAMP_SCENE, 2, Vector2i(16, 14), BuildingTypes.CAMP_SIZE) as Camp
	_enemy_camp.accepts = ResourceNode.Type.STONE
	world.add_child(_enemy_camp, true)
	_cart = CART_SCENE.instantiate()
	_cart.owner_peer = 1
	_cart.hp = _cart.max_hp()
	_cart.position = _storage.centre()
	_cart.home = _storage
	world.add_child(_cart, true)


func _make(scene: PackedScene, peer: int, origin: Vector2i, size: Vector2i) -> Building:
	var b: Building = scene.instantiate()
	b.owner_peer = peer
	b.size_cells = size
	b.position = Vector2(origin) * NavGrid.CELL
	return b


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:  # Every node has had _ready() now.
		_own_camp.store(ResourceNode.Type.WOOD, 60)
		_enemy_camp.store(ResourceNode.Type.STONE, 30)
		return false
	match _phase:
		0:  # Own camp emptied into storage.
			if _received[ResourceNode.Type.WOOD] == 60 and _own_camp.total() == 0:
				_cart.command_pickup(_enemy_camp)
				_next()
		1:  # Walls up: the cart must give up and steal nothing.
			if _frames - _phase_start > 30 and _cart.state() == Cart.State.IDLE:
				_check(_enemy_camp.total() == 30, "nothing should be stolen through closed walls")
				_check(_received[ResourceNode.Type.STONE] == 0, "storage should get no stone yet")
				_enemy_camp.damage_block(_enemy_camp.door_index(), Building.DOOR_HP)
				_cart.command_pickup(_enemy_camp)
				_next()
		2:  # Door broken: steal the stone.
			if _received[ResourceNode.Type.STONE] == 30:
				_check(_enemy_camp.total() == 0, "enemy camp should be empty after the theft")
				_check_scarce_first()
				_finish()
				return true
	if _frames >= MAX_FRAMES:
		_check(false, "timed out in phase %d (wood %d, stone %d, state %d)" % [
				_phase, _received[0], _received[1], _cart.state()])
		_finish()
		return true
	return false


func _check_scarce_first() -> void:
	var food_camp := _make(BuildingTypes.CAMP_SCENE, 1, Vector2i(4, 16), BuildingTypes.CAMP_SIZE) as Camp
	food_camp.accepts = ResourceNode.Type.FOOD
	_storage.get_parent().add_child(food_camp, true)
	food_camp.store(ResourceNode.Type.FOOD, 10)
	_own_camp.store(ResourceNode.Type.WOOD, Cart.CAPACITY)
	_storage.store(ResourceNode.Type.WOOD, 400)
	_check(_cart._best_camp() == food_camp, "a cart should fetch scarce food before plentiful wood")
	_storage.store(ResourceNode.Type.FOOD, 400)
	_storage.take(ResourceNode.Type.WOOD, 400)
	_check(_cart._best_camp() == _own_camp, "with food in stock the bigger wood load wins")


func _next() -> void:
	_phase += 1
	_phase_start = _frames


func _finish() -> void:
	if _failures.is_empty():
		print("test_carts: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_carts: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
