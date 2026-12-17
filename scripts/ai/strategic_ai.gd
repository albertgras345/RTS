class_name StrategicAI
extends Node
## Strategic AI: a computer-controlled enemy player. It decides what the whole
## side does (gather, defend, attack), like a human player giving orders.
## How each troop then fights (who to hit, keeping distance...) is not
## decided here: that is the tactical AI every troop has, whoever owns it.
##
## Lives only on the server and gives its units the same server-side orders a
## player's requests would (command_move, command_attack, command_gather), so
## it follows the same rules.
##
## Behaviour, re-evaluated every THINK_INTERVAL seconds:
## - Idle workers gather, spread over the resource types.
## - Enemies near the base: the whole army defends.
## - Before `attack_after` seconds: idle army waits at a rally point.
## - After that: the army hunts the nearest enemy, unit by unit.

const THINK_INTERVAL := 1.0
const DEFEND_RADIUS := 320.0
const ATTACK_AFTER := 90.0
## Where the army waits, relative to the base.
const RALLY_OFFSET := Vector2(80, 70)
const RALLY_TOLERANCE := 120.0

## Owner id of this AI's units (negative, so it never clashes with a peer id).
var peer_id: int = -1
## Centre of the AI's base (its first stockpile).
var base := Vector2.ZERO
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


func _think() -> void:
	var workers: Array[Worker] = []
	var army: Array[Unit] = []
	var enemies: Array[Unit] = []
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit.is_queued_for_deletion():
			continue
		if unit.owner_peer != peer_id:
			enemies.append(unit)
		elif unit is Worker:
			workers.append(unit)
		else:
			army.append(unit)

	_manage_workers(workers)
	if army.is_empty():
		return
	var threat := _nearest(enemies, base, DEFEND_RADIUS)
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


func _manage_workers(workers: Array[Worker]) -> void:
	for i in workers.size():
		var worker := workers[i]
		if not worker.is_idle():
			continue
		# Spread workers over the types: worker 0 wood, 1 stone, 2 food...
		var wanted := i % ResourceNode.TYPE_NAMES.size()
		var node := _nearest_resource(wanted)
		if node == null:
			node = _nearest_resource(-1)
		if node:
			worker.command_gather(node)


## Sends idle army units that wandered off back to the rally point.
func _rally(army: Array[Unit]) -> void:
	var rally := base + RALLY_OFFSET
	var strays: Array[Unit] = []
	for unit in army:
		if unit.is_idle() and unit.position.distance_to(rally) > RALLY_TOLERANCE:
			strays.append(unit)
	if strays.is_empty():
		return
	var slots := Formation.plan(strays, rally)
	var obstacles := Pathfinding.obstacles(get_tree())
	for unit in strays:
		unit.command_move(Pathfinding.push_out(obstacles, slots[unit], unit.radius()))


## Nearest resource of `type` to the base, or of any type if `type` is -1.
func _nearest_resource(type: int) -> ResourceNode:
	var best: ResourceNode = null
	var best_dist := INF
	for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
		if node.is_depleted() or (type >= 0 and node.type != type):
			continue
		var dist := base.distance_to(node.position)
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
