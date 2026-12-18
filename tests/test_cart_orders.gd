extends SceneTree
## Headless cart orders test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_cart_orders.gd
##  1. Orders: set_orders ignores bad values, toggle_route adds and removes,
##     the storage counts its carts against Storage.MAX_CARTS.
##  2. A cart told to haul only stone empties the quarry and leaves the
##     lumber camp's wood alone.
##  3. With all goods and a route of only the food camp, it hauls the food
##     and still leaves the wood alone.

const CART_SCENE := preload("res://scenes/units/cart.tscn")
const MAX_FRAMES := 12000

var _storage: Storage
var _wood_camp: Camp
var _stone_camp: Camp
var _food_camp: Camp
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
	_wood_camp = _camp(world, Vector2i(26, 4), ResourceNode.Type.WOOD)
	_stone_camp = _camp(world, Vector2i(4, 26), ResourceNode.Type.STONE)
	_food_camp = _camp(world, Vector2i(26, 26), ResourceNode.Type.FOOD)
	_cart = CART_SCENE.instantiate()
	_cart.owner_peer = 1
	_cart.hp = _cart.max_hp()
	_cart.position = _storage.centre()
	_cart.home = _storage
	world.add_child(_cart, true)


func _camp(world: Node, origin: Vector2i, type: ResourceNode.Type) -> Camp:
	var camp := _make(BuildingTypes.CAMP_SCENE, 1, origin, BuildingTypes.CAMP_SIZE) as Camp
	camp.accepts = type
	world.add_child(camp, true)
	return camp


func _make(scene: PackedScene, peer: int, origin: Vector2i, size: Vector2i) -> Building:
	var b: Building = scene.instantiate()
	b.owner_peer = peer
	b.size_cells = size
	b.position = Vector2(origin) * NavGrid.CELL
	return b


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:  # Every node has had _ready() now.
		_check_orders()
		_wood_camp.store(ResourceNode.Type.WOOD, 30)
		_stone_camp.store(ResourceNode.Type.STONE, 30)
		_cart.set_orders(Cart.Job.CAMPS, ResourceNode.Type.STONE)
		return false
	match _phase:
		0:  # Stone only.
			if _received[ResourceNode.Type.STONE] == 30 and _cart.state() == Cart.State.IDLE:
				_check(_received[ResourceNode.Type.WOOD] == 0, "a stone-only cart hauled wood")
				_check(_wood_camp.total() == 30, "the lumber camp should keep its wood")
				_food_camp.store(ResourceNode.Type.FOOD, 25)
				_cart.set_orders(Cart.Job.AUTO, Cart.ALL_GOODS)
				_cart.toggle_route(_food_camp)
				_next()
		1:  # Route: the food camp only.
			if _received[ResourceNode.Type.FOOD] == 25 and _cart.state() == Cart.State.IDLE:
				_check(_received[ResourceNode.Type.WOOD] == 0, "a cart routed to the food camp hauled wood")
				_check(_wood_camp.total() == 30, "the lumber camp is off the route")
				_finish()
				return true
	if _frames >= MAX_FRAMES:
		_check(false, "timed out in phase %d (received %s, state %d)" % [_phase, _received, _cart.state()])
		_finish()
		return true
	return false


func _check_orders() -> void:
	_cart.set_orders(99, 99)
	_check(_cart.job == Cart.Job.AUTO and _cart.goods == Cart.ALL_GOODS, "bad orders should be ignored")
	_check(_cart.toggle_route(_wood_camp) and _cart.route == PackedStringArray([_wood_camp.name]), "route add")
	_check(_cart.serves(_wood_camp) and not _cart.serves(_stone_camp), "route limits the camps")
	_cart.toggle_route(_wood_camp)
	_check(_cart.route.is_empty() and _cart.serves(_stone_camp), "route remove")
	_check(_storage.count_carts() == 1, "the storage should count its cart")


func _next() -> void:
	_phase += 1
	_phase_start = _frames


func _finish() -> void:
	if _failures.is_empty():
		print("test_cart_orders: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_cart_orders: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
