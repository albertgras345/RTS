class_name GatherSpots
extends RefCounted
## Server only: where gathering workers stand, so they spread over a forest
## or a rock instead of piling up against one tree.
##
## Every resource has a ring of spots around it (8 directions, only those on
## walkable cells). A worker claims one spot for as long as it is in its
## gather loop (walking there, gathering, carrying the load home), so
## nobody takes its place while it is away. Two claimed spots are never
## closer than SPACING, whichever resources they belong to, so workers on
## neighbouring trees don't stand on each other either.
##
## Which spot: close to where the player clicked (the anchor), on the side
## facing home (the camp the load goes to), and on a resource that few
## workers already use. So a group sent to one tree takes that tree first,
## then the trees around it.

const DIRECTIONS := 8
## Gap between a worker's edge and a tree's or bush's edge.
const RING_GAP := 2.0
## Rock blocks: the centre of the next cell out (a block is 2 x 2 cells).
const BLOCK_RING := NavGrid.CELL * 1.5
## Least distance between two claimed spots (a bit under two workers wide).
const SPACING := Worker.WORKER_RADIUS * 1.8
## Spot cost, in px, of each worker already on the same resource.
const CROWD_COST := 30.0
## How much the distance from a spot to home counts against the distance to
## the anchor.
const HOME_WEIGHT := 0.5
## Claimed spots are bucketed by this size for the spacing check.
const BUCKET := 24.0

## worker -> [ResourceNode, spot]
static var _claims: Dictionary[Worker, Array] = {}


## Claims the best free spot for `worker` on a resource of `type` within
## `search_radius` of `anchor`, `skip` excluded. Drops the worker's old
## claim first. Returns false (and claims nothing) if there's none.
static func claim(worker: Worker, type: ResourceNode.Type, anchor: Vector2, home: Vector2,
		search_radius: float, skip: ResourceNode = null) -> bool:
	_claims.erase(worker)
	_prune()
	var taken := _taken_buckets()
	var crowd := _crowd()
	var nav := worker.get_tree().get_first_node_in_group("nav_grid") as NavGrid

	# Cheapest-first by a bound that ignores the ring and the crowd, so the
	# scan stops long before it reaches every block on the map.
	var candidates: Array = []  # [bound, node]
	for node: ResourceNode in worker.get_tree().get_nodes_in_group("resources"):
		if node.type != type or node == skip or node.is_depleted():
			continue
		var to_anchor := node.position.distance_to(anchor)
		if to_anchor > search_radius:
			continue
		var ring := ring_of(node)
		candidates.append([maxf(to_anchor - ring, 0.0) + HOME_WEIGHT * maxf(node.position.distance_to(home) - ring, 0.0), node])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])

	var best_node: ResourceNode = null
	var best_spot := Vector2.ZERO
	var best_score := INF
	for entry: Array in candidates:
		if entry[0] >= best_score:
			break
		var node: ResourceNode = entry[1]
		var extra: float = CROWD_COST * crowd.get(node, 0)
		for spot in spots_of(node, nav, worker.owner_peer):
			if not _is_free(spot, taken):
				continue
			var score: float = spot.distance_to(anchor) + HOME_WEIGHT * spot.distance_to(home) + extra
			if score < best_score:
				best_node = node
				best_spot = spot
				best_score = score
	if best_node == null:
		return false
	_claims[worker] = [best_node, best_spot]
	return true


## Gives up the worker's spot (it stopped gathering, or died).
static func release(worker: Worker) -> void:
	_claims.erase(worker)


## The resource the worker's claim is on, or null.
static func node_of(worker: Worker) -> ResourceNode:
	var entry: Array = _claims.get(worker, [])
	if entry.is_empty() or not is_instance_valid(entry[0]):
		return null
	return entry[0]


## Where the worker should stand (its claimed spot).
static func spot_of(worker: Worker) -> Vector2:
	var entry: Array = _claims.get(worker, [])
	return worker.position if entry.is_empty() else entry[1]


## Distance from a resource's centre to its spots.
static func ring_of(node: ResourceNode) -> float:
	if node.is_block():
		return BLOCK_RING
	return node.radius() + Worker.WORKER_RADIUS + RING_GAP


## The spots around `node` that `peer`'s workers can stand on.
static func spots_of(node: ResourceNode, nav: NavGrid, peer: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var ring := ring_of(node)
	for i in DIRECTIONS:
		var spot := node.position + Vector2.from_angle(TAU * i / DIRECTIONS) * ring
		if nav == null or nav.is_walkable(NavGrid.cell_of(spot), peer):
			out.append(spot)
	return out


## Drops claims of workers that are gone or no longer gathering.
static func _prune() -> void:
	for worker: Worker in _claims.keys():
		if not is_instance_valid(worker) or worker.is_queued_for_deletion() \
				or not worker.is_gathering() or node_of(worker) == null:
			_claims.erase(worker)


## Claimed spots by bucket.
static func _taken_buckets() -> Dictionary[Vector2i, Array]:
	var out: Dictionary[Vector2i, Array] = {}
	for entry: Array in _claims.values():
		var bucket := _bucket_of(entry[1])
		if not out.has(bucket):
			out[bucket] = []
		out[bucket].append(entry[1])
	return out


## Resource -> workers with a spot on it.
static func _crowd() -> Dictionary[ResourceNode, int]:
	var out: Dictionary[ResourceNode, int] = {}
	for entry: Array in _claims.values():
		out[entry[0]] = out.get(entry[0], 0) + 1
	return out


static func _is_free(spot: Vector2, taken: Dictionary[Vector2i, Array]) -> bool:
	var centre := _bucket_of(spot)
	for x in range(centre.x - 1, centre.x + 2):
		for y in range(centre.y - 1, centre.y + 2):
			for other: Vector2 in taken.get(Vector2i(x, y), []):
				if other.distance_to(spot) < SPACING:
					return false
	return true


static func _bucket_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET))
