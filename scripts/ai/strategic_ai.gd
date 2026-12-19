class_name StrategicAI
extends Node
## Strategic AI: a computer-controlled enemy player. It decides what the whole
## side does (build, gather, research, defend, attack), like a human player
## giving orders. How each troop then fights (who to hit, keeping
## distance...) is not decided here: that is the tactical AI every troop
## has, whoever owns it.
##
## Lives only on the server and acts through the same server-side calls a
## player's requests end in (command_*, Game.buy_building, buy_cart,
## start_research, a barracks' gear_loadout), so it pays the same prices
## and follows the same rules.
##
## Re-evaluated every THINK_INTERVAL seconds:
## - Economy: walks BUILD_PLAN, one building at a time, saving up for the
##   next step; up to BUILDERS idle workers build it, the rest gather,
##   spread over the finished camps by GATHER_WEIGHTS. Buys extra carts,
##   sets each barracks' gear loadout to the best its tiers allow (the forge
##   on Auto makes it, carts take it to the armoury) and researches the next
##   tier in its church.
## - King: he stays at home with GUARDS troops round him and walks away
##   from enemies that come close. Losing him loses the match.
## - Defence: enemies near the base or the king, and animals attacking our
##   units, are attacked by the army.
## - Attack: once `attack_after` seconds have passed and the army has
##   `attack_size` troops, it marches on the enemy king (the win condition),
##   fighting whatever it meets on the way. It falls back to its rally
##   point when it drops below half that.

const THINK_INTERVAL := 1.0
const DEFEND_RADIUS := 320.0
const ATTACK_AFTER := 120.0
## Troops needed to start an attack, and the share left that calls it off.
const ATTACK_SIZE := 8
const RETREAT_SHARE := 0.5
## Attackers hit enemies this close to them before going on for the king.
const ENGAGE_RADIUS := 260.0
## Where the army waits: this many cells from the base centre towards the
## middle of the map (in front of the base, clear of its buildings).
const RALLY_CELLS := 18.0
const RALLY_TOLERANCE := 120.0
## Troops that stay by the king, and how far they may stray.
const GUARDS := 2
const GUARD_RADIUS := 80.0
## The king walks away from enemies this close, and home when this far out.
const KING_DANGER := 240.0
const KING_HOME_RADIUS := 160.0
const KING_FLEE_STEP := 160.0
const BUILDERS := 3
## How far (cells) from the wanted spot to look for room, and the step.
const SEARCH_CELLS := 40
const SEARCH_STEP := 2
## [building name, how many to have]: built in this order, one at a time.
## Camps are skipped when the map has none of their resource left, the
## tannery when there is no game to hunt.
const BUILD_PLAN: Array = [
	["Lumber camp", 1], ["Food gatherer", 1], ["Storage", 1], ["Quarry", 1], ["Mine", 1],
	["House", 1], ["Barracks", 1], ["Forge", 1], ["Armoury", 1],
	["House", 2], ["Tannery", 1], ["Church", 1], ["House", 3], ["Barracks", 2],
	["House", 4], ["Barracks", 3],
]
## Share of gatherers per resource type [wood, stone, food, metal]. A type
## the next building lacks, or that is below STOCK_LOW, gets
## SHORTFALL_BOOST times more; one above STOCK_HIGH gets SURPLUS_CUT of it.
const GATHER_WEIGHTS: Array[float] = [4.0, 2.0, 4.0, 2.0]
const SHORTFALL_BOOST := 3.0
const SURPLUS_CUT := 0.25
const STOCK_LOW: Array[int] = [150, 80, 200, 80]
const STOCK_HIGH := 800
## A camp whose resource is all further than this gets a new camp by the
## next cluster of it (up to MAX_CAMPS of a type).
const CAMP_REACH := 360.0
const MAX_CAMPS := 3
## While food is short, up to HUNTERS idle troops hunt game this close to
## the base; carts take the carcasses to the tannery.
const HUNTERS := 3
const HUNT_RADIUS := 900.0
## New camps keep this far from predators (wolf packs guard their ground)
## and from enemy buildings and troops.
const PREDATOR_CLEARANCE := 300.0
const ENEMY_CLEARANCE := 600.0
## Carts: at least CARTS, one more per CART_BACKLOG goods waiting in our
## camps, up to MAX_CARTS. Carts take goods by CART_GOODS (in turn), so
## the biggest heap (often wood) doesn't keep food waiting.
const CARTS := 2
const CART_BACKLOG := 150
const MAX_CARTS := 6
const CART_GOODS: Array[int] = [Cart.ALL_GOODS, ResourceNode.Type.FOOD, Cart.ALL_GOODS, ResourceNode.Type.METAL]
## Stock kept back from carts and research, so buildings and units come first.
const RESERVE := [80, 40, 80, 20]
## Research order (Research topic indices): tier 2 of both tracks, then 3.
const RESEARCH_ORDER: Array[int] = [0, 2, 1, 3]

## Owner id of this AI's units (negative, so it never clashes with a peer id).
var peer_id: int = -1
## Centre of the AI's base, in cells.
var base_cell := Vector2i.ZERO
## The match (game.gd).
var game: Node = null
## Seconds of build-up before the army may attack.
var attack_after := ATTACK_AFTER
## Troops needed to start an attack.
var attack_size := ATTACK_SIZE

var _clock := 0.0
var _think_timer := 0.0
var _attacking := false
## Our gathering workers this think, by worker: the resource type.
var _gathering: Dictionary = {}


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	_clock += delta
	_think_timer -= delta
	if _think_timer > 0.0:
		return
	_think_timer = THINK_INTERVAL
	_think()


## True while the army is out to attack.
func is_aggressive() -> bool:
	return _attacking


func base() -> Vector2:
	return NavGrid.centre_of(base_cell)


## Where the army waits between attacks.
func rally_point() -> Vector2:
	var middle := Vector2(NavGrid.map_size) * NavGrid.CELL / 2.0
	var ahead := (middle - base()).normalized() if middle.distance_to(base()) > 1.0 else Vector2.UP
	return NavGrid.clamp_to_map(base() + ahead * RALLY_CELLS * NavGrid.CELL)


func _think() -> void:
	var workers: Array[Worker] = []
	var carts: Array[Cart] = []
	var army: Array[Unit] = []
	var enemies: Array[Unit] = []
	var beasts: Array[Unit] = []
	var king: King = null
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit.is_queued_for_deletion():
			continue
		if unit is Animal:
			# Wild animals aren't the enemy player, unless they attack us.
			var prey := unit.current_target()
			if prey and prey.owner_peer == peer_id:
				beasts.append(unit)
		elif unit.owner_peer != peer_id:
			if game.is_active(unit.owner_peer):
				enemies.append(unit)
		elif unit is Worker:
			workers.append(unit)
		elif unit is King:
			king = unit
		elif unit is Cart:
			carts.append(unit)
		elif unit.can_equip() and not game.outfitter.is_fetching(unit):
			army.append(unit)  # Carts run on their own; troops fetching gear come back after.

	var own := _own_buildings()
	_manage_economy(workers, own)
	_manage_carts(carts, own)
	_manage_gear(own)
	_manage_army(army, enemies, beasts, king)


# --- Economy ---

func _manage_economy(workers: Array[Worker], own: Array[Building]) -> void:
	var site: Building = null
	for building in own:
		if building.needs_work():
			site = building  # Unfinished or damaged: build or repair it first.
			break
	var next := _next_to_build(own)
	if site == null and next != -1:
		site = _place(next)

	_gathering.clear()
	var idle: Array[Worker] = []
	var builders := 0
	for worker in workers:
		if worker.gathering_type() >= 0:
			_gathering[worker] = worker.gathering_type()
		elif worker.is_idle():
			idle.append(worker)
		elif site and worker.building_site() == site:
			builders += 1
	var camps := _finished_camps(own)
	# Builders first: idle workers, then the gatherers nearest the site.
	if site:
		var spare: Array[Worker] = idle.duplicate()
		if spare.size() < BUILDERS - builders:
			var gatherers: Array[Worker] = []
			for worker: Worker in _gathering:
				gatherers.append(worker)
			gatherers.sort_custom(func(a: Worker, b: Worker) -> bool:
				return a.position.distance_squared_to(site.centre()) < b.position.distance_squared_to(site.centre()))
			spare.append_array(gatherers)
		for worker in spare:
			if builders >= BUILDERS and not camps.is_empty():
				break
			worker.command_build(site)
			_gathering.erase(worker)
			idle.erase(worker)
			builders += 1
	if camps.is_empty():
		return
	var weights := _gather_weights(camps, Prices.of_building(next) if next != -1 else PackedInt32Array())
	for worker in idle:
		_send_gatherer(worker, _most_wanted(weights, -1), camps)
	# Move one gatherer a think towards the wanted shares.
	var over := _most_wanted(weights, 1)
	var under := _most_wanted(weights, -1)
	if over != under and _deficit(weights, under) >= 1.0:
		for worker: Worker in _gathering:
			if _gathering[worker] == over:
				_send_gatherer(worker, under, camps)
				break


## Per resource type with a finished camp: its share of gatherers, boosted
## for what `next_cost` needs beyond the stock.
func _gather_weights(camps: Dictionary, next_cost: PackedInt32Array) -> Dictionary:
	var stock: PackedInt32Array = game.stock_of(peer_id)
	var weights := {}
	var total := 0.0
	for type: int in camps:
		var weight := GATHER_WEIGHTS[type]
		if (type < next_cost.size() and next_cost[type] > stock[type]) or stock[type] < STOCK_LOW[type]:
			weight *= SHORTFALL_BOOST
		elif stock[type] > STOCK_HIGH:
			weight *= SURPLUS_CUT
		weights[type] = weight
		total += weight
	for type: int in weights:
		weights[type] /= total
	return weights


## Gatherers of `type` short of its share (negative: too many).
func _deficit(weights: Dictionary, type: int) -> float:
	var count := 0
	for worker: Worker in _gathering:
		if _gathering[worker] == type:
			count += 1
	return weights[type] * _gathering.size() - count


## The type with the largest deficit (`direction` -1) or surplus (`direction` 1).
func _most_wanted(weights: Dictionary, direction: int) -> int:
	var best := -1
	var best_value := -INF
	for type: int in weights:
		var value := _deficit(weights, type) * -direction
		if value > best_value:
			best = type
			best_value = value
	return best


## Sends `worker` to gather `type` next to its camp.
func _send_gatherer(worker: Worker, type: int, camps: Dictionary) -> void:
	var node := _nearest_resource(type, (camps[type] as Building).centre())
	if node:
		worker.command_gather(node)
		_gathering[worker] = type


func _own_buildings() -> Array[Building]:
	var out: Array[Building] = []
	for building: Building in game.buildings.get_children():
		if building.owner_peer == peer_id and not building.is_queued_for_deletion():
			out.append(building)
	return out


## The next BuildingTypes id to build: a camp by fresh resources when an
## old one has run dry (once we have a storage), else the next step of
## BUILD_PLAN; -1 when it is done.
func _next_to_build(own: Array[Building]) -> int:
	var have := {}
	for building in own:
		have[building.type_id] = have.get(building.type_id, 0) + 1
	if have.has(_type_id("Storage")):
		for type in ResourceNode.TYPE_NAMES.size():
			var camp_id := _camp_id(type)
			if have.get(camp_id, 0) > 0 and have[camp_id] < MAX_CAMPS and _camps_dry(own, type) \
					and _fresh_resource(type) != null:
				return camp_id
	for step: Array in BUILD_PLAN:
		var type_id := _type_id(step[0])
		if have.get(type_id, 0) < step[1] and _can_use(type_id):
			return type_id
	return -1


## Whether every camp of ours for `type` has none of it left in reach (and
## the map still has some).
func _camps_dry(own: Array[Building], type: int) -> bool:
	for building in own:
		if building is Camp and (building as Camp).accepts == type:
			var node := _nearest_resource(type, building.centre())
			if node == null or node.position.distance_to(building.centre()) <= CAMP_REACH:
				return false
	return true


static func _camp_id(type: int) -> int:
	for id in BuildingTypes.LIST.size():
		if BuildingTypes.LIST[id]["accepts"] == type and BuildingTypes.LIST[id]["scene"] == BuildingTypes.CAMP_SCENE:
			return id
	return -1


## Whether building `type_id` makes sense on this map.
func _can_use(type_id: int) -> bool:
	var accepts: int = BuildingTypes.LIST[type_id]["accepts"]
	if accepts >= 0:
		return _nearest_resource(accepts, base()) != null
	if accepts == Camp.NONE:  # Tannery: needs game to hunt.
		return get_tree().get_nodes_in_group("units").any(func(u: Node) -> bool: return u is Animal) \
			or get_tree().get_nodes_in_group("resources").any(func(r: Node) -> bool: return r is Carcass)
	return true


## Finished camps by the resource type they take (one each is enough).
func _finished_camps(own: Array[Building]) -> Dictionary:
	var out := {}
	for building in own:
		if building is Camp and building.is_complete and (building as Camp).accepts >= 0:
			out[(building as Camp).accepts] = building
	return out


## Buys a cart when goods pile up in our camps, and gives each cart its
## goods (CART_GOODS).
func _manage_carts(carts: Array[Cart], own: Array[Building]) -> void:
	var backlog := 0
	for building in own:
		if building is Camp:
			backlog += (building as Camp).total()
	@warning_ignore("integer_division")
	var wanted := clampi(CARTS + backlog / CART_BACKLOG, CARTS, MAX_CARTS)
	if carts.size() < wanted and game.can_pay(peer_id, Prices.of_cart()):
		for building in own:
			if building is Storage and game.buy_cart(peer_id, building as Storage):
				break
	for i in carts.size():
		var goods := CART_GOODS[i % CART_GOODS.size()]
		if carts[i].goods != goods:
			carts[i].set_orders(carts[i].job, goods)


## Places a blueprint of `type_id` as close as it fits to where it belongs:
## next to the nearest cluster of its resource (camps), or the base centre.
## Returns null if there is no room or we can't pay yet.
func _place(type_id: int) -> Building:
	var accepts: int = BuildingTypes.LIST[type_id]["accepts"]
	var centre := base_cell
	if accepts >= 0:
		var node := _fresh_resource(accepts)
		if node == null:
			return null
		centre = NavGrid.cell_of(node.position)
	if not game.can_pay(peer_id, Prices.of_building(type_id)):
		return null  # Save up: the plan waits for this one.
	@warning_ignore("integer_division")
	var half := BuildingTypes.size_of(type_id) / 2
	for ring in range(0, SEARCH_CELLS + 1, SEARCH_STEP):
		for dx in range(-ring, ring + 1, SEARCH_STEP):
			for dy in range(-ring, ring + 1, SEARCH_STEP):
				if maxi(absi(dx), absi(dy)) != ring:
					continue  # Only this ring: closest spots first.
				var origin := centre + Vector2i(dx, dy) - half
				# A free cell around it, so packed buildings never block each other's doors.
				if game.can_place(type_id, origin, peer_id, Vector2i.ZERO, 1):
					return game.buy_building(peer_id, type_id, origin)
	return null


func _affordable(cost: PackedInt32Array) -> bool:
	var stock: PackedInt32Array = game.stock_of(peer_id)
	for type in cost.size():
		if stock[type] < cost[type] + RESERVE[type]:
			return false
	return true


static func _type_id(building_name: String) -> int:
	for id in BuildingTypes.LIST.size():
		if BuildingTypes.LIST[id]["name"] == building_name:
			return id
	return -1


# --- Gear and research ---

## Barracks loadouts follow our tiers; an idle church researches the next one.
func _manage_gear(own: Array[Building]) -> void:
	var weapons: int = game.gear_tier(peer_id, Gear.Track.WEAPONS)
	var armour: int = game.gear_tier(peer_id, Gear.Track.ARMOUR)
	var index := 0
	for building in own:
		if building is Barracks:
			var wanted := loadout_for(index, weapons, armour)
			if (building as Barracks).gear_loadout != wanted:
				(building as Barracks).gear_loadout = wanted
			index += 1
		elif building is Church and (building as Church).researching == Research.NONE and building.is_working():
			for topic in RESEARCH_ORDER:
				if Research.is_next(topic, game.tiers_of(peer_id)) and not game.is_researching(peer_id, topic) \
						and _affordable(Research.cost(topic)):
					game.start_research(peer_id, building as Church, topic)
					break


## The gear for our `index`-th barracks: even ones melee, odd ones ranged,
## the best of each the tiers allow. [weapon, armour, shield] as Equipment
## values.
static func loadout_for(index: int, weapons: int, armour: int) -> PackedInt32Array:
	var weapon: int
	if index % 2 == 1:
		weapon = Equipment.Weapon.CROSSBOW if weapons >= 2 else Equipment.Weapon.BOW
	elif weapons >= 3:
		weapon = Equipment.Weapon.HALBERD
	elif weapons >= 2:
		weapon = Equipment.Weapon.SWORD
	else:
		weapon = Equipment.Weapon.SPEAR
	var armor: int = Equipment.Armor.GAMBESON
	if armour >= 3:
		armor = Equipment.Armor.HALF_PLATE
	elif armour >= 2:
		armor = Equipment.Armor.MAIL
	var shield: int = Equipment.Shield.NONE
	if Gear.tier(Gear.item_of(Gear.Kind.SHIELD, Equipment.Shield.ROUND)) <= armour \
			and Equipment.is_valid(weapon, armor, Equipment.Shield.ROUND):
		shield = Equipment.Shield.ROUND
	return PackedInt32Array([weapon, armor, shield])


# --- Army and king ---

func _manage_army(army: Array[Unit], enemies: Array[Unit], beasts: Array[Unit], king: King) -> void:
	var guards := _guards(army, king)
	var free_army: Array[Unit] = []
	for unit in army:
		if unit not in guards:
			free_army.append(unit)

	if king:
		var danger := _nearest(enemies, king.position, KING_DANGER)
		if danger:
			_flee(king, danger)
			for guard in guards:
				if not guard.is_attacking():
					guard.command_attack(danger)
		else:
			if king.is_idle() and king.position.distance_to(base()) > KING_HOME_RADIUS:
				king.command_move(base())
			for guard in guards:
				if guard.is_idle() and guard.position.distance_to(king.position) > GUARD_RADIUS:
					guard.command_move(king.position)

	if army.size() >= attack_size and _clock >= attack_after:
		_attacking = true
	elif army.size() < ceili(attack_size * RETREAT_SHARE):
		_attacking = false

	var threat := _nearest(enemies, base(), DEFEND_RADIUS)
	if threat == null and king:
		threat = _nearest(enemies, king.position, KING_DANGER * 1.5)
	if threat == null:
		threat = _nearest(beasts, base(), INF)  # An animal hunting our workers.
	if threat:
		for unit in free_army:
			if not unit.is_attacking():
				unit.command_attack(threat)
	elif _attacking:
		var target_king := _enemy_king(enemies)
		for unit in free_army:
			if unit.is_attacking():
				continue
			var target := _nearest(enemies, unit.position, ENGAGE_RADIUS)
			if target == null:
				target = target_king if target_king else _nearest(enemies, unit.position, INF)
			if target:
				unit.command_attack(target)
	else:
		_rally(_hunt(free_army))


## While food is short and we have a tannery, up to HUNTERS idle troops go
## after the game nearest the base. Returns the troops left for the rally.
func _hunt(army: Array[Unit]) -> Array[Unit]:
	var hunting := 0
	for unit in army:
		if unit.current_target() is Animal:
			hunting += 1
	if game.stock_of(peer_id)[ResourceNode.Type.FOOD] >= STOCK_LOW[ResourceNode.Type.FOOD] \
			or not _own_buildings().any(func(b: Building) -> bool: return b is Tannery and b.is_complete):
		return army
	var prey: Unit = null
	var prey_dist := HUNT_RADIUS
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit is Animal and not unit.is_queued_for_deletion() and base().distance_to(unit.position) < prey_dist:
			prey = unit
			prey_dist = base().distance_to(unit.position)
	var rest: Array[Unit] = []
	for unit in army:
		if prey and hunting < HUNTERS and unit.is_idle():
			unit.command_attack(prey)
			hunting += 1
		elif not unit.current_target() is Animal:
			rest.append(unit)
	return rest


## The GUARDS troops nearest the king (none without a king).
func _guards(army: Array[Unit], king: King) -> Array[Unit]:
	var out: Array[Unit] = []
	if king == null or army.size() <= GUARDS:
		return out
	var sorted := army.duplicate()
	sorted.sort_custom(func(a: Unit, b: Unit) -> bool:
		return a.position.distance_squared_to(king.position) < b.position.distance_squared_to(king.position))
	for i in GUARDS:
		out.append(sorted[i])
	return out


## The king steps away from `danger`, towards home if that is away from it.
func _flee(king: King, danger: Unit) -> void:
	var away := (king.position - danger.position).normalized()
	var home := base() - king.position
	if home.length() > 1.0 and home.normalized().dot(away) > 0.0:
		away = (away + home.normalized()).normalized()
	king.command_move(NavGrid.clamp_to_map(king.position + away * KING_FLEE_STEP))


func _enemy_king(enemies: Array[Unit]) -> Unit:
	var best: Unit = null
	for unit in enemies:
		if unit is King and (best == null or base().distance_to(unit.position) < base().distance_to(best.position)):
			best = unit
	return best


## Sends idle army units that wandered off back to the rally point.
func _rally(army: Array[Unit]) -> void:
	var rally := rally_point()
	var strays: Array[Unit] = []
	for unit in army:
		if unit.is_idle() and unit.position.distance_to(rally) > RALLY_TOLERANCE:
			strays.append(unit)
	if strays.is_empty():
		return
	var slots := Formation.plan(strays, rally)
	for unit in strays:
		unit.command_move(slots[unit])


## The resource of `type` nearest the base that no camp of ours reaches.
## Away from danger (_danger_spots) unless it is our first camp of `type`.
func _fresh_resource(type: int) -> ResourceNode:
	var camps: Array[Building] = []
	for building in _own_buildings():
		if building is Camp and (building as Camp).accepts == type:
			camps.append(building)
	var danger: Array[Vector3] = []
	if not camps.is_empty():
		danger = _danger_spots()
	var best: ResourceNode = null
	var best_dist := INF
	for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
		if node.is_depleted() or node.type != type or node is Carcass \
				or camps.any(func(c: Building) -> bool: return c.centre().distance_to(node.position) <= CAMP_REACH) \
				or danger.any(func(d: Vector3) -> bool: return Vector2(d.x, d.y).distance_to(node.position) < d.z):
			continue
		var dist := base().distance_squared_to(node.position)
		if dist < best_dist:
			best = node
			best_dist = dist
	return best


## Where gatherers would get hurt, as (x, y, radius): predators, enemy
## troops and enemy buildings.
func _danger_spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit is Animal:
			if (unit as Animal).temper() == Animal.Temper.PREDATOR:
				out.append(Vector3(unit.position.x, unit.position.y, PREDATOR_CLEARANCE))
		elif unit.owner_peer != peer_id and unit.can_equip():
			out.append(Vector3(unit.position.x, unit.position.y, ENEMY_CLEARANCE))
	for building: Building in game.buildings.get_children():
		if building.owner_peer != peer_id:
			var at := building.centre()
			out.append(Vector3(at.x, at.y, ENEMY_CLEARANCE))
	return out


## Nearest resource of `type` to `from`, or of any type if `type` is -1.
func _nearest_resource(type: int, from: Vector2) -> ResourceNode:
	var best: ResourceNode = null
	var best_dist := INF
	for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
		if node.is_depleted() or (type >= 0 and node.type != type) or node is Carcass:
			continue
		var dist := from.distance_squared_to(node.position)
		if dist < best_dist:
			best = node
			best_dist = dist
	return best


static func _nearest(units: Array[Unit], from: Vector2, max_dist: float) -> Unit:
	var best: Unit = null
	var best_dist := max_dist
	for unit in units:
		var dist := from.distance_to(unit.position)
		if dist <= best_dist:
			best = unit
			best_dist = dist
	return best
