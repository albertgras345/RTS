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
# Grid maths here works in whole cells: every "/" between integers is
# meant to round down.
@warning_ignore_start("integer_division")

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
## OPEN map resources around the first base, in tiles from its centre:
## [type, nodes]. Generated maps use MapResources instead.
const BASE_LAYOUT := [
	[ResourceNode.Type.WOOD, [Vector2i(-10, -8), Vector2i(-11, -5), Vector2i(-9, -10), Vector2i(-6, -10)]],
	[ResourceNode.Type.STONE, [Vector2i(10, -8), Vector2i(10, -5)]],
	[ResourceNode.Type.METAL, [Vector2i(10, 4), Vector2i(10, 7)]],
	[ResourceNode.Type.FOOD, [Vector2i(-11, 4), Vector2i(-11, 7)]],
]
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


## Cells a unit can walk to from `from` (4-neighbour flood fill), going
## around `solid` cells too (e.g. solid_cells(): stone and metal blocks).
func reachable_from(from: Vector2i, solid: Dictionary[Vector2i, bool] = {}) -> Dictionary[Vector2i, bool]:
	var seen: Dictionary[Vector2i, bool] = {}
	if is_blocked(from) or solid.has(from):
		return seen
	seen[from] = true
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		for dir in DIRS:
			var next := cell + dir
			if in_map(next) and not seen.has(next) and not is_blocked(next) and not solid.has(next):
				seen[next] = true
				queue.append(next)
	return seen


## Tiles under stone and metal blocks (solid until mined out).
func solid_cells() -> Dictionary[Vector2i, bool]:
	var solid: Dictionary[Vector2i, bool] = {}
	for entry: Array in resources:
		if ResourceNode.is_block_type(entry[0]):
			solid[entry[1]] = true
	return solid


## Cells whose resource a worker starting in `reach` can gather: open
## cells in `reach`, and every block of a rock with a block next to
## `reach` (the rock is dug from that side).
func gatherable(reach: Dictionary[Vector2i, bool], solid: Dictionary[Vector2i, bool]) -> Dictionary[Vector2i, bool]:
	var out := reach.duplicate()
	var queue: Array[Vector2i] = []
	for cell: Vector2i in solid:
		for dir in DIRS:
			if reach.has(cell + dir):
				out[cell] = true
				queue.append(cell)
				break
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		for dir in DIRS:
			var next := cell + dir
			if solid.has(next) and not out.has(next):
				out[next] = true
				queue.append(next)
	return out


## Every base reaches every other base, going around rocks, and every
## resource can be gathered.
func is_valid() -> bool:
	if spawns.size() < 2:
		return false
	var solid := solid_cells()
	var reach := reachable_from(spawns[0], solid)
	for spawn in spawns:
		if not reach.has(spawn):
			return false
	var ok := gatherable(reach, solid)
	for entry: Array in resources:
		if is_blocked(entry[1]) or not ok.has(entry[1]):
			return false
	return true


# --- Building ---

func _build(obstacles: bool) -> void:
	terrain = PackedByteArray()
	terrain.resize(size.x * size.y)
	resources.clear()
	spawns.clear()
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
	var solid := solid_cells()
	var ok := gatherable(reachable_from(spawns[0], solid), solid)
	var kept: Array = []
	for entry: Array in resources:
		if ok.has(entry[1]):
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


## A random cell inside `area` (any terrain).
func _random_cell(area: Rect2i) -> Vector2i:
	return Vector2i(_rng.randi_range(area.position.x, area.end.x - 1), _rng.randi_range(area.position.y, area.end.y - 1))


## Cells covered by a random walk of `steps`, `radius` cells thick.
func _blob(start: Vector2i, steps: int, radius: int) -> Array[Vector2i]:
	var covered: Dictionary[Vector2i, bool] = {}
	var cell := start
	for _i in steps:
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				var c := cell + Vector2i(dx, dy)
				if in_map(c):
					covered[c] = true
		cell = (cell + DIRS[_rng.randi_range(0, 3)]).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	var out: Array[Vector2i] = []
	out.assign(covered.keys())
	return out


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
	var area := k * k
	var placer := MapResources.new(self, _rng)
	placer.place_base_kits()
	# Berries by the river; stone and metal out in the open, away from the
	# bases so they are worth fighting for; then thick woods on both banks.
	placer.scatter(MapResources.Kind.BERRIES, 2 * area, Rect2i(), placer.prefer_near(Terrain.WATER))
	placer.scatter(MapResources.Kind.STONE, 2 * area, Rect2i(), placer.prefer_far_from_bases())
	placer.scatter(MapResources.Kind.METAL, 2 * area, Rect2i(), placer.prefer_far_from_bases())
	placer.forests(20)
	placer.scatter(MapResources.Kind.GROVE, 3 * area)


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
	var area := k * k
	var placer := MapResources.new(self, _rng)
	placer.place_base_kits()
	# Rich stone and metal inside the plateau ring (its top half).
	var plateau := Rect2i(size.x / 2 - 7 * k, half - 8 * k, 14 * k, 8 * k)
	placer.scatter(MapResources.Kind.METAL, 1, plateau, Callable(), 180 * k)
	placer.scatter(MapResources.Kind.STONE, 1, plateau, Callable(), 150 * k)
	# Outcrops and berries between the ridges, then woods (fewer than in
	# the lowlands) and small groves.
	placer.scatter(MapResources.Kind.STONE, 2 * area, Rect2i(), placer.prefer_near(Terrain.ROCK, 10))
	placer.scatter(MapResources.Kind.METAL, area, Rect2i(), placer.prefer_far_from_bases())
	placer.scatter(MapResources.Kind.BERRIES, 2 * area)
	placer.forests(12)
	placer.scatter(MapResources.Kind.GROVE, 4 * area)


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
