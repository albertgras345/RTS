class_name Cart
extends Unit
## Hauls goods from camps to its home storage. Spawned 2 s after a storage
## is finished, in its centre. It runs on its own: it picks the own camp
## holding the most, loads up, drives to the storage and unloads (only then
## do the goods count). A right-click on a camp, own or enemy, makes that a
## priority pickup; after delivering it, the cart goes back to its loop.
## To steal from an enemy camp the cart must get inside, so its door or a
## wall has to be broken first. Goods piles on the ground (from a removed or
## destroyed storage or camp) are picked up the same way, by anyone's cart.
## Carts can't fight; enemies can destroy them.

const CART_HP := 150
const CART_RADIUS := 11.0
const CART_SPEED := 110.0
const CAPACITY := 40
const LOAD_TIME := 1.0
const UNLOAD_TIME := 1.0
## How often an idle cart looks for a camp with goods.
const IDLE_CHECK := 1.0

enum State { IDLE, TO_CAMP, LOADING, TO_STORAGE, UNLOADING, MANUAL }

## Load per ResourceNode.Type. Replicated so every peer can draw it.
@export var cargo := PackedInt32Array():
	set(value):
		cargo = value
		queue_redraw()

## Server only: the storage this cart belongs to.
var home: Storage = null

var _state := State.IDLE
## Where we load: a Camp or a GoodsPile (both have total, take, stored,
## centre and interior_rect).
var _camp = null
var _priority := false
var _timer := 0.0


func _ready() -> void:
	add_to_group("carts")
	if cargo.size() != ResourceNode.TYPE_NAMES.size():
		var empty := PackedInt32Array()
		empty.resize(ResourceNode.TYPE_NAMES.size())
		cargo = empty
	super()


func max_hp() -> int:
	return CART_HP


func damage() -> int:
	return 0


func auto_aggro() -> bool:
	return false


func retaliates() -> bool:
	return false


## Carts are not troops: they never carry equipment.
func can_equip() -> bool:
	return false


func radius() -> float:
	return CART_RADIUS


func speed() -> float:
	return CART_SPEED


func load_total() -> int:
	var sum := 0
	for amount in cargo:
		sum += amount
	return sum


func state() -> State:
	return _state


## Server only: priority pickup from this camp (own or enemy). If the cart
## is full it unloads first.
func command_pickup(camp) -> void:
	_clear_orders()
	_camp = camp
	_priority = true
	_state = State.TO_STORAGE if load_total() >= CAPACITY else State.TO_CAMP


## Server only: drive home, unload and resume the loop.
func command_go_home() -> void:
	_clear_orders()
	_camp = null
	_priority = false
	_state = State.TO_STORAGE if load_total() > 0 else State.IDLE
	if _state == State.IDLE and is_instance_valid(home):
		command_move(home.centre())


## Manual move: the cart drives there, then resumes its loop.
func command_move(point: Vector2) -> void:
	_camp = null
	_priority = false
	super(point)
	_state = State.MANUAL


## Carts don't fight.
func command_attack(_target: Unit) -> void:
	pass


func command_attack_block(_building: Building, _index: int) -> void:
	pass


func _server_tick(delta: float) -> bool:
	if not is_instance_valid(home) or not home.is_working():
		var other := _find_new_home()
		if other or not is_instance_valid(home):
			home = other
	match _state:
		State.MANUAL:
			if not _moving:
				_state = State.IDLE
				_timer = 0.0
			return false  # Unit moves us.
		State.IDLE:
			_timer -= delta
			if _timer <= 0.0:
				_timer = IDLE_CHECK
				if home == null:
					return false  # Nowhere to take goods: wait for a storage.
				_camp = _best_camp()
				if _camp:
					_state = State.TO_CAMP
				elif load_total() > 0:
					_state = State.TO_STORAGE
		State.TO_CAMP:
			_to_camp_tick(delta)
		State.LOADING:
			_timer -= delta
			if _timer <= 0.0:
				_load_from(_camp)
				_camp = null
				_priority = false  # The priority pickup is done.
				_state = State.TO_STORAGE
		State.TO_STORAGE:
			if not is_instance_valid(home):
				_state = State.IDLE
			elif not home.is_working():
				_state = State.IDLE  # Broken storage: wait for repairs or another.
			elif home.interior_rect().has_point(position):
				_state = State.UNLOADING
				_timer = UNLOAD_TIME
			else:
				_walk_to(home.centre(), 2.0, delta)
		State.UNLOADING:
			_timer -= delta
			if _timer <= 0.0:
				_unload()
				_state = State.TO_CAMP if _priority and is_instance_valid(_camp) else State.IDLE
				_timer = 0.0
	return true


func _to_camp_tick(delta: float) -> void:
	if not is_instance_valid(_camp) or _camp.is_queued_for_deletion() or (not _priority and _camp.total() == 0):
		_give_up()
		return
	var inside: Rect2 = _camp.interior_rect()
	if inside.has_point(position):
		_state = State.LOADING
		_timer = LOAD_TIME
	elif _walk_to(_camp.centre(), 2.0, delta) and not inside.has_point(position):
		_give_up()  # Can't get in: walls and door still standing.


func _give_up() -> void:
	_camp = null
	_priority = false
	_state = State.TO_STORAGE if load_total() > 0 else State.IDLE
	_timer = IDLE_CHECK


## Own finished camp holding the most goods, or null.
## The own camp holding the most; failing that, the nearest goods pile
## close to our storage.
func _best_camp():
	var best = null
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		if camp.owner_peer != owner_peer or not camp.is_complete or camp.total() == 0:
			continue
		if best == null or camp.total() > best.total():
			best = camp
	if best or not is_instance_valid(home):
		return best
	var best_dist := GoodsPile.AUTO_PICKUP_RANGE
	for pile: GoodsPile in get_tree().get_nodes_in_group("piles"):
		var dist := home.centre().distance_to(pile.position)
		if pile.total() > 0 and not pile.is_queued_for_deletion() and dist < best_dist:
			best = pile
			best_dist = dist
	return best


## Takes the biggest heaps first until full.
func _load_from(camp) -> void:
	if not is_instance_valid(camp) or camp.is_queued_for_deletion() \
			or not camp.interior_rect().has_point(position):
		return
	var new_load := cargo.duplicate()
	var space := CAPACITY - load_total()
	while space > 0 and camp.total() > 0:
		var type := 0
		for t in camp.stored.size():
			if camp.stored[t] > camp.stored[type]:
				type = t
		var taken: int = camp.take(type as ResourceNode.Type, space)
		new_load[type] += taken
		space -= taken
	cargo = new_load


## Our storage was demolished: move to another finished storage of ours, or
## none (the cart then waits).
func _find_new_home() -> Storage:
	var best: Storage = null
	var best_dist := INF
	for storage: Storage in get_tree().get_nodes_in_group("storages"):
		if storage.owner_peer != owner_peer or not storage.is_working():
			continue
		var dist := position.distance_squared_to(storage.centre())
		if dist < best_dist:
			best = storage
			best_dist = dist
	return best


func _unload() -> void:
	if not is_instance_valid(home):
		return
	for type in cargo.size():
		home.store(type as ResourceNode.Type, cargo[type])
	var empty := PackedInt32Array()
	empty.resize(ResourceNode.TYPE_NAMES.size())
	cargo = empty


func _draw() -> void:
	var colour := TEAM_COLOURS[team % TEAM_COLOURS.size()]
	var body := Rect2(Vector2(-11, -7), Vector2(22, 14))
	# Wheels, body, team-coloured rim.
	for x: float in [-7.0, 7.0]:
		draw_rect(Rect2(Vector2(x - 3, -10), Vector2(6, 3)), Color("2b2b2b"))
		draw_rect(Rect2(Vector2(x - 3, 7), Vector2(6, 3)), Color("2b2b2b"))
	draw_rect(body, Color("8a5a2b"))
	draw_rect(body, colour, false, 2.0)
	# Cargo: one small block per type carried.
	var x := -8.0
	for type in cargo.size():
		if cargo[type] > 0:
			draw_rect(Rect2(Vector2(x, -4), Vector2(4, 8)), ResourceNode.TYPE_COLOURS[type])
			x += 5.0
	if selected:
		draw_arc(Vector2.ZERO, radius() + 6.0, 0.0, TAU, 32, Color.WHITE, 2.0)
	if hp < max_hp() or selected:
		_draw_health_bar()
	if _flash_time > 0.0:
		draw_line(Vector2.ZERO, to_local(_flash_to), Color(1, 0.95, 0.6), 2.0)
