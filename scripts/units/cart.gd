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
##
## Carcasses: with an own Tannery that has room, the cart takes turns
## between camps and the nearest carcass lying within CARCASS_RANGE of the
## tannery; it loads the whole carcass and drops it in the tannery's queue.
## A right-click on a carcass hauls that one.

const CART_HP := 150
const CART_RADIUS := 11.0
const CART_SPEED := 110.0
const CAPACITY := 40
const LOAD_TIME := 1.0
const UNLOAD_TIME := 1.0
## How often an idle cart looks for a camp with goods.
const IDLE_CHECK := 1.0
## Carts fetch carcasses on their own up to this far from the tannery.
const CARCASS_RANGE := 900.0
## How close the cart gets to a carcass to load it.
const CARCASS_REACH := 24.0

enum State { IDLE, TO_CAMP, LOADING, TO_STORAGE, UNLOADING, MANUAL,
		TO_CARCASS, LOADING_CARCASS, TO_TANNERY, UNLOADING_CARCASS }

## Load per ResourceNode.Type. Replicated so every peer can draw it.
@export var cargo := PackedInt32Array():
	set(value):
		cargo = value
		queue_redraw()

## Animal.Species of the carcass on board, or -1. Replicated (drawn).
@export var carcass_species := -1:
	set(value):
		carcass_species = value
		queue_redraw()

## Server only: the storage this cart belongs to.
var home: Storage = null

var _state := State.IDLE
## Where we load: a Camp or a GoodsPile (both have total, take, stored,
## centre and interior_rect).
var _camp = null
var _priority := false
var _timer := 0.0
## Carcass run: the carcass we go for, what is left in the one on board,
## and the tannery it goes to.
var _carcass: Carcass = null
var _carcass_amount := 0
var _tannery: Tannery = null
## Take turns: after a camp trip, look for a carcass first.
var _carcass_turn := false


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


func has_carcass() -> bool:
	return carcass_species >= 0


## Server only: the tannery this cart is taking (or fetching) a carcass for.
func tannery_target() -> Tannery:
	return _tannery if is_instance_valid(_tannery) else null


## Server only: the carcass this cart is going to load.
func carcass_target() -> Carcass:
	return _carcass if is_instance_valid(_carcass) else null


## Server only: haul this carcass to our tannery. Any goods on board stay.
func command_haul(carcass: Carcass) -> void:
	_clear_orders()
	_camp = null
	_priority = false
	_tannery = null
	_carcass = carcass
	_state = State.TO_TANNERY if has_carcass() else State.TO_CARCASS


## Server only: priority pickup from this camp (own or enemy). If the cart
## is full it unloads first.
func command_pickup(camp) -> void:
	_clear_orders()
	_carcass = null
	_camp = camp
	_priority = true
	_state = State.TO_STORAGE if load_total() >= CAPACITY else State.TO_CAMP


## Server only: drive home, unload and resume the loop.
func command_go_home() -> void:
	_clear_orders()
	_carcass = null
	_camp = null
	_priority = false
	_state = State.TO_STORAGE if load_total() > 0 else State.IDLE
	if _state == State.IDLE and is_instance_valid(home):
		command_move(home.centre())


## Manual move: the cart drives there, then resumes its loop.
func command_move(point: Vector2) -> void:
	_carcass = null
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
				if has_carcass() and _find_tannery() != null:
					_state = State.TO_TANNERY
					return true
				if home == null:
					return false  # Nowhere to take goods: wait for a storage.
				if _carcass_turn and _carcass_job():
					return true
				_camp = _best_camp()
				if _camp:
					_state = State.TO_CAMP
					_carcass_turn = true
				elif load_total() > 0:
					_state = State.TO_STORAGE
				else:
					_carcass_job()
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
		State.TO_CARCASS, State.LOADING_CARCASS, State.TO_TANNERY, State.UNLOADING_CARCASS:
			_carcass_tick(delta)
	return true


# --- Carcasses ---

func _carcass_tick(delta: float) -> void:
	match _state:
		State.TO_CARCASS:
			if not is_instance_valid(_carcass) or _carcass.is_depleted():
				_end_carcass_run()
			elif position.distance_to(_carcass.position) <= CARCASS_REACH:
				_state = State.LOADING_CARCASS
				_timer = LOAD_TIME
			elif _walk_to(_carcass.position, CARCASS_REACH * 0.5, delta) \
					and position.distance_to(_carcass.position) > CARCASS_REACH:
				_end_carcass_run()  # Can't reach it.
		State.LOADING_CARCASS:
			_timer -= delta
			if _timer > 0.0:
				return
			if is_instance_valid(_carcass) and not _carcass.is_depleted() \
					and position.distance_to(_carcass.position) <= CARCASS_REACH * 1.5:
				carcass_species = _carcass.species
				_carcass_amount = _carcass.take(_carcass.amount)  # Removes it.
				_carcass = null
				_state = State.TO_TANNERY
			else:
				_end_carcass_run()
		State.TO_TANNERY:
			var tannery := _find_tannery()
			if not has_carcass() or tannery == null:
				_end_carcass_run()
			elif tannery.interior_rect().has_point(position):
				_state = State.UNLOADING_CARCASS
				_timer = UNLOAD_TIME
			elif _walk_to(tannery.centre(), 2.0, delta) and not tannery.interior_rect().has_point(position):
				_end_carcass_run()  # Can't get in.
		State.UNLOADING_CARCASS:
			_timer -= delta
			if _timer > 0.0:
				return
			var tannery := tannery_target()
			if tannery and tannery.interior_rect().has_point(position) \
					and tannery.add_carcass(carcass_species, _carcass_amount):
				carcass_species = -1
				_carcass_amount = 0
				_carcass_turn = false
			_end_carcass_run()


## Back to the loop; a carcass still on board is tried again later.
func _end_carcass_run() -> void:
	_carcass = null
	_tannery = null
	_state = State.IDLE
	_timer = IDLE_CHECK


## Picks the nearest carcass near a tannery of ours with room, that no other
## cart is fetching. Only with an empty cart. Sets the state; false if none.
func _carcass_job() -> bool:
	if load_total() > 0 or has_carcass():
		return false
	var best: Carcass = null
	var best_tannery: Tannery = null
	var best_dist := INF
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		var tannery := camp as Tannery
		if tannery == null or _room_in(tannery) <= 0:
			continue
		for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
			var carcass := node as Carcass
			if carcass == null or carcass.is_depleted() or _claimed(carcass):
				continue
			if carcass.position.distance_to(tannery.centre()) > CARCASS_RANGE:
				continue
			var dist := position.distance_to(carcass.position)
			if dist < best_dist:
				best = carcass
				best_tannery = tannery
				best_dist = dist
	if best == null:
		return false
	_carcass = best
	_tannery = best_tannery
	_state = State.TO_CARCASS
	return true


## Free places in an own working tannery's queue, less the carcasses other
## carts are bringing it. 0 for anyone else's.
func _room_in(tannery: Tannery) -> int:
	if tannery.owner_peer != owner_peer or not tannery.is_working() or tannery.is_queued_for_deletion():
		return 0
	var room := Tannery.QUEUE_SIZE - tannery.queued()
	for cart: Cart in get_tree().get_nodes_in_group("carts"):
		if cart != self and cart.tannery_target() == tannery \
				and (cart.has_carcass() or cart.carcass_target() != null):
			room -= 1
	return room


func _claimed(carcass: Carcass) -> bool:
	for cart: Cart in get_tree().get_nodes_in_group("carts"):
		if cart != self and cart.carcass_target() == carcass:
			return true
	return false


## The tannery our carcass goes to: the chosen one while it has room, else
## the nearest own one with room. Null if none.
func _find_tannery() -> Tannery:
	if is_instance_valid(_tannery) and _room_in(_tannery) > 0:
		return _tannery
	_tannery = null
	var best_dist := INF
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		var tannery := camp as Tannery
		if tannery == null or _room_in(tannery) <= 0:
			continue
		var dist := position.distance_squared_to(tannery.centre())
		if dist < best_dist:
			_tannery = tannery
			best_dist = dist
	return _tannery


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
	draw_circle(Vector2.ZERO, radius(), Color(colour, 0.35))
	draw_arc(Vector2.ZERO, radius(), 0.0, TAU, 24, Color(colour, 0.8), 1.5)
	Sprites.draw_centred(self, "units/cart", Vector2.ZERO, facing + Sprites.FACING_OFFSET, colour)
	if carcass_species >= 0:
		Sprites.draw_centred(self, "resources/%s_carcass" % Animal.NAMES[carcass_species].to_lower(),
				Vector2.ZERO, facing + Sprites.FACING_OFFSET, Color.WHITE, 0.5)
	# Cargo: one small icon per type carried.
	var x := -8.0
	for type in cargo.size():
		if cargo[type] > 0:
			Sprites.draw_centred(self, Sprites.resource_icon(type), Vector2(x, 0), 0.0, Color.WHITE, 0.2)
			x += 6.0
	if selected:
		draw_arc(Vector2.ZERO, radius() + 6.0, 0.0, TAU, 32, Color.WHITE, 2.0)
	if hp < max_hp() or selected:
		_draw_health_bar()
	if _flash_time > 0.0:
		draw_line(Vector2.ZERO, to_local(_flash_to), Color(1, 0.95, 0.6), 2.0)
