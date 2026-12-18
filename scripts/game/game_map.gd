class_name GameMap
extends RefCounted
## A generated map: terrain per cell, resource nodes and the bases' spawn
## cells. Built from a map id and a seed with integer-only randomness, so
## every peer gets exactly the same map from the three numbers the server
## sends (Game._receive_map): map, size and seed.
##
## Method: one hand-designed template per map, like Age of Empires random
## map scripts. The template fixes what makes the map itself (bases,
## obstacles, where the rich spots are); the seed varies the details (river
## course and fords, ridge shapes, forests, lakes, resource positions).
## Every map is point-symmetric around its centre: the template draws the
## top half and the bottom half is that half turned 180 degrees, so both
## players get the same map. Bigger sizes scale the template: same shape,
## more of everything. A flood fill then checks that every base can
## reach the others; a map that fails is drawn again (same seed, next
## attempt, so it is still the same on every peer).

## A map works in tiles of TILE_CELLS x TILE_CELLS nav cells (24 px), so
## terrain, spawns and resources below are in tiles. The game converts with
## cells(), spawn_cell(), tile_centre() and the *_cell functions.
##
## OPEN is not offered in the lobby: flat grass with the old fixed bases,
## used by the headless tests that start a match.
enum Id { RIVERLANDS, HIGHLANDS, OPEN }
enum Terrain { GRASS, DARK_GRASS, DIRT, WATER, FORD, ROCK }

## Maps players can pick (OPEN is left out).
const NAMES: Array[String] = ["Riverlands", "Highlands"]
## OPEN map bases, in cells (the bases from before map generation).
const OPEN_SPAWNS: Array[Vector2i] = [Vector2i(14, 11), Vector2i(65, 33), Vector2i(65, 11), Vector2i(14, 33)]
const DESCRIPTIONS: Array[String] = [
	"A river splits the map; cross at the fords. Woods and berries.",
	"Rocky ridges and passes; a walled plateau with rich stone and metal in the middle.",
]
## Nav cells per side of a map tile.
const TILE_CELLS := 2
## Map sizes, all square: small is 96 x 96 tiles (2304 x 2304 px), medium
## 2x and large 3x as wide and tall.
enum Size { SMALL, MEDIUM, LARGE }
const SIZE_NAMES: Array[String] = ["Small", "Medium", "Large"]
const SMALL_SIZE := Vector2i(96, 96)
## Resource clusters around each base, in cells from the base centre:
## [type, nodes]. Each cluster is nudged by up to JITTER cells per map.
const BASE_LAYOUT := [
	[ResourceNode.Type.WOOD, [Vector2i(-10, -8), Vector2i(-11, -5), Vector2i(-9, -10), Vector2i(-6, -10)]],
	[ResourceNode.Type.STONE, [Vector2i(10, -8), Vector2i(10, -5)]],
	[ResourceNode.Type.METAL, [Vector2i(10, 4), Vector2i(10, 7)]],
	[ResourceNode.Type.FOOD, [Vector2i(-11, 4), Vector2i(-11, 7)]],
]
const JITTER := 1
## Cells around each spawn (square radius) kept free of obstacles and of
## neutral resources.
const BASE_CLEAR := 12
## Tiles a base keeps from the map's side, so its clusters fit.
const EDGE_MARGIN := 15
const MAX_ATTEMPTS := 20
const DIRS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
const DIRS8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
]

var id := Id.RIVERLANDS
var map_seed := 0
var size_id := Size.SMALL
## Map size in tiles.
var size := SMALL_SIZE
## How many times wider than a small map (1, 2 or 3): templates scale by it.
var scale := 1
## One Terrain per cell, row by row (index = y * size.x + x).
var terrain := PackedByteArray()
## [ResourceNode.Type, cell] per resource node. Stone and metal come as
## rocks: several nodes on touching cells, one square each.
var resources: Array = []
## Base centres. Pairs face each other: 0 vs 1 is the 2-player match,
## 2 and 3 are for more players.
var spawns: Array[Vector2i] = []

var _rng := RandomNumberGenerator.new()
## While building: cell -> group of the node there. Nodes of one group (a
## grove, a forest, a rock) may touch; other nodes keep a cell apart.
var _taken: Dictionary[Vector2i, int] = {}
var _groups := 0


static func generate(map_id: int, seed_value: int, map_size := Size.SMALL) -> GameMap:
	var map := GameMap.new()
	map.id = clampi(map_id, 0, Id.OPEN) as Id
	map.map_seed = seed_value
	map.size_id = clampi(map_size, 0, Size.LARGE) as Size
	map.scale = map.size_id + 1
	map.size = size_of(map.size_id)
	map._rng.seed = seed_value
	for _attempt in MAX_ATTEMPTS:
		map._build(true)
		if map.is_valid():
			return map
	map._build(false)  # Never happens in the tests; an open map always works.
	return map


static func display_name(map_id: int) -> String:
	return NAMES[map_id] if map_id >= 0 and map_id < NAMES.size() else "Open"


## World position of the centre of tile `tile`.
static func tile_centre(tile: Vector2i) -> Vector2:
	return (Vector2(tile) + Vector2(0.5, 0.5)) * NavGrid.CELL * TILE_CELLS


## Map size in nav cells.
func cells() -> Vector2i:
	return size * TILE_CELLS


## Base centre `index` as a nav cell.
func spawn_cell(index: int) -> Vector2i:
	return spawns[index] * TILE_CELLS + Vector2i.ONE


## Water or rock under nav cell `cell`.
func is_cell_blocked(cell: Vector2i) -> bool:
	return is_blocked(Vector2i(floori(cell.x / float(TILE_CELLS)), floori(cell.y / float(TILE_CELLS))))


## Size in tiles of map size `map_size` (Size).
static func size_of(map_size: int) -> Vector2i:
	return SMALL_SIZE * (clampi(map_size, 0, Size.LARGE) + 1)


func mirror(cell: Vector2i) -> Vector2i:
	return size - Vector2i.ONE - cell


func in_map(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y


func terrain_at(cell: Vector2i) -> Terrain:
	if not in_map(cell):
		return Terrain.ROCK
	return terrain[cell.y * size.x + cell.x] as Terrain


## Water and rock: no unit walks there and nothing can be built.
func is_blocked(cell: Vector2i) -> bool:
	var kind := terrain_at(cell)
	return kind == Terrain.WATER or kind == Terrain.ROCK


## Any water or rock in `rect` (nav cells).
func is_area_blocked(rect: Rect2i) -> bool:
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			if is_cell_blocked(Vector2i(x, y)):
				return true
	return false


## Every nav cell under water or rock.
func blocked_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in size.y:
		for x in size.x:
			if is_blocked(Vector2i(x, y)):
				for dy in TILE_CELLS:
					for dx in TILE_CELLS:
						out.append(Vector2i(x, y) * TILE_CELLS + Vector2i(dx, dy))
	return out


## Cells a unit can walk to from `from` (4-neighbour flood fill).
func reachable_from(from: Vector2i) -> Dictionary[Vector2i, bool]:
	var seen: Dictionary[Vector2i, bool] = {}
	if is_blocked(from):
		return seen
	seen[from] = true
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		for dir in DIRS:
			var next := cell + dir
			if in_map(next) and not seen.has(next) and not is_blocked(next):
				seen[next] = true
				queue.append(next)
	return seen


## Every base reaches every other base and no resource sits on water or rock.
func is_valid() -> bool:
	if spawns.size() < 2:
		return false
	var reach := reachable_from(spawns[0])
	for spawn in spawns:
		if not reach.has(spawn):
			return false
	for entry: Array in resources:
		if not reach.has(entry[1]):
			return false
	return true


# --- Building ---

func _build(obstacles: bool) -> void:
	terrain = PackedByteArray()
	terrain.resize(size.x * size.y)
	resources.clear()
	spawns.clear()
	_taken.clear()
	match id:
		Id.RIVERLANDS:
			_riverlands(obstacles)
		Id.HIGHLANDS:
			_highlands(obstacles)
		Id.OPEN:
			_open()
			return
	_symmetrize()
	_drop_unreachable_resources()


## The top half (rows above the middle) is what templates draw; the bottom
## half becomes the top half turned 180 degrees around the map centre.
func _symmetrize() -> void:
	var count := terrain.size()
	for i in count / 2:
		terrain[count - 1 - i] = terrain[i]
	var top: Array = []
	for entry: Array in resources:
		if (entry[1] as Vector2i).y < size.y / 2:
			top.append(entry)
	resources.clear()
	for entry: Array in top:
		resources.append(entry)
		resources.append([entry[0], mirror(entry[1])])


## A node walled in by water or rock would be useless; the mirror of a
## dropped node is dropped too, so the map stays fair.
func _drop_unreachable_resources() -> void:
	if spawns.is_empty() or is_blocked(spawns[0]):
		return
	var reach := reachable_from(spawns[0])
	var kept: Array = []
	for entry: Array in resources:
		if reach.has(entry[1]):
			kept.append(entry)
	resources = kept


## Spawns for the top half: each one and its mirror, in that order.
func _add_spawn_pair(cell: Vector2i) -> void:
	var jittered := cell + Vector2i(_rng.randi_range(-2, 2), _rng.randi_range(-2, 2))
	spawns.append(jittered)
	spawns.append(mirror(jittered))


func _paint(cell: Vector2i, kind: Terrain) -> void:
	if in_map(cell):
		terrain[cell.y * size.x + cell.x] = kind


func _near_spawn(cell: Vector2i, radius: int) -> bool:
	for spawn in spawns:
		var d := (cell - spawn).abs()
		if maxi(d.x, d.y) <= radius:
			return true
	return false


## Obstacles never reach into a base.
func _clear_bases() -> void:
	for spawn in spawns:
		for dx in range(-BASE_CLEAR, BASE_CLEAR + 1):
			for dy in range(-BASE_CLEAR, BASE_CLEAR + 1):
				var cell := spawn + Vector2i(dx, dy)
				if is_blocked(cell):
					_paint(cell, Terrain.GRASS)


## Each top-half base gets the standard clusters, each nudged a little:
## a grove of trees where the wood is, one rock for stone and one for
## metal, berry bushes as they are.
func _place_base_resources() -> void:
	for i in range(0, spawns.size(), 2):
		var base := spawns[i]
		for entry: Array in BASE_LAYOUT:
			var shift := Vector2i(_rng.randi_range(-JITTER, JITTER), _rng.randi_range(-JITTER, JITTER))
			var offsets: Array = entry[1]
			var centre: Vector2i = base + shift + offsets[0]
			match entry[0]:
				ResourceNode.Type.WOOD:
					_grow(entry[0], base + shift + Vector2i(-9, -8), _rng.randi_range(9, 12), true)
				ResourceNode.Type.STONE, ResourceNode.Type.METAL:
					_grow(entry[0], centre + Vector2i(0, 1), _rng.randi_range(6, 8), true)
				_:
					for offset: Vector2i in offsets:
						_add_resource(entry[0], base + offset + shift, true)


## Adds a node if its cell is in the top half and walkable, and keeps a
## cell away from nodes of other groups (see _taken). Neutral nodes also
## stay out of the bases.
func _add_resource(type: ResourceNode.Type, cell: Vector2i, in_base := false, group := -1) -> bool:
	if cell.x < 1 or cell.y < 1 or cell.x >= size.x - 1 or cell.y >= size.y / 2 - 1:
		return false
	if is_blocked(cell) or (not in_base and _near_spawn(cell, BASE_CLEAR)):
		return false
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var other: int = _taken.get(cell + Vector2i(dx, dy), -2)
			if other == -2:
				continue
			if (dx == 0 and dy == 0) or group == -1 or other != group:
				return false
	resources.append([type, cell])
	_taken[cell] = group
	return true


## A clump of `count` nodes on touching cells around `centre`: a grove of
## trees, or a rock of stone or metal squares. Returns how many fit.
func _grow(type: ResourceNode.Type, centre: Vector2i, count: int, in_base := false) -> int:
	_groups += 1
	var group := _groups
	var cells: Array[Vector2i] = []
	for attempt in 6:
		var start := centre + Vector2i(_rng.randi_range(-attempt, attempt), _rng.randi_range(-attempt, attempt))
		if _add_resource(type, start, in_base, group):
			cells.append(start)
			break
	# Compact: each new node goes on the free side closest to the first one
	# (a little randomness breaks ties), so rocks come out round-ish.
	var rejected: Dictionary[Vector2i, bool] = {}
	var tries := count * 4
	while cells.size() < count and tries > 0 and not cells.is_empty():
		tries -= 1
		var best := Vector2i(-1, -1)
		var best_score := 1 << 30
		for cell in cells:
			for dir in DIRS:
				var next := cell + dir
				if _taken.has(next) or rejected.has(next):
					continue
				var d := next - cells[0]
				var score := (d.x * d.x + d.y * d.y) * 4 + _rng.randi_range(0, 5)
				if score < best_score:
					best = next
					best_score = score
		if best.x < 0:
			break
		if _add_resource(type, best, in_base, group):
			cells.append(best)
		else:
			rejected[best] = true  # Can't go there: don't try it again.
	return cells.size()


## Up to `count` nodes of `type` around `centre`, closest spots first.
## Stone and metal make one rock of about 3 squares per node asked.
func _cluster(type: ResourceNode.Type, centre: Vector2i, count: int) -> int:
	if ResourceNode.is_block_type(type):
		return _grow(type, centre, count * 3)
	var placed := 0
	for ring in 5:
		for attempt in 8:
			if placed >= count:
				return placed
			var cell := centre + Vector2i(_rng.randi_range(-ring, ring), _rng.randi_range(-ring, ring)) * 2
			if _add_resource(type, cell):
				placed += 1
	return placed


## A random cell inside `area` (any terrain).
func _random_cell(area: Rect2i) -> Vector2i:
	return Vector2i(_rng.randi_range(area.position.x, area.end.x - 1), _rng.randi_range(area.position.y, area.end.y - 1))


## Cells covered by a random walk of `steps`, `radius` cells thick.
func _blob(start: Vector2i, steps: int, radius: int) -> Array[Vector2i]:
	var cells: Dictionary[Vector2i, bool] = {}
	var cell := start
	for _i in steps:
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				var c := cell + Vector2i(dx, dy)
				if in_map(c):
					cells[c] = true
		cell = (cell + DIRS[_rng.randi_range(0, 3)]).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	var out: Array[Vector2i] = []
	out.assign(cells.keys())
	return out


## A forest: dark ground packed with trees.
func _forest(start: Vector2i, steps: int) -> void:
	_groups += 1
	var group := _groups
	for cell in _blob(start, steps, 1):
		var kind := terrain_at(cell)
		if kind == Terrain.WATER or kind == Terrain.FORD or kind == Terrain.ROCK or _near_spawn(cell, BASE_CLEAR):
			continue
		_paint(cell, Terrain.DARK_GRASS)
		if _rng.randi_range(0, 9) < 7:
			_add_resource(ResourceNode.Type.WOOD, cell, false, group)


## Cosmetic patches of dirt or dark grass on open ground.
func _patches(kind: Terrain, count: int) -> void:
	for _i in count:
		var start := _random_cell(Rect2i(0, 0, size.x, size.y / 2))
		for cell in _blob(start, _rng.randi_range(6, 16), 1):
			if terrain_at(cell) == Terrain.GRASS:
				_paint(cell, kind)


# --- Open (tests): no randomness and no obstacles ---

## Only the first base has resources, like the host alone in a match
## before maps existed, so the tests keep their open spots.
func _open() -> void:
	spawns.assign(OPEN_SPAWNS)
	for entry: Array in BASE_LAYOUT:
		for offset: Vector2i in entry[1]:
			resources.append([entry[0], spawns[0] + offset])


# --- Riverlands: west against east across a river with a few fords ---

func _riverlands(obstacles: bool) -> void:
	var k := scale
	var half := size.y / 2
	var edge := maxi(size.x / 8, EDGE_MARGIN)
	_add_spawn_pair(Vector2i(edge, half / 2))
	_add_spawn_pair(Vector2i(size.x - 1 - edge, half / 2))
	_patches(Terrain.DIRT, 3 * k * k)
	if obstacles:
		_river()
	_clear_bases()
	_place_base_resources()
	# Woods on both banks.
	for _i in _rng.randi_range(3, 5) * k:
		_forest(_random_cell(Rect2i(4, 2, size.x - 8, half - 4)), _rng.randi_range(9, 17) * k)
	# Berries along the river, stone and metal in the open.
	for i in 2 * k:
		var west := _rng.randi_range(size.x * 5 / 16, size.x * 13 / 32)
		var x := west if i % 2 == 0 else size.x - 1 - west + 4
		_cluster(ResourceNode.Type.FOOD, Vector2i(x, _rng.randi_range(6, half - 8)), _rng.randi_range(2, 3))
	for _i in k * k:
		_cluster(ResourceNode.Type.STONE, _random_cell(Rect2i(size.x / 5, 3, size.x / 4, half - 8)), 2)
		_cluster(ResourceNode.Type.METAL, _random_cell(Rect2i(size.x * 3 / 5, 3, size.x / 4, half - 8)), 2)


## A river winding down the middle, 4 cells wide (6 on large maps). Its top
## half ends on the centre line so it joins its mirror. Fords (shallow,
## walkable) cross it.
func _river() -> void:
	var k := scale
	var reach := 3 if k == 3 else 2  # Cells each side of the centre line.
	var centre := size.x / 2 - 1  # Cells centre-reach+1..centre+reach mirror onto themselves.
	var half := size.y / 2
	var x := centre + _rng.randi_range(-6, 6) * k
	var columns: Array[int] = []
	for y in half:
		var left := half - 1 - y
		if absi(x - centre) >= left:
			x += signi(centre - x)
		elif _rng.randi_range(0, 2) == 0:
			x += _rng.randi_range(-1, 1)
		columns.append(x)
		for dx in range(1 - reach, reach + 1):
			_paint(Vector2i(x + dx, y), Terrain.WATER)
		for dx in [-reach, reach + 1]:
			if _rng.randi_range(0, 1) == 0:
				_paint(Vector2i(x + dx, y), Terrain.DIRT)
	# One or two fords per small-map height in the top half (mirrored
	# below), sometimes one in the middle.
	var fords: Array[int] = []
	var band := (half - 6) / k
	for i in k:
		fords.append(4 + i * band + _rng.randi_range(0, band / 3))
		if _rng.randi_range(0, 1) == 0:
			fords.append(4 + i * band + band / 2 + _rng.randi_range(0, band / 4))
	if _rng.randi_range(0, 1) == 0:
		fords.append(half - 3)
	for row in fords:
		for y in range(row, mini(row + 3, half)):
			for dx in range(1 - reach, reach + 1):
				_paint(Vector2i(columns[y] + dx, y), Terrain.FORD)


# --- Highlands: ridges and passes, a walled plateau in the middle ---

func _highlands(obstacles: bool) -> void:
	var k := scale
	var half := size.y / 2
	_add_spawn_pair(Vector2i(size.x * 5 / 16, half * 7 / 18))
	_add_spawn_pair(Vector2i(size.x - 1 - maxi(size.x / 7, EDGE_MARGIN), half / 2))
	_patches(Terrain.DIRT, 6 * k * k)
	_patches(Terrain.DARK_GRASS, 3 * k * k)
	if obstacles:
		_plateau()
		for _i in _rng.randi_range(4, 6) * k:
			_ridge(_random_cell(Rect2i(8, 4, size.x - 16, half - 6)), _rng.randi_range(26, 44) * k)
		for _i in 2 * k:
			for cell in _blob(_random_cell(Rect2i(10, 4, size.x - 20, half - 10)), _rng.randi_range(14, 26) * k, 1):
				_paint(cell, Terrain.WATER)
	_clear_bases()
	_place_base_resources()
	# Rich stone and metal on the plateau.
	var top := half - 6 * k
	var mid := size.x / 2
	_cluster(ResourceNode.Type.METAL, Vector2i(mid + _rng.randi_range(-5, 5) * k, top), 3 * k)
	_cluster(ResourceNode.Type.STONE, Vector2i(mid + _rng.randi_range(-7, 7) * k, top + 2 * k), 2 * k)
	# A few groves and outcrops between the ridges.
	for _i in _rng.randi_range(3, 4) * k * k:
		_forest(_random_cell(Rect2i(4, 2, size.x - 8, half - 4)), _rng.randi_range(5, 9) + 2 * (k - 1))
	for _i in k * k:
		_cluster(ResourceNode.Type.STONE, _random_cell(Rect2i(6, half / 2, size.x / 5, half / 3)), 2)
		_cluster(ResourceNode.Type.FOOD, _random_cell(Rect2i(size.x * 9 / 16, 4, size.x / 5, half / 3)), 2)


## A ring of rock around the centre, open on two opposite sides (north and
## south, or east and west) and sometimes on all four.
func _plateau() -> void:
	var k := scale
	var north_south := _rng.randi_range(0, 1) == 0
	var all_sides := _rng.randi_range(0, 3) == 0
	var gap := _rng.randi_range(3, 4) * k
	var inner := 9 * k
	var outer := inner + 1 + k
	for y in size.y / 2:
		for x in size.x:
			# Doubled offsets from the exact centre, so the ring is symmetric.
			var dx := 2 * x - (size.x - 1)
			var dy := 2 * y - (size.y - 1)
			var d2 := dx * dx + dy * dy
			if d2 < 4 * inner * inner or d2 >= 4 * outer * outer:
				continue
			var open_ns := absi(dx) <= 2 * gap
			var open_ew := absi(dy) <= 2 * gap
			if (open_ns and (north_south or all_sides)) or (open_ew and (not north_south or all_sides)):
				_paint(Vector2i(x, y), Terrain.DIRT)
				continue
			_paint(Vector2i(x, y), Terrain.ROCK)


## A rocky ridge 2 cells thick that wanders, with a pass here and there.
func _ridge(start: Vector2i, steps: int) -> void:
	var dir := _rng.randi_range(0, 7)
	var cell := start
	var gap := 0
	for _i in steps:
		if gap > 0:
			gap -= 1
		elif _rng.randi_range(0, 13) == 0:
			gap = 4
		else:
			for d in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
				if cell.y + d.y < size.y / 2:
					_paint(cell + d, Terrain.ROCK)
		if _rng.randi_range(0, 3) == 0:
			dir = (dir + _rng.randi_range(-1, 1) + 8) % 8
		cell = (cell + DIRS8[dir]).clamp(Vector2i.ONE, size - Vector2i(2, 2))
