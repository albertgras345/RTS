class_name Fauna
extends RefCounted
## Where the wild animals of a match start (see Animal). The server works it
## out once from the map, after the resources, and spawns the animals; they
## then reach clients through the unit spawner like any unit.
##
## Like the map, it is point-symmetric: groups are placed in the top half
## and each is copied onto the mirrored cell, so both sides get the same
## hunting. Nothing goes near a base.
##   - Deer herds graze by the woods and berry bushes.
##   - Boars root about in the woods.
##   - Wolf packs keep further out, towards the middle of the map.

## Groups per half map on a small map (96 x 96 tiles); bigger maps get more.
## Cells here are map tiles (GameMap.TILE_CELLS nav cells each).
const DEER_HERDS := 3
const BOAR_GROUPS := 2
const WOLF_PACKS := 1
## Animals per group: [min, max].
const GROUP_SIZE: Array[Vector2i] = [Vector2i(3, 5), Vector2i(1, 2), Vector2i(2, 3)]
## Closest a group may start to any base centre, in cells.
const BASE_DISTANCE := 16
const WOLF_BASE_DISTANCE := 22
## Deer and boars start within this many cells of their resource.
const NEAR_RESOURCE := 3
const TRIES := 60
const REFERENCE_AREA := 96 * 96


## [[Animal.Species, map tile, herd id]] for every animal of the match. Empty on
## the plain OPEN map the headless match tests use.
static func plan(map: GameMap, seed_value: int) -> Array:
	var out: Array = []
	if map.id == GameMap.Id.OPEN:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x0fa0a
	var size := map.size
	var scale := float(size.x * size.y) / REFERENCE_AREA
	var taken: Dictionary[Vector2i, bool] = {}
	var counts := [
		[Animal.Species.DEER, maxi(1, roundi(DEER_HERDS * scale))],
		[Animal.Species.BOAR, maxi(1, roundi(BOAR_GROUPS * scale))],
		[Animal.Species.WOLF, maxi(1, roundi(WOLF_PACKS * scale))],
	]
	var herd := 0
	for entry: Array in counts:
		var kind: Animal.Species = entry[0]
		for _i in entry[1]:
			var centre := _group_centre(map, kind, rng, taken)
			if centre == Vector2i(-1, -1):
				continue
			var range_size := GROUP_SIZE[kind]
			var members := _members(map, centre, rng.randi_range(range_size.x, range_size.y), taken)
			for cell in members:
				out.append([kind, cell, herd])
			for cell in members:
				var mirrored := map.mirror(cell)
				taken[mirrored] = true
				out.append([kind, mirrored, herd + 1])
			herd += 2
	return out


## A free top-half cell for a group of `kind`, or (-1, -1) if none was found.
static func _group_centre(map: GameMap, kind: Animal.Species, rng: RandomNumberGenerator,
		taken: Dictionary[Vector2i, bool]) -> Vector2i:
	var size := map.size
	var near: Array[Vector2i] = []
	if kind != Animal.Species.WOLF:
		for entry: Array in map.resources:
			var type: int = entry[0]
			var cell: Vector2i = entry[1]
			var wanted := type == ResourceNode.Type.WOOD or (kind == Animal.Species.DEER and type == ResourceNode.Type.FOOD)
			if wanted and cell.y < size.y / 2:
				near.append(cell)
	var min_distance := WOLF_BASE_DISTANCE if kind == Animal.Species.WOLF else BASE_DISTANCE
	for _try in TRIES:
		var cell: Vector2i
		if near.is_empty():
			cell = Vector2i(rng.randi_range(2, size.x - 3), rng.randi_range(2, size.y / 2 - 2))
		else:
			var offset := Vector2i(rng.randi_range(-NEAR_RESOURCE, NEAR_RESOURCE), rng.randi_range(-NEAR_RESOURCE, NEAR_RESOURCE))
			cell = near[rng.randi_range(0, near.size() - 1)] + offset
		if cell.y < size.y / 2 and _free(map, cell, taken) and _base_distance(map, cell) >= min_distance:
			return cell
	return Vector2i(-1, -1)


## Up to `count` free cells round `centre` (centre first), marked as taken.
static func _members(map: GameMap, centre: Vector2i, count: int, taken: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for ring in 3:
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				var cell := centre + Vector2i(dx, dy)
				if cells.size() < count and maxi(absi(dx), absi(dy)) == ring \
						and cell.y < map.size.y / 2 and _free(map, cell, taken):
					cells.append(cell)
					taken[cell] = true
	return cells


static func _free(map: GameMap, cell: Vector2i, taken: Dictionary[Vector2i, bool]) -> bool:
	if not map.in_map(cell) or map.is_blocked(cell) or taken.has(cell):
		return false
	for entry: Array in map.resources:
		if entry[1] == cell:
			return false
	return true


## Cells (the larger of dx, dy) to the closest base centre.
static func _base_distance(map: GameMap, cell: Vector2i) -> int:
	var best := 1 << 30
	for spawn in map.spawns:
		var d := (cell - spawn).abs()
		best = mini(best, maxi(d.x, d.y))
	return best
