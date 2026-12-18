extends SceneTree
## Headless map generation test (GameMap), no network.
## Run: godot --headless --path . -s tests/test_map_gen.gd
## Exits with code 0 if every check passes, 1 otherwise.
## For each map, size and several seeds:
## - the same id and seed give exactly the same map (peers stay in sync),
## - different seeds give different maps,
## - the map is point-symmetric (fair) and every base reaches the others,
## - no resource sits on water or rock, bases are clear and have every resource,
## - rocks never cut a base off, and every resource can be gathered,
## - resources come in clusters: berry patches of 6 or 7 bushes, rocks of
##   several blocks, packed forests,
## - Riverlands has a river with fords, Highlands has rock and no river,
## - medium and large maps are 2x and 3x as wide and tall, with more of everything,
## - the open map the match tests use has no obstacles.

const SEEDS: Array[int] = [1, 2, 3, 42, 1234, 99991, 2147483000]
## Base resources count if within this many cells of the base centre.
const BASE_REACH := 14

var _failures := 0


func _initialize() -> void:
	for map_id in GameMap.NAMES.size():
		for size_id in GameMap.SIZE_NAMES.size():
			# Fewer seeds for the bigger (slower) sizes.
			for seed_value in SEEDS.slice(0, SEEDS.size() if size_id == 0 else 3):
				_check_map(map_id, seed_value, size_id)
		_check_variation(map_id)
	_check_maps_differ()
	var open := GameMap.generate(GameMap.Id.OPEN, 5)
	_check(open.is_valid() and open.blocked_cells().is_empty(), "the open test map has no obstacles")
	_check(open.spawns[0] == Vector2i(14, 11), "the open test map keeps the old bases")
	print("test_map_gen: %s" % ("FAIL (%d)" % _failures if _failures else "OK"))
	quit(1 if _failures else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + what)


func _check_map(map_id: int, seed_value: int, size_id: int) -> void:
	var label := "%s %s seed %d" % [GameMap.NAMES[map_id], GameMap.SIZE_NAMES[size_id], seed_value]
	var map := GameMap.generate(map_id, seed_value, size_id)
	var again := GameMap.generate(map_id, seed_value, size_id)
	var area := map.scale * map.scale
	_check(map.size == Vector2i(96, 96) * (size_id + 1), label + ": size")
	_check(map.terrain == again.terrain, label + ": same seed, same terrain")
	_check(str(map.resources) == str(again.resources), label + ": same seed, same resources")
	_check(map.spawns == again.spawns, label + ": same seed, same spawns")
	_check(map.is_valid(), label + ": every base reaches the others")
	_check(map.spawns.size() == 4, label + ": 4 bases")

	var symmetric := true
	for y in map.size.y:
		for x in map.size.x:
			var cell := Vector2i(x, y)
			if map.terrain_at(cell) != map.terrain_at(map.mirror(cell)):
				symmetric = false
	_check(symmetric, label + ": terrain is point-symmetric")
	for i in range(0, map.spawns.size(), 2):
		_check(map.spawns[i + 1] == map.mirror(map.spawns[i]), label + ": facing bases mirror each other")

	var cells := {}
	for entry: Array in map.resources:
		cells[entry[1]] = entry[0]
		_check(not map.is_blocked(entry[1]), label + ": resource on open ground")
	for entry: Array in map.resources:
		_check(cells.get(map.mirror(entry[1]), -1) == entry[0], label + ": every resource has its mirror")

	for spawn in map.spawns:
		var clear := true
		for dx in range(-GameMap.BASE_CLEAR, GameMap.BASE_CLEAR + 1):
			for dy in range(-GameMap.BASE_CLEAR, GameMap.BASE_CLEAR + 1):
				if map.is_blocked(spawn + Vector2i(dx, dy)) and map.in_map(spawn + Vector2i(dx, dy)):
					clear = false
		_check(clear, label + ": base %s has no water or rock" % spawn)
		var types := {}
		for entry: Array in map.resources:
			var d := ((entry[1] as Vector2i) - spawn).abs()
			if maxi(d.x, d.y) <= BASE_REACH:
				types[entry[0]] = types.get(entry[0], 0) + 1
		for type in ResourceNode.TYPE_NAMES.size():
			_check(types.get(type, 0) >= 2, label + ": base %s has %s" % [spawn, ResourceNode.TYPE_NAMES[type]])

	var water := 0
	var ford := 0
	var rock := 0
	for byte in map.terrain:
		water += 1 if byte == GameMap.Terrain.WATER else 0
		ford += 1 if byte == GameMap.Terrain.FORD else 0
		rock += 1 if byte == GameMap.Terrain.ROCK else 0
	if map_id == GameMap.Id.RIVERLANDS:
		_check(water > 200 * map.scale and ford >= 16, label + ": river with fords (water %d, ford %d)" % [water, ford])
		# The river splits west from east: without the fords there is no way across.
		var dry := GameMap.generate(map_id, seed_value, size_id)
		for i in dry.terrain.size():
			if dry.terrain[i] == GameMap.Terrain.FORD:
				dry.terrain[i] = GameMap.Terrain.WATER
		_check(not dry.reachable_from(dry.spawns[0]).has(dry.spawns[1]), label + ": only the fords cross the river")
	else:
		_check(rock > 150 * area and ford == 0, label + ": ridges and no river (rock %d)" % rock)
	_check(map.resources.size() > 300 * area and map.resources.size() < 4000 * area, label + ": %d resources" % map.resources.size())
	_check_clusters(map, label)


## Nodes of one cluster touch; different clusters keep a tile apart, so
## 4-connected groups of one type are the clusters.
func _check_clusters(map: GameMap, label: String) -> void:
	var by_cell := {}
	for entry: Array in map.resources:
		by_cell[entry[1]] = entry[0]
	var seen := {}
	var biggest_wood := 0
	for entry: Array in map.resources:
		var start: Vector2i = entry[1]
		if seen.has(start):
			continue
		var type: int = entry[0]
		var size := 0
		var queue: Array[Vector2i] = [start]
		seen[start] = true
		while not queue.is_empty():
			var cell: Vector2i = queue.pop_back()
			size += 1
			for dir in GameMap.DIRS:
				var next := cell + dir
				if by_cell.get(next, -1) == type and not seen.has(next):
					seen[next] = true
					queue.append(next)
		match type:
			ResourceNode.Type.FOOD:
				_check(size >= 6 and size <= 7, label + ": berry patch of %d bushes at %s" % [size, start])
			ResourceNode.Type.STONE, ResourceNode.Type.METAL:
				_check(size >= 5, label + ": rock of %d blocks at %s" % [size, start])
			ResourceNode.Type.WOOD:
				biggest_wood = maxi(biggest_wood, size)
	_check(biggest_wood >= 40, label + ": packed forests (biggest %d trees)" % biggest_wood)


func _check_variation(map_id: int) -> void:
	var a := GameMap.generate(map_id, SEEDS[0])
	var b := GameMap.generate(map_id, SEEDS[1])
	_check(a.terrain != b.terrain, GameMap.NAMES[map_id] + ": seeds change the terrain")
	_check(str(a.resources) != str(b.resources), GameMap.NAMES[map_id] + ": seeds change the resources")


func _check_maps_differ() -> void:
	var river := GameMap.generate(GameMap.Id.RIVERLANDS, 7)
	var highlands := GameMap.generate(GameMap.Id.HIGHLANDS, 7)
	_check(river.spawns[0] != highlands.spawns[0] or river.terrain != highlands.terrain, "the two maps differ")
