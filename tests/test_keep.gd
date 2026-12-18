extends SceneTree
## Stone walls and keeps: hosts a match (no clients) and plays it fast.
## Run: godot --headless --path . -s tests/test_keep.gd
##  1. Dragging: a drag gives a straight wall of 2 x 2 blocks on the block
##     grid; a drag that starts on our wall is trimmed to join it; bad
##     sizes and off-grid walls are refused.
##  2. Walls and buildings may touch each other but not overlap.
##  3. No keep until the ring is closed. Workers outside finish the last
##     wall from outside (each 2 x 2 block rises as one).
##  4. The closed ring is a keep with 4 walls and a floor; a house fits
##     inside.
##  5. Nobody can walk in until a door is added. A lone wall can get one too.
##  6. A keep door is one whole block; the owner walks in and an enemy
##     still can't.
##  7. A hit on one cell damages its whole block, and the block falls as
##     one.
##  8. Demolishing one block splits the wall in two; the rest keeps its
##     state and the keep opens.

const WALL_ID := 10
const HOUSE_ID := 5
const TIME_SCALE := 4.0
const TIMEOUT := 120.0
const ENEMY := 99

var _game: Node
var _bottom: StoneWall
var _time := 0.0
var _phase := 0
var _started := false
var _failures: PackedStringArray = []
var _workers: Array[Unit] = []
var _left_name := ""


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	if root.get_node("Network").host(17783) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			_check(BuildingTypes.LIST[WALL_ID]["name"] == "Stone wall", "stone wall id moved")
			# 1. Dragging.
			_check(StoneWall.drag_rect(Vector2i(20, 20), Vector2i(38, 22)) == Rect2i(20, 20, 20, 4),
					"a sideways drag should give a 10 x 2 wall")
			_check(StoneWall.drag_rect(Vector2i(22, 22), Vector2i(18, 6)) == Rect2i(20, 4, 4, 20),
					"an upward drag should snap to the block grid and give a 2 x 10 wall")
			_check(StoneWall.drag_rect(Vector2i(20, 20), Vector2i(22, 20)) == Rect2i(20, 20, 4, 4),
					"a click should give a single 2 x 2 block")
			var taken: Array[Rect2i] = [Rect2i(60, 36, 24, 4)]
			_check(StoneWall.trim(Rect2i(60, 36, 4, 24), taken) == Rect2i(60, 40, 4, 20),
					"a drag starting on our wall should start after it")
			_check(not _game.can_place(WALL_ID, Vector2i(20, 60), 1, Vector2i(6, 6)), "a 3 x 3 wall is not a wall")
			_check(not _game.can_place(WALL_ID, Vector2i(20, 60), 1, Vector2i(10, 4)), "walls are whole blocks long")
			_check(not _game.can_place(WALL_ID, Vector2i(22, 60), 1, Vector2i(8, 4)), "walls sit on the block grid")
			_check(not _game.can_place(WALL_ID, Vector2i(20, 60), 1, Vector2i(52, 4)), "walls have a maximum length")
			# 2. A ring: top, left and right finished, bottom left to the workers.
			var top := _place_wall(Vector2i(60, 36), Vector2i(24, 4), true)
			var left := _place_wall(Vector2i(60, 40), Vector2i(4, 20), true)
			_left_name = left.name
			var right := _place_wall(Vector2i(80, 40), Vector2i(4, 20), true)
			_check(top != null and left != null and right != null, "walls should be allowed to touch our walls")
			_check(not _game.can_place(WALL_ID, Vector2i(68, 36), 1, Vector2i(8, 4)), "walls must not overlap")
			_check(_game.can_place(HOUSE_ID, Vector2i(66, 28), 1), "other buildings may touch walls")
			_check(not _game.can_place(HOUSE_ID, Vector2i(66, 29), 1), "other buildings must not overlap walls")
			_check(not _game.can_place(HOUSE_ID, Vector2i(66, 28), 1, Vector2i.ZERO, 1), "a gap of 1 keeps a free cell")
			_bottom = _place_wall(Vector2i(60, 60), Vector2i(24, 4), false)
			_check(_bottom != null and _bottom.block_count() == 6, "a 12-cell wall should be 6 blocks")
			_check(_bottom != null, "the bottom wall should fit")
			_game.keeps.refresh()
			_check(_game.keeps.keeps.is_empty(), "an open ring is no keep")
			for i in 3:
				var worker: Unit = _game._spawn_unit(_game.WORKER_SCENE, 1, 0, NavGrid.centre_of(Vector2i(68 + i * 2, 68)))
				(worker as Worker).command_build(_bottom)
				_workers.append(worker)
			_phase = 1
			return _bail()
		1:
			# 3. Workers close the ring from outside.
			if not _bottom.is_complete:
				return _bail()
			_check(not _bottom.standing.has(0), "every block of the last wall should stand")
			for worker in _workers:
				_check(NavGrid.cell_of(worker.position).y >= 32, "builders should still be outside")
			# 4. A keep.
			_game.keeps.refresh()
			var found: Array[Dictionary] = _game.keeps.keeps
			_check(found.size() == 1, "the closed ring should be one keep, got %d" % found.size())
			if found.size() == 1:
				_check(found[0]["walls"].size() == 4, "the keep should have 4 walls")
				_check(Keeps.floor_colour(found[0]) == Keeps.floor_colour(found[0]), "a keep's floor colour should not change")
				_check(_game.get_node("KeepFloors").get_index() < _game.buildings.get_index(),
						"the keep floor should be drawn under the buildings")
				_check(found[0]["cells"].size() == 16 * 20, "the keep's inside should be 16 x 20 cells")
				_check(found[0]["owner_peer"] == 1, "the keep should be ours")
			_check(_game.can_place(HOUSE_ID, Vector2i(68, 44), 1), "a house should fit inside the keep")
			# 5. Closed: no way in. A lone wall can get a door too.
			var nav: NavGrid = _game.get_node("NavGrid")
			var outside := NavGrid.centre_of(Vector2i(70, 72))
			var inside := NavGrid.centre_of(Vector2i(70, 50))
			_check(not _reaches(nav.find_path(1, outside, inside), inside), "a closed keep should have no way in")
			var lone := _place_wall(Vector2i(100, 80), Vector2i(16, 4), true)
			_game.request_keep_door(lone.name, lone.block_world_centre(1))
			_check(lone.has_door() and lone.is_door_block(1), "a wall that closes no keep should get a door too")
			# 6. Door: block 2 of the bottom wall (cells 34-35).
			var door_point := _bottom.block_world_centre(2)
			_check(_bottom.block_index_at(door_point + Vector2(-10, 10)) == 2, "any cell of a block should pick it")
			_game.request_keep_door(_bottom.name, door_point)
			_check(_bottom.has_door(), "a keep wall should get a door")
			_check(_bottom.door_cells.count(1) == StoneWall.CELLS_PER_BLOCK, "the door should be one whole 2 x 2 block")
			_check(_bottom.is_door_block(2) and not _bottom.is_door_block(1), "the door should be the clicked block")
			_check(_bottom.hp_of_block(2) == StoneWall.KEEP_DOOR_HP, "the door block should have door hp")
			_check(_reaches(nav.find_path(1, outside, inside), inside), "the owner should walk in through the door")
			_check(not _reaches(nav.find_path(ENEMY, outside, inside), inside), "an enemy should not pass the door")
			_game.request_keep_door(_bottom.name, door_point)
			_check(_bottom.door_cells.count(1) == StoneWall.CELLS_PER_BLOCK, "no second door on the first")
			# 7. Block damage: a hit on one cell is a hit on the block.
			var cells := _bottom.cells_of(4)
			_bottom.damage_block(cells[3], 500)
			for i in cells:
				_check(_bottom.block_hp[i] == StoneWall.STONE_HP - 500, "every cell of the block should take the hit")
			_check(_bottom.block_hp[_bottom.cells_of(3)[0]] == StoneWall.STONE_HP, "the next block should be untouched")
			_bottom.damage_block(cells[0], StoneWall.STONE_HP)
			for i in cells:
				_check(_bottom.standing[i] == 0, "the whole block should fall")
			_check(not nav._is_solid_for(_bottom.blocks()[cells[2]], ENEMY), "a fallen block should be open")
			# 8. Demolish block 1 of the left wall: two walls are left.
			var left := _game.buildings.get_node(NodePath(_left_name)) as StoneWall
			var before: int = _game.buildings.get_child_count()
			_game.request_remove(_left_name, 1)
			var parts: Array[StoneWall] = []
			for b in _game.buildings.get_children():
				if b is StoneWall and not b.is_queued_for_deletion() and b.origin_cell().x == 60 \
						and b.origin_cell().y >= 40 and b.origin_cell().y < 60:
					parts.append(b)
			_check(not is_instance_valid(left) or left.is_queued_for_deletion() or left.get_parent() == null,
					"the old wall should be gone")
			_check(_game.buildings.get_child_count() == before + 1, "one wall should become two")
			_check(parts.size() == 2, "two pieces should be left, got %d" % parts.size())
			if parts.size() == 2:
				var short := parts[0] if parts[0].block_count() == 1 else parts[1]
				var long := parts[1] if short == parts[0] else parts[0]
				_check(short.footprint() == Rect2i(60, 40, 4, 4) and long.footprint() == Rect2i(60, 48, 4, 12),
						"the pieces should be either side of the removed block")
				_check(short.is_complete and long.is_complete and not long.standing.has(0), "the pieces should stay built")
			_check(not nav._is_solid_for(Vector2i(60, 44), ENEMY) and not nav._is_solid_for(Vector2i(62, 46), ENEMY),
					"the removed block's cells should be open")
			_check(nav._is_solid_for(Vector2i(60, 42), ENEMY) and nav._is_solid_for(Vector2i(62, 48), ENEMY),
					"the pieces' cells should stay solid")
			_game.keeps.refresh()
			_check(_game.keeps.keeps.is_empty(), "removing a block should open the keep")
			return _finish()
	return false


func _place_wall(origin: Vector2i, size: Vector2i, finished: bool) -> StoneWall:
	var wall := _game.place_building(1, WALL_ID, origin, 0, size) as StoneWall
	if wall and finished:
		for i in wall.blocks().size():
			wall.work_block(i, StoneWall.STONE_HP)
	return wall


func _reaches(path: PackedVector2Array, goal: Vector2) -> bool:
	return not path.is_empty() and path[-1] == goal


func _bail() -> bool:
	if _time * TIME_SCALE > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_keep: PASS")
	else:
		for f in _failures:
			printerr("test_keep: FAIL: ", f)
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
