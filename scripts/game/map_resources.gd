class_name MapResources
extends RefCounted
## Places a generated map's resources: the kit every base gets, then
## whatever the map's template asks for (rocks, berries, groves, forests).
## A template only says what it wants, how much and roughly where; this
## finds the spots and grows the shapes, so a new map needs no hand-placed
## resources (see docs/design.md, "Maps").
##
## 1. Sites. A few candidate centres are drawn at random (in an area, or on
##    a ring around a base) and the best one wins. A candidate must have
##    enough free ground for the shape, keep away from the bases, from
##    other clusters and from the mirrors of both; among those it scores
##    the free ground, a little randomness and the template's preference
##    (near water, spread out from the base's other resources...).
## 2. Shapes. Over the site, a field is the distance to 1 to 3 random
##    ellipses (lobes, stretched and turned) plus coarse value noise. The
##    `count` free cells with the lowest field, connected to the best one,
##    make the shape, so it bends around water and rock; a smoothing pass
##    then fills notches and cuts off spurs. Forests come out as big lumpy
##    blobs, rocks as rough boulders and berries as tight clumps.
##
## Everything goes in the top half of the map and GameMap mirrors it, so
## mirror sites count when checking distances. Only the map's integer
## random generator is used, so every peer places exactly the same nodes.

# Grid maths here works in whole cells: every "/" between integers is
# meant to round down.
@warning_ignore_start("integer_division")

enum Kind { FOREST, GROVE, BERRIES, STONE, METAL }

## Per kind: resource type, nodes per cluster on a small map [min, max],
## most lobes, noise strength (0-1000), most stretch (tenths: 20 = twice as
## long as wide), noise lattice spacing in tiles, free tiles kept around it
## (gap) and least distance between two clusters of the kind (spread).
const SPEC := {
	Kind.FOREST: {"type": ResourceNode.Type.WOOD, "size": [45, 110], "lobes": 3, "rough": 900, "stretch": 22, "lattice": 4, "gap": 3, "spread": 0},
	Kind.GROVE: {"type": ResourceNode.Type.WOOD, "size": [10, 18], "lobes": 2, "rough": 1200, "stretch": 22, "lattice": 3, "gap": 2, "spread": 8},
	Kind.BERRIES: {"type": ResourceNode.Type.FOOD, "size": [6, 7], "lobes": 1, "rough": 700, "stretch": 18, "lattice": 2, "gap": 2, "spread": 14},
	Kind.STONE: {"type": ResourceNode.Type.STONE, "size": [10, 14], "lobes": 2, "rough": 1000, "stretch": 24, "lattice": 2, "gap": 2, "spread": 14},
	Kind.METAL: {"type": ResourceNode.Type.METAL, "size": [9, 12], "lobes": 2, "rough": 1000, "stretch": 24, "lattice": 2, "gap": 2, "spread": 14},
}
## What every base gets: [kind, least and most distance from the base
## centre in tiles, size [min, max]].
const BASE_KIT := [
	[Kind.BERRIES, 6, 8, [6, 7]],
	[Kind.GROVE, 9, 11, [16, 22]],
	[Kind.STONE, 9, 11, [9, 11]],
	[Kind.METAL, 9, 11, [8, 10]],
]
## Tiles around a base centre kept free even of the base's own resources
## (room for the starting units and the first buildings).
const BASE_CORE := 5
## Percent of a forest's edge tiles that get a tree (inside, all do).
const FOREST_EDGE_FILL := 80
## Candidate sites tried per cluster.
const TRIES := 14
## Directions for stretching a lobe (half the compass is enough: an
## ellipse turned 180 degrees is the same).
const AXES: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(2, 1), Vector2i(1, 1), Vector2i(1, 2),
	Vector2i(0, 1), Vector2i(-1, 2), Vector2i(-1, 1), Vector2i(-2, 1),
]
## 16 compass directions, times 100 (for rings around a base).
const RING: Array[Vector2i] = [
	Vector2i(100, 0), Vector2i(92, 38), Vector2i(71, 71), Vector2i(38, 92),
	Vector2i(0, 100), Vector2i(-38, 92), Vector2i(-71, 71), Vector2i(-92, 38),
	Vector2i(-100, 0), Vector2i(-92, -38), Vector2i(-71, -71), Vector2i(-38, -92),
	Vector2i(0, -100), Vector2i(38, -92), Vector2i(71, -71), Vector2i(92, -38),
]
const DIRS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

var _map: GameMap
var _rng: RandomNumberGenerator
## Last row (exclusive) resources may use: the top half less a row, so a
## cluster never touches its own mirror.
var _rows := 0
## cell -> group of the node there. Nodes of one group may touch; other
## groups keep a free tile between them.
var _taken: Dictionary[Vector2i, int] = {}
var _groups := 0
## Placed clusters: [kind, centre, radius, base index or -1].
var _sites: Array = []
## Lazily built distance fields (tiles to the nearest tile of a terrain).
var _distance: Dictionary = {}


func _init(map: GameMap, rng: RandomNumberGenerator) -> void:
	_map = map
	_rng = rng
	_rows = map.size.y / 2 - 1


# --- What templates call ---

## Every top-half base gets BASE_KIT around it, each piece in its own
## direction from the centre.
func place_base_kits() -> void:
	for i in range(0, _map.spawns.size(), 2):
		var base := _map.spawns[i]
		if base.y >= _rows:
			continue
		var kit := BASE_KIT.duplicate()
		# Shuffle with the map's generator (Array.shuffle is not seeded).
		for j in range(kit.size() - 1, 0, -1):
			var k := _rng.randi_range(0, j)
			var swap: Variant = kit[j]
			kit[j] = kit[k]
			kit[k] = swap
		for piece: Array in kit:
			var size_range: Array = piece[3]
			var count := _rng.randi_range(size_range[0], size_range[1])
			var near: int = piece[1]
			var far: int = piece[2]
			var spread := func(cell: Vector2i) -> int:
				return _distance_to_kit(cell, i) * 12
			# A second, wider ring for cramped bases (map edges, water).
			for widen in [0, 3]:
				var pick := func() -> Vector2i:
					return base + RING[_rng.randi_range(0, RING.size() - 1)] * _rng.randi_range(near, far + widen) / 100
				if _place(piece[0], count, pick, spread, i) > 0:
					break


## `count` clusters of `kind` (more on bigger maps: times the area) with
## centres in `area` (tiles, top half; empty = anywhere). `prefer` scores a
## centre (higher is better), e.g. prefer_near(Terrain.WATER).
func scatter(kind: Kind, count: int, area := Rect2i(), prefer := Callable(), size_scale := 100) -> int:
	var where := _area(area)
	var placed := 0
	for _i in count:
		var nodes := _size_of(kind) * size_scale / 100
		if _place(kind, nodes, func() -> Vector2i: return _random_cell(where), prefer, -1) > 0:
			placed += 1
	return placed


## Forests until they cover `percent` of the free ground in `area`, or no
## site is left.
func forests(percent: int, area := Rect2i(), prefer := Callable()) -> int:
	var where := _area(area)
	var free := 0
	for y in range(where.position.y, where.end.y):
		for x in range(where.position.x, where.end.x):
			if not _map.is_blocked(Vector2i(x, y)) and not _near_base(Vector2i(x, y), GameMap.BASE_CLEAR + 1):
				free += 1
	var target := free * percent / 100
	var covered := 0
	var misses := 0
	while covered < target and misses < 20:
		var placed := _place(Kind.FOREST, _size_of(Kind.FOREST), func() -> Vector2i: return _random_cell(where), prefer, -1)
		if placed == 0:
			misses += 1
		covered += placed
	return covered


## A preference for sites close to `kind` terrain (e.g. berries by a river).
func prefer_near(kind: GameMap.Terrain, weight := 30) -> Callable:
	var field := _distance_field(kind)
	return func(cell: Vector2i) -> int: return -weight * mini(field.get(cell, 99), 30)


## A preference for sites far from every base.
func prefer_far_from_bases(weight := 4) -> Callable:
	return func(cell: Vector2i) -> int: return weight * isqrt(_nearest_base_d2(cell))


# --- Sites ---

## Picks the best of TRIES candidates from `pick` and grows a cluster
## there. Returns the nodes placed (0: no site found).
func _place(kind: Kind, count: int, pick: Callable, prefer: Callable, base := -1) -> int:
	var radius := _radius_of(count, kind)
	var best := Vector2i(-1, -1)
	var best_score := -(1 << 40)
	for _try in TRIES:
		var cell: Vector2i = pick.call()
		var free := _free_around(cell, radius, kind, base)
		if free * 100 < _disc_area(radius) * 70 or not _spaced(kind, cell, radius, base):
			continue
		var score := free * 10 + _rng.randi_range(0, 60)
		if prefer.is_valid():
			score += prefer.call(cell)
		if score > best_score:
			best = cell
			best_score = score
	if best.x < 0:
		return 0
	var cells := _shape(kind, best, count, base)
	# Small clusters must be whole (a berry patch is 6 or 7 bushes); big
	# ones may lose a third to water, rock or neighbours.
	if cells.size() < count if count < 15 else cells.size() * 3 < count * 2:
		return 0
	return _commit(kind, best, cells, radius, base)


## Far enough from the bases, from other clusters and from the mirrors of
## all of them (including its own).
func _spaced(kind: Kind, cell: Vector2i, radius: int, base: int) -> bool:
	var spec: Dictionary = SPEC[kind]
	var gap: int = spec["gap"]
	var mirror := _map.mirror(cell)
	if _d2(cell, mirror) < _sq(2 * radius + gap):
		return false
	if base < 0 and _near_base(cell, GameMap.BASE_CLEAR + 1 + radius):
		return false
	for site: Array in _sites:
		var other: Vector2i = site[1]
		var need := radius + (site[2] as int) + maxi(gap, SPEC[site[0]]["gap"])
		if site[0] == kind and site[3] == base:
			need = maxi(need, spec["spread"])
		for at in [other, _map.mirror(other)]:
			if _d2(cell, at) < _sq(need):
				return false
	return true


## How many tiles in the disc of `radius` around `centre` a cluster of
## `kind` could use.
func _free_around(centre: Vector2i, radius: int, kind: Kind, base: int) -> int:
	var free := 0
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy <= radius * radius and _allowed(centre + Vector2i(dx, dy), kind, base, -1):
				free += 1
	return free


## True if a node of `kind` may go on `cell` for cluster `group`.
func _allowed(cell: Vector2i, kind: Kind, base: int, group: int) -> bool:
	if cell.x < 1 or cell.y < 1 or cell.x >= _map.size.x - 1 or cell.y >= _rows:
		return false
	if _map.is_blocked(cell) or _map.terrain_at(cell) == GameMap.Terrain.FORD:
		return false
	if base < 0:
		if _near_base(cell, GameMap.BASE_CLEAR + 1):
			return false
	elif _near_base(cell, BASE_CORE):
		return false
	var solid := ResourceNode.is_block_type(SPEC[kind]["type"])
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var next := cell + Vector2i(dx, dy)
			var other: int = _taken.get(next, -2)
			if other != -2 and (other != group or (dx == 0 and dy == 0)):
				return false
			# Rocks keep off fords and stay a tile from water and cliffs, so
			# they never close a crossing or a pass.
			if solid and (_map.is_blocked(next) or _map.terrain_at(next) == GameMap.Terrain.FORD):
				return false
	return true


# --- Shapes ---

## About `count` connected free cells around `centre` in an organic shape.
func _shape(kind: Kind, centre: Vector2i, count: int, base: int) -> Array[Vector2i]:
	var spec: Dictionary = SPEC[kind]
	var group := _groups + 1  # The group _commit will use.
	var reach := isqrt(count * 3) + 3
	# Lobes: the first sits on the centre, others nearby; each is an ellipse
	# of about count / lobes tiles, stretched along one of AXES.
	var lobes: Array = []
	var lobe_count := _rng.randi_range(1, spec["lobes"])
	var lobe_area := count * 13 / (10 * lobe_count) + 1
	for i in lobe_count:
		var offset := Vector2i.ZERO
		if i > 0:
			var spread := maxi(1, reach / 2)
			offset = Vector2i(_rng.randi_range(-spread, spread), _rng.randi_range(-spread, spread))
		var stretch := _rng.randi_range(13, spec["stretch"])
		# Squared semi-axes in tenths of a tile: a * b = area / pi, a / b = stretch.
		var a2 := lobe_area * stretch * 1000 / 314
		var b2 := lobe_area * 100000 / (314 * stretch)
		lobes.append([centre + offset, AXES[_rng.randi_range(0, AXES.size() - 1)], maxi(a2, 1), maxi(b2, 1)])
	var noise := _lattice(reach * 2 + 1, spec["lattice"])
	var rough: int = spec["rough"]
	var origin := centre - Vector2i(reach, reach)
	# Field per free cell.
	var field: Dictionary[Vector2i, int] = {}
	var start := Vector2i(-1, -1)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var here := centre + Vector2i(dx, dy)
			if not _allowed(here, kind, base, group):
				continue
			var value := _noise_at(noise, here - origin, spec["lattice"]) * rough / 1000
			var nearest := 1 << 40
			for lobe: Array in lobes:
				nearest = mini(nearest, _ellipse(here - (lobe[0] as Vector2i), lobe[1], lobe[2], lobe[3]))
			value += mini(nearest, 1 << 20)
			field[here] = value
			if start.x < 0 or value < field[start]:
				start = here
	if start.x < 0:
		return []
	# Grow from the lowest cell, always taking the lowest cell next to the
	# shape: connected, exactly `count` cells if there is room.
	var shape: Dictionary[Vector2i, bool] = {start: true}
	var frontier: Array[Vector2i] = []
	var cell := start
	while shape.size() < count:
		for dir in DIRS:
			var next := cell + dir
			if field.has(next) and not shape.has(next) and not frontier.has(next):
				frontier.append(next)
		if frontier.is_empty():
			break
		var best := 0
		for i in range(1, frontier.size()):
			if field[frontier[i]] < field[frontier[best]]:
				best = i
		cell = frontier[best]
		frontier.remove_at(best)
		shape[cell] = true
	_smooth(shape, field)
	var out: Array[Vector2i] = []
	out.assign(shape.keys())
	out.sort_custom(_before)
	return out


## Fills notches (a free cell with 3 or 4 sides in the shape) and cuts off
## spurs (a cell with at most one side in it), once each.
func _smooth(shape: Dictionary[Vector2i, bool], field: Dictionary[Vector2i, int]) -> void:
	if shape.size() < 15:
		return  # Small shapes keep their exact size.
	var cells: Array[Vector2i] = []
	cells.assign(shape.keys())
	cells.sort_custom(_before)
	var add: Array[Vector2i] = []
	var cut: Array[Vector2i] = []
	for cell in cells:
		if _sides_in(shape, cell) <= 1:
			cut.append(cell)
		for dir in DIRS:
			var next := cell + dir
			if not shape.has(next) and field.has(next) and not add.has(next) and _sides_in(shape, next) >= 3:
				add.append(next)
	for cell in cut:
		shape.erase(cell)
	for cell in add:
		shape[cell] = true


func _sides_in(shape: Dictionary[Vector2i, bool], cell: Vector2i) -> int:
	var sides := 0
	for dir in DIRS:
		if shape.has(cell + dir):
			sides += 1
	return sides


## About 1000 on the edge of an ellipse with squared semi-axes a2 and b2
## (tenths of a tile), along `axis`; less inside, more outside.
func _ellipse(d: Vector2i, axis: Vector2i, a2: int, b2: int) -> int:
	var along := d.x * axis.x + d.y * axis.y
	var across := d.x * axis.y - d.y * axis.x
	var length2 := axis.x * axis.x + axis.y * axis.y
	return (along * along * b2 + across * across * a2) * 100000 / (length2 * a2 * b2)


## Random values 0-1000 on a square lattice covering `span` tiles, one
## point every `spacing` tiles.
func _lattice(span: int, spacing: int) -> Array[PackedInt32Array]:
	var points := span / spacing + 2
	var rows: Array[PackedInt32Array] = []
	for y in points:
		var row := PackedInt32Array()
		row.resize(points)
		for x in points:
			row[x] = _rng.randi_range(0, 1000)
		rows.append(row)
	return rows


## Value noise: the lattice blended between its 4 nearest points.
func _noise_at(rows: Array[PackedInt32Array], at: Vector2i, spacing: int) -> int:
	var lx := at.x / spacing
	var ly := at.y / spacing
	var fx := at.x % spacing
	var fy := at.y % spacing
	var top := rows[ly][lx] * (spacing - fx) + rows[ly][lx + 1] * fx
	var bottom := rows[ly + 1][lx] * (spacing - fx) + rows[ly + 1][lx + 1] * fx
	return (top * (spacing - fy) + bottom * fy) / (spacing * spacing)


## Puts the nodes on the map. Forests also darken their ground, and only
## FOREST_EDGE_FILL percent of their edge gets trees, for a ragged rim.
func _commit(kind: Kind, centre: Vector2i, cells: Array[Vector2i], radius: int, base: int) -> int:
	_groups += 1
	var type: ResourceNode.Type = SPEC[kind]["type"]
	var shape: Dictionary[Vector2i, bool] = {}
	for cell in cells:
		shape[cell] = true
	var placed := 0
	for cell in cells:
		if kind == Kind.FOREST:
			_map.terrain[cell.y * _map.size.x + cell.x] = GameMap.Terrain.DARK_GRASS
			if _sides_in(shape, cell) < 4 and _rng.randi_range(1, 100) > FOREST_EDGE_FILL:
				continue
		_map.resources.append([type, cell])
		_taken[cell] = _groups
		placed += 1
	_sites.append([kind, centre, radius, base])
	return placed


# --- Helpers ---

func _size_of(kind: Kind) -> int:
	var range_: Array = SPEC[kind]["size"]
	var nodes := _rng.randi_range(range_[0], range_[1])
	# Forests grow with the map (half as fast as its width), so big maps
	# get some big woods and not only more of the same.
	if kind == Kind.FOREST:
		nodes = nodes * (_map.scale + 1) / 2
	return nodes


## Radius of the disc a cluster of `count` nodes needs.
func _radius_of(count: int, kind: Kind) -> int:
	var radius := isqrt(count * 100 / 314) + 1
	if kind == Kind.FOREST:
		radius += 1  # Lumpy: give the lobes room.
	return radius


func _disc_area(radius: int) -> int:
	var area := 0
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy <= radius * radius:
				area += 1
	return area


## Distance from `cell` to the nearest piece already placed for base `base`.
func _distance_to_kit(cell: Vector2i, base: int) -> int:
	var best := 30
	for site: Array in _sites:
		if site[3] == base:
			best = mini(best, isqrt(_d2(cell, site[1])))
	return best


func _near_base(cell: Vector2i, radius: int) -> bool:
	return _nearest_base_d2(cell) <= radius * radius


func _nearest_base_d2(cell: Vector2i) -> int:
	var best := 1 << 40
	for spawn in _map.spawns:
		best = mini(best, _d2(cell, spawn))
	return best


## `area` clipped to the part of the map resources may use.
func _area(area: Rect2i) -> Rect2i:
	var usable := Rect2i(1, 1, _map.size.x - 2, _rows - 1)
	return usable if area.size == Vector2i.ZERO else usable.intersection(area)


func _random_cell(area: Rect2i) -> Vector2i:
	return Vector2i(_rng.randi_range(area.position.x, area.end.x - 1), _rng.randi_range(area.position.y, area.end.y - 1))


## Tiles from each tile to the nearest `kind` tile (breadth-first; only up
## to 30 tiles away).
func _distance_field(kind: GameMap.Terrain) -> Dictionary:
	if _distance.has(kind):
		return _distance[kind]
	var field := {}
	var queue: Array[Vector2i] = []
	for y in _map.size.y:
		for x in _map.size.x:
			if _map.terrain_at(Vector2i(x, y)) == kind:
				field[Vector2i(x, y)] = 0
				queue.append(Vector2i(x, y))
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		var d: int = field[cell]
		if d >= 30:
			continue
		for dir in DIRS:
			var next := cell + dir
			if _map.in_map(next) and not field.has(next):
				field[next] = d + 1
				queue.append(next)
	_distance[kind] = field
	return field


func _before(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y or (a.y == b.y and a.x < b.x)


static func _d2(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return d.x * d.x + d.y * d.y


static func _sq(value: int) -> int:
	return value * value


static func isqrt(value: int) -> int:
	if value <= 0:
		return 0
	var root := int(sqrt(float(value)))
	while root * root > value:
		root -= 1
	while (root + 1) * (root + 1) <= value:
		root += 1
	return root
