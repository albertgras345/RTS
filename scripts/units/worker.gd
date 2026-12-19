class_name Worker
extends Unit
## Gathers from a ResourceNode, carries up to CAPACITY, walks it into the
## nearest own Camp that takes that resource and goes back for more. Each
## gatherer holds its own spot next to the resource (GatherSpots), so a
## group spreads over the trees or rock around where it was sent. Builds
## and repairs; after finishing a camp it starts gathering that camp's
## resource, unless it has queued orders (they come first). Can be sent
## to drop a partial load in a camp or storage, then stays idle. Weak in a fight and never starts one. All of the job logic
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
## Close enough to its gather spot to stop walking.
const SPOT_REACH := 2.0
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
## Where the player sent us: new spots are looked for around it.
var _resource_anchor := Vector2.ZERO
var _gather_timer := 0.0
var _site: Building = null
var _site_block := -1
var _build_carry := 0.0
var _drop_at: Building = null
## True while gathering only because we finished a camp, not because we were
## told to: queued orders come first (OrderQueue treats us as done).
var _auto_gather := false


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


## Server only: gathering on our own after finishing a camp. Any queued
## order (another building to build...) takes over from this.
func is_auto_gathering() -> bool:
	return _auto_gather and is_gathering()


## Server only: the resource type this worker gathers, or -1 when it isn't
## gathering. Used by the StrategicAI.
func gathering_type() -> int:
	return _resource_type if is_gathering() else -1


## Server only: the building this worker is building or repairing, or null.
func building_site() -> Building:
	return _site if _job == Job.BUILDING and is_instance_valid(_site) else null


func command_move(point: Vector2) -> void:
	_job = Job.NONE
	_auto_gather = false
	super(point)


func command_attack(target: Unit) -> void:
	_job = Job.NONE
	_auto_gather = false
	super(target)


func _exit_tree() -> void:
	GatherSpots.release(self)


## Server only: harvest this resource until told otherwise.
func command_gather(resource: ResourceNode) -> void:
	command_move(position)  # Clears any move/attack order.
	_moving = false
	if carried_amount > 0 and carried_type != resource.type:
		carried_amount = 0  # Drops the other load, like most RTS games.
	# The spot is claimed on the next tick (around the resource, or the
	# rock's outside if it was deep inside one).
	_start_gathering(resource.type, resource.position)


## Server only: build (or repair) this building of ours until it's done.
func command_build(site: Building) -> void:
	command_move(position)
	_moving = false
	GatherSpots.release(self)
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
			if _walk_to(GatherSpots.spot_of(self), SPOT_REACH, delta):
				if _in_reach():
					_job = Job.GATHERING
					_gather_timer = GATHER_INTERVAL
					_resource_anchor = _resource.position  # Next spot: around here.
				elif not _find_new_resource(_resource):
					_job = Job.TO_CAMP if carried_amount > 0 else Job.NONE  # Spot out of reach.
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
			var camp := _nearest_camp(carried_type)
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
	_start_gathering(camp.accepts as ResourceNode.Type, camp.centre())
	_auto_gather = true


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


## Gather `type` around `anchor` from now on; the spot is found on the
## next tick.
func _start_gathering(type: ResourceNode.Type, anchor: Vector2) -> void:
	GatherSpots.release(self)
	_resource = null
	_resource_type = type
	_resource_anchor = anchor
	_job = Job.TO_RESOURCE if carried_amount < CAPACITY else Job.TO_CAMP


## Our resource is still there and our spot on it still ours.
func _resource_ok() -> bool:
	return is_instance_valid(_resource) and not _resource.is_depleted() \
			and GatherSpots.node_of(self) == _resource


## Close enough to our resource to gather it.
func _in_reach() -> bool:
	return position.distance_to(_resource.position) <= _resource.radius() + radius() + GATHER_REACH


## Claims a free spot on a resource of our type near where we were sent
## (`skip` excluded) and makes it ours. False if there is none.
func _find_new_resource(skip: ResourceNode = null) -> bool:
	var camp := _nearest_camp(_resource_type)
	var home := camp.centre() if camp else position
	if not GatherSpots.claim(self, _resource_type, _resource_anchor, home, SEARCH_RADIUS, skip):
		_resource = null
		return false
	_resource = GatherSpots.node_of(self)
	return true


func _nearest_camp(type: ResourceNode.Type) -> Camp:
	var best: Camp = null
	var best_dist := INF
	for camp: Camp in get_tree().get_nodes_in_group("camps"):
		if camp.owner_peer != owner_peer or camp.is_queued_for_deletion() \
				or not camp.is_working() or not camp.accepts_type(type):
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
