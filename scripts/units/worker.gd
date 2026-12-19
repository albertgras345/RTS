class_name Worker
extends Unit
## Gathers from a ResourceNode, carries up to CAPACITY, walks it into the
## nearest own Camp that takes that resource and goes back for more. Builds
## and repairs; after finishing a camp it starts gathering that camp's
## resource. Can be sent to drop a partial load in a camp or storage, then
## stays idle. Weak in a fight and never starts one. All of the job logic
## runs on the server.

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
## Seconds one worker needs to build a block from nothing (repairs take
## the same fraction of this as the hp missing).
const BLOCK_BUILD_TIME := 0.5
## Workers build a block from the next cell, not from inside it.
const BUILD_REACH := 30.0

enum Job { NONE, TO_RESOURCE, GATHERING, TO_CAMP, BUILDING, DROP_OFF }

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
var _site: Building = null
var _site_block := -1
var _build_carry := 0.0
var _drop_at: Building = null


## Workers are not troops: they never carry equipment.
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


## Server only: in the endless gather loop (to the resource, gathering, or
## carrying to a camp). Used by OrderQueue.
func is_gathering() -> bool:
	return _job == Job.TO_RESOURCE or _job == Job.GATHERING or _job == Job.TO_CAMP


## Server only: the resource type this worker gathers, or -1 when it isn't
## gathering. Used by the StrategicAI.
func gathering_type() -> int:
	return _resource_type if is_gathering() else -1


## Server only: the building this worker is building or repairing, or null.
func building_site() -> Building:
	return _site if _job == Job.BUILDING and is_instance_valid(_site) else null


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
	_set_resource(resource.harvest_target())  # Inside a rock: its outside first.
	_job = Job.TO_RESOURCE if carried_amount < CAPACITY else Job.TO_CAMP


## Server only: build (or repair) this building of ours until it's done.
func command_build(site: Building) -> void:
	command_move(position)
	_moving = false
	_site = site
	_site_block = -1
	_job = Job.BUILDING


## Server only: carry what we hold into this camp or storage right now,
## even if not full, and then stand idle.
func command_drop_off(building: Building) -> void:
	if carried_amount == 0:
		return
	command_move(position)
	_moving = false
	_drop_at = building
	_job = Job.DROP_OFF


## True if this worker could drop its load in `building` now.
func can_drop_in(building: Building) -> bool:
	if carried_amount == 0 or not building.is_working() or building.owner_peer != owner_peer:
		return false
	if building is Storage:
		return true
	return building is Camp and (building as Camp).accepts_type(carried_type)


func _server_tick(delta: float) -> bool:
	match _job:
		Job.TO_RESOURCE:
			if not _resource_ok() and not _find_new_resource():
				_job = Job.TO_CAMP if carried_amount > 0 else Job.NONE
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
					_job = Job.TO_CAMP
		Job.BUILDING:
			_build_tick(delta)
		Job.DROP_OFF:
			_drop_off_tick(delta)
		Job.TO_CAMP:
			var camp := _nearest_camp()
			if camp == null:
				_job = Job.NONE
				return true
			if camp.interior_rect().has_point(position):
				camp.store(carried_type, carried_amount)
				deposited.emit(owner_peer, carried_type, carried_amount)
				carried_amount = 0
				_job = Job.TO_RESOURCE
			else:
				_walk_to(camp.centre(), 0.0, delta)
		_:
			return false
	return true


func _build_tick(delta: float) -> void:
	if not is_instance_valid(_site) or _site.is_queued_for_deletion():
		_job = Job.NONE
		return
	if _site_block == -1 or (_site.is_block_standing(_site_block)
			and _site.block_hp[_site_block] >= _site.max_hp_of(_site_block)):
		_site_block = _site.next_block_to_work(position)
		if _site_block == -1:
			_finish_building()
			return
	var target := _site.block_centre(_site_block)
	if not _walk_to(target, BUILD_REACH, delta) or position.distance_to(target) > BUILD_REACH * 1.5:
		return
	# Whole hp points only; keep the fraction for the next frame.
	_build_carry += _site.max_hp_of(_site_block) * delta / (BLOCK_BUILD_TIME * DebugSettings.timer_scale)
	var amount := int(_build_carry)
	_build_carry -= amount
	if amount > 0 and _site.work_block(_site_block, amount):
		_site_block = -1


## The building is done. Builders of a camp go and gather its resource.
func _finish_building() -> void:
	var camp := _site as Camp
	_site = null
	_job = Job.NONE
	if camp == null or not camp.is_complete or camp.accepts < 0:
		return
	if carried_amount > 0 and carried_type != camp.accepts:
		carried_amount = 0
	_resource_type = camp.accepts as ResourceNode.Type
	_resource_spot = camp.centre()
	if _find_new_resource():
		_job = Job.TO_RESOURCE if carried_amount < CAPACITY else Job.TO_CAMP


func _drop_off_tick(delta: float) -> void:
	if not is_instance_valid(_drop_at) or not can_drop_in(_drop_at):
		_job = Job.NONE
		return
	if _drop_at.interior_rect().has_point(position):
		if _drop_at is Storage:
			(_drop_at as Storage).store(carried_type, carried_amount)
		else:
			(_drop_at as Camp).store(carried_type, carried_amount)
		deposited.emit(owner_peer, carried_type, carried_amount)
		carried_amount = 0
		_drop_at = null
		_job = Job.NONE  # Idle until given a new order.
	elif _walk_to(_drop_at.centre(), 0.0, delta) and not _drop_at.interior_rect().has_point(position):
		_job = Job.NONE  # Can't get in.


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
		if node.type != _resource_type or node.is_depleted() or not node.is_exposed():
			continue
		var dist := _resource_spot.distance_to(node.position)
		if dist <= best_dist:
			best = node
			best_dist = dist
	if best:
		_set_resource(best)
	return best != null


func _nearest_camp() -> Camp:
	var best: Camp = null
	var best_dist := INF
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		if camp.owner_peer != owner_peer or camp.is_queued_for_deletion() \
				or not camp.is_working() or not camp.accepts_type(carried_type):
			continue
		var dist := position.distance_to(camp.centre())
		if dist < best_dist:
			best = camp
			best_dist = dist
	return best


func _draw_extra() -> void:
	# The load: a small icon of what it carries.
	if carried_amount > 0:
		Sprites.draw_centred(self, Sprites.resource_icon(carried_type), Vector2(8, 4), 0.0, Color.WHITE, 0.3)
