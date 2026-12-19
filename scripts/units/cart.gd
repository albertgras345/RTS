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
## Jobs: idle carts take turns between four: hauling from camps (as above),
## bringing the forge the wood, food and metal it still wants from their
## storage, taking finished gear from the forge to the nearest own armoury,
## and taking carcasses to a tannery (below). Gear has its own room (GEAR_CAPACITY items) and always goes to an
## armoury; a right-click on an enemy armoury or any forge picks its gear up.
##
## Orders (the cart panel): `job` limits the jobs it takes turns at, `goods`
## limits camp and pile hauling to one resource, and `route` (building names,
## set with Ctrl+right-click) limits it to those camps and forges. A storage
## can buy more carts (Storage.MAX_CARTS); bought ones share its jobs.
## Carcass runs count as camp work for `job`, and the route must list the
## tannery.
##
## Carcasses: with an own Tannery that has room, a carcass run goes for the
## nearest carcass lying within CARCASS_RANGE of the tannery; it loads the whole carcass and drops it in the tannery's queue.
## A right-click on a carcass hauls that one.

const CART_HP := 150
const CART_RADIUS := 11.0
const CART_SPEED := 110.0
const CAPACITY := 40
## Items of gear a cart carries, besides its goods.
const GEAR_CAPACITY := 10
## A forge supply run only starts for at least this much (or all it wants).
const MIN_SUPPLY := 10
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
## Which jobs an idle cart takes turns at.
enum Job { AUTO, CAMPS, FORGE }
const JOB_NAMES: Array[String] = ["All jobs", "Camps only", "Forge only"]
## `goods` value: every resource.
const ALL_GOODS := -1
## Most buildings a route can list.
const MAX_ROUTE := 8

## Load per ResourceNode.Type. Replicated so every peer can draw it.
@export var cargo := PackedInt32Array():
	set(value):
		cargo = value
		queue_redraw()
## Gear per Gear item. Replicated.
@export var gear_cargo := PackedInt32Array():
	set(value):
		gear_cargo = value
		queue_redraw()

## Orders, replicated so the cart panel shows them.
@export var job := Job.AUTO
## A ResourceNode.Type, or ALL_GOODS.
@export var goods := ALL_GOODS
## Names of the camps and forges this cart serves; empty = all of ours.
@export var route := PackedStringArray():
	set(value):
		route = value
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
## centre and interior_rect), our Storage (forge supply), or a Forge or
## Armoury (gear).
var _camp = null
var _priority := false
var _timer := 0.0
## Carcass run: the carcass we go for, what is left in the one on board,
## and the tannery it goes to.
var _carcass: Carcass = null
var _carcass_amount := 0
var _tannery: Tannery = null
## Forge supply run: the forge the goods go to, and what we take for it
## from the storage (other carts subtract it from what the forge wants).
var _dest: Forge = null
var _want := PackedInt32Array()
## Which job an idle cart tries first (see _choose_job).
var _turn := 0


func _ready() -> void:
	add_to_group("carts")
	if cargo.size() != ResourceNode.TYPE_NAMES.size():
		var empty := PackedInt32Array()
		empty.resize(ResourceNode.TYPE_NAMES.size())
		cargo = empty
	if gear_cargo.size() != Gear.count():
		gear_cargo = Gear.empty()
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


func gear_total() -> int:
	return Gear.total(gear_cargo)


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
	_drop_supply()
	_camp = null
	_priority = false
	_tannery = null
	_carcass = carcass
	_state = State.TO_TANNERY if has_carcass() else State.TO_CARCASS
## Server only: the forge this cart is supplying, or null.
func supplying() -> Forge:
	return _dest if is_instance_valid(_dest) else null


## Server only: what this cart takes (or carries) to the forge it supplies.
func supply_load() -> PackedInt32Array:
	return _want


func _drop_supply() -> void:
	_dest = null
	_want = PackedInt32Array()


## Server only: new orders. Out-of-range values are ignored.
func set_orders(new_job: int, new_goods: int) -> void:
	if new_job >= 0 and new_job < Job.size():
		job = new_job as Job
	if new_goods == ALL_GOODS or (new_goods >= 0 and new_goods < ResourceNode.TYPE_NAMES.size()):
		goods = new_goods


## Server only: adds `building` to the route, or takes it off if it is
## there. Returns false if the route is full.
func toggle_route(building: Building) -> bool:
	var names := route.duplicate()
	var at := names.find(building.name)
	if at >= 0:
		names.remove_at(at)
	elif names.size() >= MAX_ROUTE:
		return false
	else:
		names.append(building.name)
	route = names
	return true


## True if the route allows this camp, forge or pile.
func serves(source) -> bool:
	if route.is_empty():
		return true
	return source is Building and route.has(String(source.name))


## How much of what we haul (all goods, or only `goods`) a camp or pile has.
func haulable(source) -> int:
	if goods == ALL_GOODS:
		return source.total()
	return source.stored[goods] if goods < source.stored.size() else 0


## Server only: drops route names of buildings that are gone.
func _prune_route() -> void:
	if route.is_empty():
		return
	var alive := PackedStringArray()
	for group in ["camps", "forges"]:
		for building: Building in get_tree().get_nodes_in_group(group):
			if route.has(String(building.name)) and not building.is_queued_for_deletion():
				alive.append(building.name)
	if alive.size() != route.size():
		var kept := PackedStringArray()
		for building_name in route:
			if alive.has(building_name):
				kept.append(building_name)
		route = kept


## Server only: priority pickup from this camp (own or enemy). If the cart
## is full it unloads first.
func command_pickup(camp) -> void:
	_clear_orders()
	_carcass = null
	_drop_supply()
	_camp = camp
	_priority = true
	var full := gear_total() >= GEAR_CAPACITY if _is_gear_source(camp) else load_total() >= CAPACITY
	_state = State.TO_STORAGE if full else State.TO_CAMP


## Server only: drive home, unload and resume the loop.
func command_go_home() -> void:
	_clear_orders()
	_carcass = null
	_drop_supply()
	_camp = null
	_priority = false
	_state = State.TO_STORAGE if load_total() > 0 else State.IDLE
	if _state == State.IDLE and is_instance_valid(home):
		command_move(home.centre())


## Manual move: the cart drives there, then resumes its loop.
func command_move(point: Vector2) -> void:
	_carcass = null
	_drop_supply()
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
				_prune_route()
				if not _choose_job() and _drop_target() != null:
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
			var target := _drop_target()
			if target == null:
				_state = State.IDLE  # Broken storage: wait for repairs or another.
				_drop_supply()
			elif target.interior_rect().has_point(position):
				_state = State.UNLOADING
				_timer = UNLOAD_TIME
			else:
				_walk_to(target.centre(), 2.0, delta)
		State.UNLOADING:
			_timer -= delta
			if _timer <= 0.0:
				var target := _drop_target()
				if target and target.interior_rect().has_point(position):
					_unload_into(target)
				if _drop_target() != null and target != _drop_target():
					_state = State.TO_STORAGE  # Gear and goods go to different places.
				else:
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
			_end_carcass_run()


## Back to the loop; a carcass still on board is tried again later.
func _end_carcass_run() -> void:
	_carcass = null
	_tannery = null
	_state = State.IDLE
	_timer = IDLE_CHECK


## Picks the nearest carcass near a tannery of ours with room, that no other
## cart is fetching, on our route. Only with an empty cart. Sets the state;
## false if none.
func _carcass_job() -> bool:
	if load_total() > 0 or gear_total() > 0 or has_carcass():
		return false
	var best: Carcass = null
	var best_tannery: Tannery = null
	var best_dist := INF
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		var tannery := camp as Tannery
		if tannery == null or _room_in(tannery) <= 0 or not serves(tannery):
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
	if not is_instance_valid(_camp) or _camp.is_queued_for_deletion() or (not _priority and _source_empty(_camp)):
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
	if load_total() == 0:
		_drop_supply()
	_state = State.TO_STORAGE if _drop_target() != null else State.IDLE
	_timer = IDLE_CHECK


## Sources a cart loads gear from (piles may hold both).
static func _is_gear_source(source) -> bool:
	return source is Forge or source is Armoury


## Nothing left there for us.
func _source_empty(source) -> bool:
	if source is Storage:
		return false  # A supply run: _load_from takes what is there.
	if _is_gear_source(source):
		return source.gear_total() == 0
	return haulable(source) == 0


## Picks the next job, taking turns: camps, forge supply, forge gear.
## Returns false if there is nothing to do.
func _choose_job() -> bool:
	for i in 4:
		var kind := (_turn + i) % 4
		# Carcass runs (3) count as camp work.
		if (job == Job.CAMPS and kind in [1, 2]) or (job == Job.FORGE and kind in [0, 3]):
			continue
		if kind == 3:
			if _carcass_job():
				_turn = 0
				return true
			continue
		var found := false
		match kind:
			0:
				var camp = _best_camp()
				if camp:
					_camp = camp
					found = true
			1:
				found = _supply_job()
			2:
				found = _gear_job()
		if found:
			_turn = kind + 1
			_state = State.TO_CAMP
			return true
	return false


## Forge supply: the own working forge that wants the most of what our
## storage has (with the unbanked stock, see Storage.available). Only with an empty cart.
func _supply_job() -> bool:
	if load_total() > 0 or gear_total() > 0 or not is_instance_valid(home) or not home.is_working():
		return false
	var best: Forge = null
	var best_want := PackedInt32Array()
	for forge: Forge in get_tree().get_nodes_in_group("forges"):
		if forge.owner_peer != owner_peer or not forge.is_working() or forge.is_queued_for_deletion() \
				or not serves(forge):
			continue
		var need := forge.wants()
		for cart: Cart in get_tree().get_nodes_in_group("carts"):
			if cart != self and cart.supplying() == forge:
				var carried := cart.supply_load()
				for type in mini(carried.size(), need.size()):
					need[type] = maxi(need[type] - carried[type], 0)
		# What the storage has of it, shared out in proportion if it is more
		# than a load.
		var want := PackedInt32Array()
		want.resize(need.size())
		var need_total := 0
		var want_total := 0
		for type in need.size():
			want[type] = mini(need[type], home.available(type as ResourceNode.Type))
			need_total += need[type]
			want_total += want[type]
		if want_total > CAPACITY:
			var scaled_total := 0
			for type in want.size():
				@warning_ignore("integer_division")
				want[type] = want[type] * CAPACITY / want_total
				scaled_total += want[type]
			want_total = scaled_total
		if want_total == 0 or (want_total < MIN_SUPPLY and want_total < need_total):
			continue
		if best == null or want_total > Gear.total(best_want):
			best = forge
			best_want = want
	if best == null:
		return false
	_camp = home
	_dest = best
	_want = best_want
	return true


## Finished gear: the own forge holding the most that no other cart is
## fetching, if we have an armoury to take it to. Only with an empty cart.
func _gear_job() -> bool:
	if load_total() > 0 or gear_total() > 0 or _nearest_armoury() == null:
		return false
	var best: Forge = null
	for forge: Forge in get_tree().get_nodes_in_group("forges"):
		if forge.owner_peer != owner_peer or not forge.is_complete or forge.gear_total() == 0 \
				or forge.is_queued_for_deletion() or not serves(forge):
			continue
		var taken := false
		for cart: Cart in get_tree().get_nodes_in_group("carts"):
			if cart != self and cart._camp == forge:
				taken = true
		if not taken and (best == null or forge.gear_total() > best.gear_total()):
			best = forge
	if best == null:
		return false
	_camp = best
	return true


## Our nearest working armoury, or null.
func _nearest_armoury() -> Armoury:
	var best: Armoury = null
	var best_dist := INF
	for armoury: Armoury in get_tree().get_nodes_in_group("armouries"):
		if armoury.owner_peer != owner_peer or not armoury.is_working() or armoury.is_queued_for_deletion():
			continue
		var dist := position.distance_squared_to(armoury.centre())
		if dist < best_dist:
			best = armoury
			best_dist = dist
	return best


## Where what we carry goes: gear to an armoury, a supply run to its forge,
## other goods home to the storage. Null if there is nowhere to take it.
func _drop_target() -> Building:
	if gear_total() > 0:
		var armoury := _nearest_armoury()
		if armoury:
			return armoury
	if load_total() > 0:
		if is_instance_valid(_dest) and _dest.is_working() and not _dest.is_queued_for_deletion():
			return _dest
		if is_instance_valid(home) and home.is_working():
			return home
	return null


## The own camp (on our route, if any) holding the most of what we haul;
## failing that, without a route, the nearest goods pile close to our storage.
func _best_camp():
	var best = null
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		if camp.owner_peer != owner_peer or not camp.is_complete or haulable(camp) == 0 or not serves(camp):
			continue
		if best == null or haulable(camp) > haulable(best):
			best = camp
	if best or not is_instance_valid(home) or not route.is_empty():
		return best
	var best_dist := GoodsPile.AUTO_PICKUP_RANGE
	for pile: GoodsPile in get_tree().get_nodes_in_group("piles"):
		var dist := home.centre().distance_to(pile.position)
		if haulable(pile) > 0 and not pile.is_queued_for_deletion() and dist < best_dist:
			best = pile
			best_dist = dist
	return best


## Takes the biggest heaps first until full. From our storage, only what
## the forge we supply wants.
func _load_from(camp) -> void:
	if not is_instance_valid(camp) or camp.is_queued_for_deletion() \
			or not camp.interior_rect().has_point(position):
		return
	if camp is GoodsPile or _is_gear_source(camp):
		var gear_room := GEAR_CAPACITY - gear_total()
		if gear_room > 0 and camp.gear_total() > 0:
			var got: PackedInt32Array = camp.take_gear(gear_room)
			var new_gear := gear_cargo.duplicate()
			for item in got.size():
				new_gear[item] += got[item]
			gear_cargo = new_gear
		if _is_gear_source(camp) or camp.is_queued_for_deletion():
			return
	var new_load := cargo.duplicate()
	var space := CAPACITY - load_total()
	if camp is Storage:
		for type in mini(_want.size(), new_load.size()):
			var taken: int = camp.take(type as ResourceNode.Type, mini(_want[type], space))
			new_load[type] += taken
			space -= taken
		_want = new_load.duplicate()  # What really comes, for the other carts.
		cargo = new_load
		return
	# A priority pickup takes everything; otherwise only the goods we haul.
	var only := goods if not _priority else ALL_GOODS
	while space > 0:
		var type := 0 if only == ALL_GOODS else only
		for t in camp.stored.size():
			if only == ALL_GOODS and camp.stored[t] > camp.stored[type]:
				type = t
		if camp.stored[type] <= 0:
			break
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


func _unload_into(target: Building) -> void:
	if target is Armoury:
		(target as Armoury).store_gear(gear_cargo)
		gear_cargo = Gear.empty()
		return
	for type in cargo.size():
		if target is Forge:
			(target as Forge).store(type as ResourceNode.Type, cargo[type])
		elif target is Storage:
			(target as Storage).store(type as ResourceNode.Type, cargo[type])
	var empty := PackedInt32Array()
	empty.resize(ResourceNode.TYPE_NAMES.size())
	cargo = empty
	_drop_supply()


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
	if gear_total() > 0:
		draw_rect(Rect2(Vector2(x - 2.0, -2.0), Vector2(5, 5)), Color("b8bcc2"))
	if selected:
		draw_arc(Vector2.ZERO, radius() + 6.0, 0.0, TAU, 32, Color.WHITE, 2.0)
		_draw_route(colour)
	if hp < max_hp() or selected:
		_draw_health_bar()
	if _flash_time > 0.0:
		draw_line(Vector2.ZERO, to_local(_flash_to), Color(1, 0.95, 0.6), 2.0)


## While selected: a faint line to each building on the route.
func _draw_route(colour: Color) -> void:
	if route.is_empty():
		return
	for group in ["camps", "forges"]:
		for building: Building in get_tree().get_nodes_in_group(group):
			if route.has(String(building.name)):
				draw_line(Vector2.ZERO, to_local(building.centre()), Color(colour, 0.5), 1.5)
