class_name Worker
extends Unit
## Gathers from a ResourceNode, carries up to CAPACITY, walks it to the
## nearest own Stockpile and goes back for more. Weak in a fight and never
## starts one. All of the job logic runs on the server.

signal deposited(peer_id: int, type: ResourceNode.Type, amount: int)

const WORKER_HP := 40
const WORKER_DAMAGE := 3
const WORKER_RADIUS := 9.0
const WORKER_SPEED := 140.0
const CAPACITY := 10
const GATHER_INTERVAL := 0.5
const GATHER_REACH := 10.0
## When a resource runs out, look for another of the same type this close.
const SEARCH_RADIUS := 400.0

enum Job { NONE, TO_RESOURCE, GATHERING, TO_STOCKPILE }

## Replicated so every peer can draw what the worker carries.
@export var carried_type: ResourceNode.Type = ResourceNode.Type.WOOD:
	set(value):
		carried_type = value
		queue_redraw()
@export var carried_amount: int = 0:
	set(value):
		carried_amount = value
		queue_redraw()

var _job := Job.NONE
var _resource: ResourceNode = null
var _resource_type := ResourceNode.Type.WOOD
var _resource_spot := Vector2.ZERO
var _gather_timer := 0.0


func _init() -> void:
	# Workers are not troops: they never carry equipment.
	weapon = Equipment.Weapon.NONE
	armor = Equipment.Armor.NONE
	shield = Equipment.Shield.NONE


func can_equip() -> bool:
	return false


func max_hp() -> int:
	return WORKER_HP


func speed() -> float:
	return WORKER_SPEED


func damage() -> int:
	return WORKER_DAMAGE


func auto_aggro() -> bool:
	return false


func retaliates() -> bool:
	return false


func radius() -> float:
	return WORKER_RADIUS


func is_idle() -> bool:
	return super() and _job == Job.NONE


func command_move(point: Vector2) -> void:
	_job = Job.NONE
	super(point)


func command_attack(target: Unit) -> void:
	_job = Job.NONE
	super(target)


## Server only: harvest this resource until told otherwise.
func command_gather(resource: ResourceNode) -> void:
	command_move(position)  # Clears any move/attack order.
	_moving = false
	if carried_amount > 0 and carried_type != resource.type:
		carried_amount = 0  # Drops the other load, like most RTS games.
	_set_resource(resource)
	_job = Job.TO_RESOURCE if carried_amount < CAPACITY else Job.TO_STOCKPILE


## Server only: take the current load to the stockpile now.
func command_return_cargo() -> void:
	if carried_amount == 0:
		return
	command_move(position)
	_moving = false
	_job = Job.TO_STOCKPILE


func _server_tick(delta: float) -> bool:
	match _job:
		Job.TO_RESOURCE:
			if not _resource_ok() and not _find_new_resource():
				_job = Job.TO_STOCKPILE if carried_amount > 0 else Job.NONE
				return true
			if _walk_to(_resource.position, _resource.radius() + radius() + GATHER_REACH, delta):
				_job = Job.GATHERING
				_gather_timer = GATHER_INTERVAL
		Job.GATHERING:
			if not _resource_ok():
				_job = Job.TO_RESOURCE
				return true
			_gather_timer -= delta
			if _gather_timer <= 0.0:
				_gather_timer = GATHER_INTERVAL
				carried_type = _resource.type
				carried_amount += _resource.take(1)
				if carried_amount >= CAPACITY or _resource.is_depleted():
					_job = Job.TO_STOCKPILE
		Job.TO_STOCKPILE:
			var stockpile := _nearest_stockpile()
			if stockpile == null:
				_job = Job.NONE
				return true
			if stockpile.is_in_reach(position):
				deposited.emit(owner_peer, carried_type, carried_amount)
				carried_amount = 0
				_job = Job.TO_RESOURCE
			else:
				_walk_to(stockpile.position, 0.0, delta)
		_:
			return false
	return true


## Moves towards `point`; returns true once within `stop_distance`.
func _walk_to(point: Vector2, stop_distance: float, delta: float) -> bool:
	if position.distance_to(point) <= stop_distance:
		return true
	_go_towards(point, delta)
	return position.distance_to(point) <= stop_distance


func _set_resource(resource: ResourceNode) -> void:
	_resource = resource
	_resource_type = resource.type
	_resource_spot = resource.position


func _resource_ok() -> bool:
	return is_instance_valid(_resource) and not _resource.is_depleted()


func _find_new_resource() -> bool:
	var best: ResourceNode = null
	var best_dist := SEARCH_RADIUS
	for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
		if node.type != _resource_type or node.is_depleted():
			continue
		var dist := _resource_spot.distance_to(node.position)
		if dist <= best_dist:
			best = node
			best_dist = dist
	if best:
		_set_resource(best)
	return best != null


func _nearest_stockpile() -> Stockpile:
	var best: Stockpile = null
	var best_dist := INF
	for stockpile: Stockpile in get_tree().get_nodes_in_group("stockpiles"):
		if stockpile.owner_peer != owner_peer:
			continue
		var dist := position.distance_to(stockpile.position)
		if dist < best_dist:
			best = stockpile
			best_dist = dist
	return best


func _draw_extra() -> void:
	# Light tunic dot marks a worker; a small square shows the load.
	draw_circle(Vector2.ZERO, 3.0, Color("f2e6c9"))
	if carried_amount > 0:
		draw_rect(Rect2(Vector2(4, 2), Vector2(7, 7)), ResourceNode.TYPE_COLOURS[carried_type])
