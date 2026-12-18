class_name NavGrid
extends Node
## Grid pathfinding for units. The map is split into CELL-sized squares.
## Wall blocks are solid for everyone; a door is solid for everyone except
## its owner. Broken blocks are open. Each player gets their own
## AStarGrid2D because doors make passability depend on who is walking.

## 12 px: buildings use blocks of 2 x 2 cells (Building.WALL_BLOCK), maps use
## tiles of 2 x 2 cells (GameMap), so placement and paths are finer.
const CELL := 12.0
## Map size in cells, set per match from its GameMap (small 256 x 144 =
## 3072 x 1728 px). Shared by every script, like the old SIZE constant.
static var map_size := Vector2i(256, 144)

enum Block { OPEN, WALL, DOOR }

## cell -> [Block, owner_peer]
var _blocks: Dictionary[Vector2i, Array] = {}
## owner_peer -> AStarGrid2D
var _grids: Dictionary[int, AStarGrid2D] = {}


func _enter_tree() -> void:
	add_to_group("nav_grid")


static func cell_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.y / CELL))


static func centre_of(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL


## `point` moved inside the map, no closer to the border than the centre of
## an edge cell. Keeps units (and the goals they walk to) on the map.
static func clamp_to_map(point: Vector2) -> Vector2:
	var low := Vector2.ONE * CELL * 0.5
	return point.clamp(low, Vector2(map_size) * CELL - low)


## Sets the map size for a new match. Grids built for another size are dropped.
func set_map_size(cells: Vector2i) -> void:
	map_size = cells
	_grids.clear()


func set_block(cell: Vector2i, kind: Block, owner_peer: int) -> void:
	if kind == Block.OPEN:
		_blocks.erase(cell)
	else:
		_blocks[cell] = [kind, owner_peer]
	for peer: int in _grids:
		_apply(_grids[peer], peer, cell)


func is_walkable(cell: Vector2i, peer: int) -> bool:
	if not Rect2i(Vector2i.ZERO, map_size).has_point(cell):
		return false
	return not _is_solid_for(cell, peer)


## World-space waypoints from `from` towards `to` for `peer`'s units. If `to`
## can't be reached (inside an enemy building, on a wall...) the path stops
## at the closest reachable cell. The last point is `to` itself when its cell
## is reachable, so units still stop exactly where you clicked. A `to`
## off the map is pulled back to its edge first.
func find_path(peer: int, from: Vector2, to: Vector2) -> PackedVector2Array:
	to = clamp_to_map(to)
	var grid := _grid_for(peer)
	var start := _clamp(cell_of(from))
	var goal := _clamp(cell_of(to))
	var cells := grid.get_id_path(start, goal, true)
	var points := PackedVector2Array()
	for i in cells.size():
		if i == 0:
			continue  # Already in the start cell.
		points.append(centre_of(cells[i]))
	if cells.is_empty() or cells[-1] == goal:
		if points.is_empty():
			points.append(to)
		else:
			points[-1] = to
	return points


func _grid_for(peer: int) -> AStarGrid2D:
	if _grids.has(peer):
		return _grids[peer]
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(Vector2i.ZERO, map_size)
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for cell: Vector2i in _blocks:
		_apply(grid, peer, cell)
	_grids[peer] = grid
	return grid


func _apply(grid: AStarGrid2D, peer: int, cell: Vector2i) -> void:
	if grid.is_in_boundsv(cell):
		grid.set_point_solid(cell, _is_solid_for(cell, peer))


func _is_solid_for(cell: Vector2i, peer: int) -> bool:
	if not _blocks.has(cell):
		return false
	var entry: Array = _blocks[cell]
	return entry[0] == Block.WALL or (entry[0] == Block.DOOR and entry[1] != peer)


func _clamp(cell: Vector2i) -> Vector2i:
	return cell.clamp(Vector2i.ZERO, map_size - Vector2i.ONE)
