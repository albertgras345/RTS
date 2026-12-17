class_name Pathfinding
extends RefCounted
## Paths around obstacles (resource nodes and stockpiles), server only.
##
## If the straight line is clear, the path is just the goal. Otherwise a small
## A* grid is built around the start and the goal, cells too close to an
## obstacle are blocked, and the cell path is smoothed back into straight
## legs. Obstacles are circles stored as Vector3(x, y, radius).

const CELL := 16.0
## Extra room around start and goal so paths can go round obstacles.
const MARGIN := 192.0
## Above this many cells the grid is too big; walk straight instead.
const MAX_CELLS := 60000
## Stockpiles block as a circle this big (Stockpile.SIZE.y / 2), small enough
## that workers can still get within its drop-off reach.
const STOCKPILE_RADIUS := 20.0
## Tolerance so a unit touching an obstacle can still walk away from it.
const SLACK := 1.0


static func obstacles(tree: SceneTree) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node: ResourceNode in tree.get_nodes_in_group("resources"):
		if not node.is_depleted():
			out.append(Vector3(node.position.x, node.position.y, node.radius()))
	for pile: Stockpile in tree.get_nodes_in_group("stockpiles"):
		if not pile.is_queued_for_deletion():
			out.append(Vector3(pile.position.x, pile.position.y, STOCKPILE_RADIUS))
	return out


## Waypoints from `from` (excluded) towards `to`, for a unit of radius
## `clearance`. If `to` can't be reached (e.g. it is inside a tree) the path
## ends as close as it gets.
static func find_path(obs: Array[Vector3], from: Vector2, to: Vector2, clearance: float) -> PackedVector2Array:
	if is_segment_clear(obs, from, to, clearance):
		return PackedVector2Array([to])
	var area := Rect2(from, Vector2.ZERO).expand(to).grow(MARGIN)
	var region := Rect2i(_cell_of(area.position), _cell_of(area.end) - _cell_of(area.position) + Vector2i.ONE)
	if region.get_area() > MAX_CELLS:
		return PackedVector2Array([to])

	var grid := AStarGrid2D.new()
	grid.region = region
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for o in obs:
		var centre := Vector2(o.x, o.y)
		var reach := o.z + clearance
		var lo := _cell_of(centre - Vector2(reach, reach))
		var hi := _cell_of(centre + Vector2(reach, reach))
		for cx in range(lo.x, hi.x + 1):
			for cy in range(lo.y, hi.y + 1):
				var cell := Vector2i(cx, cy)
				if region.has_point(cell) and _centre_of(cell).distance_to(centre) < reach:
					grid.set_point_solid(cell)

	var start := _cell_of(from)
	var goal := _cell_of(to)
	grid.set_point_solid(start, false)
	var cells := grid.get_id_path(start, goal, true)
	var points := PackedVector2Array()
	for i in range(1, cells.size()):  # cells[0] is where we already are.
		points.append(_centre_of(cells[i]))
	if not cells.is_empty() and cells[-1] == goal:
		if points.is_empty():
			points.append(to)
		else:
			points[-1] = to
	return _smooth(obs, from, points, clearance)


## True if a unit of radius `clearance` can walk straight from a to b.
static func is_segment_clear(obs: Array[Vector3], a: Vector2, b: Vector2, clearance: float) -> bool:
	for o in obs:
		var centre := Vector2(o.x, o.y)
		var closest := Geometry2D.get_closest_point_to_segment(centre, a, b)
		if closest.distance_to(centre) < o.z + clearance - SLACK:
			return false
	return true


## Moves `point` out of any obstacle it overlaps.
static func push_out(obs: Array[Vector3], point: Vector2, clearance: float) -> Vector2:
	for o in obs:
		var centre := Vector2(o.x, o.y)
		var away := point - centre
		var dist := away.length()
		var min_dist := o.z + clearance
		if dist < min_dist:
			point = centre + (away / dist if dist > 0.01 else Vector2.RIGHT) * min_dist
	return point


## Drops waypoints that can be skipped by walking straight.
static func _smooth(obs: Array[Vector3], from: Vector2, points: PackedVector2Array, clearance: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var anchor := from
	var candidate := -1
	var k := 0
	while k < points.size():
		if is_segment_clear(obs, anchor, points[k], clearance):
			candidate = k
			k += 1
		elif candidate >= 0:
			out.append(points[candidate])
			anchor = points[candidate]
			candidate = -1
		else:
			out.append(points[k])
			anchor = points[k]
			k += 1
	if candidate >= 0:
		out.append(points[candidate])
	return out


static func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


static func _centre_of(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL
