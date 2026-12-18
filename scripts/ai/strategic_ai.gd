class_name StrategicAI
extends Node
## Strategic AI: a computer-controlled enemy player. It decides what the whole
## side does (build, gather, defend, attack), like a human player giving
## orders. How each troop then fights (who to hit, keeping distance...) is
## not decided here: that is the tactical AI every troop has, whoever owns it.
##
## Lives only on the server and gives its units the same server-side orders a
## player's requests would (command_move, command_attack, command_gather,
## command_build, Game.place_building), so it follows the same rules.
##
## Behaviour, re-evaluated every THINK_INTERVAL seconds:
## - Economy: one building at a time, a camp next to each resource cluster
##   (wood, food, stone, metal), then a storage in the base. Up to BUILDERS
##   idle workers build it; the rest gather for the finished camps.
## - Enemies near the base: the whole army defends.
## - Before `attack_after` seconds: idle army waits at a rally point.
## - After that: the army hunts the nearest enemy, unit by unit.

const THINK_INTERVAL := 1.0
const DEFEND_RADIUS := 320.0
const ATTACK_AFTER := 120.0
## Where the army waits, in cells from the base centre.
const RALLY_CELL := Vector2i(0, -6)
const RALLY_TOLERANCE := 120.0
## Camps in the order they are built (BuildingTypes ids): lumber camp, food
## gatherer, quarry, mine. Then the storage.
const CAMP_ORDER: Array[int] = [0, 3, 1, 2]
const STORAGE_TYPE := 4
const BUILDERS := 3
## How far (cells) from the wanted spot to look for room for a building.
const SEARCH_CELLS := 20

## Owner id of this AI's units (negative, so it never clashes with a peer id).
var peer_id: int = -1
## Centre of the AI's base, in cells.
var base_cell := Vector2i.ZERO
## The match (game.gd): can_place(), place_building(), buildings.
var game: Node = null
## Seconds of build-up before the army starts attacking.
var attack_after := ATTACK_AFTER

var _clock := 0.0
var _think_timer := 0.0


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	_clock += delta
	_think_timer -= delta
	if _think_timer > 0.0:
		return
	_think_timer = THINK_INTERVAL
	_think()


func is_aggressive() -> bool:
	return _clock >= attack_after


func base() -> Vector2:
	return NavGrid.centre_of(base_cell)


func _think() -> void:
	var workers: Array[Worker] = []
	var army: Array[Unit] = []
	var enemies: Array[Unit] = []
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit.is_queued_for_deletion() or unit is Animal:
			continue  # Wild animals aren't the enemy player (troops still fight back).
		if unit.owner_peer != peer_id:
			enemies.append(unit)
		elif unit is Worker:
			workers.append(unit)
		elif unit.can_equip() and not unit is King:  # Troops; carts run on their own, the king stays home.
			army.append(unit)

	_manage_economy(workers)
	if army.is_empty():
		return
	var threat := _nearest(enemies, base(), DEFEND_RADIUS)
	if threat:
		for unit in army:
			if not unit.is_attacking():
				unit.command_attack(threat)
	elif is_aggressive():
		for unit in army:
			if not unit.is_attacking():
				var target := _nearest(enemies, unit.position, INF)
				if target:
					unit.command_attack(target)
	else:
		_rally(army)


# --- Economy ---

func _manage_economy(workers: Array[Worker]) -> void:
	var own := _own_buildings()
	var site: Building = null
	for building in own:
		if not building.is_complete:
			site = building
			break
	if site == null:
		var next := _next_to_build(own)
		if next != -1:
			site = _place(next)

	var idle: Array[Worker] = []
	var builders := 0
	for worker in workers:
		if worker.is_idle():
			idle.append(worker)
		elif site and worker.building_site() == site:
			builders += 1
	var camps := _finished_camp_types(own)
	for i in idle.size():
		var worker := idle[i]
		if site and (builders < BUILDERS or camps.is_empty()):
			worker.command_build(site)
			builders += 1
		elif not camps.is_empty():
			# Spread gatherers over the finished camps.
			var node := _nearest_resource(camps[i % camps.size()])
			if node:
				worker.command_gather(node)


func _own_buildings() -> Array[Building]:
	var out: Array[Building] = []
	if game == null:
		return out
	for building: Building in game.buildings.get_children():
		if building.owner_peer == peer_id and not building.is_queued_for_deletion():
			out.append(building)
	return out


## The next BuildingTypes id to build, or -1 when everything is up.
func _next_to_build(own: Array[Building]) -> int:
	for type_id in CAMP_ORDER:
		var accepts: int = BuildingTypes.LIST[type_id]["accepts"]
		var have := own.any(func(b: Building) -> bool: return b is Camp and (b as Camp).accepts == accepts)
		if not have and _nearest_resource(accepts) != null:
			return type_id
	if not own.any(func(b: Building) -> bool: return b is Storage):
		return STORAGE_TYPE
	return -1


## Resource types that have a finished camp of ours.
func _finished_camp_types(own: Array[Building]) -> Array[int]:
	var out: Array[int] = []
	for building in own:
		if building is Camp and building.is_complete and (building as Camp).accepts >= 0:
			out.append((building as Camp).accepts)
	return out


## Places a blueprint of `type_id` as close as it fits to where it belongs:
## next to the nearest cluster of its resource, or (storage) the base centre.
func _place(type_id: int) -> Building:
	var accepts: int = BuildingTypes.LIST[type_id]["accepts"]
	var centre := base_cell
	if accepts != -1:
		var node := _nearest_resource(accepts)
		if node == null:
			return null
		centre = NavGrid.cell_of(node.position)
	@warning_ignore("integer_division")
	var half := BuildingTypes.size_of(type_id) / 2
	for ring in SEARCH_CELLS + 1:
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue  # Only this ring: closest spots first.
				var origin := centre + Vector2i(dx, dy) - half
				# A free cell around it, so packed buildings never block each other's doors.
				if game.can_place(type_id, origin, peer_id, Vector2i.ZERO, 1):
					return game.place_building(peer_id, type_id, origin)
	return null


# --- Army ---

## Sends idle army units that wandered off back to the rally point.
func _rally(army: Array[Unit]) -> void:
	var rally := NavGrid.centre_of(base_cell + RALLY_CELL)
	var strays: Array[Unit] = []
	for unit in army:
		if unit.is_idle() and unit.position.distance_to(rally) > RALLY_TOLERANCE:
			strays.append(unit)
	if strays.is_empty():
		return
	var slots := Formation.plan(strays, rally)
	for unit in strays:
		unit.command_move(slots[unit])


## Nearest resource of `type` to the base, or of any type if `type` is -1.
func _nearest_resource(type: int) -> ResourceNode:
	var best: ResourceNode = null
	var best_dist := INF
	for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
		if node.is_depleted() or (type >= 0 and node.type != type):
			continue
		var dist := base().distance_to(node.position)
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
