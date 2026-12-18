extends SceneTree
## Stone walls and keeps: hosts a match (no clients) and plays it fast.
## Run: godot --headless --path . -s tests/test_keep.gd
##  1. Dragging: a drag gives a straight wall 2 cells thick; a drag that
##     starts on our wall is trimmed to join it; bad sizes are refused.
##  2. Our walls may touch each other but not overlap.
##  3. No keep until the ring is closed. Workers outside finish the last
##     wall from outside (each cross-section rises as one).
##  4. The closed ring is a keep with 4 walls; a house fits inside.
##  5. Nobody can walk in until a door is added. A lone wall gets no door.
##  6. With a keep door, the owner walks in and an enemy still can't.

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
			_check(StoneWall.drag_rect(Vector2i(10, 10), Vector2i(19, 11)) == Rect2i(10, 10, 10, 2),
					"a sideways drag should give a 10 x 2 wall")
			_check(StoneWall.drag_rect(Vector2i(10, 10), Vector2i(9, 3)) == Rect2i(10, 3, 2, 8),
					"an upward drag should give a 2 x 8 wall")
			var taken: Array[Rect2i] = [Rect2i(30, 18, 12, 2)]
			_check(StoneWall.trim(Rect2i(30, 18, 2, 12), taken) == Rect2i(30, 20, 2, 10),
					"a drag starting on our wall should start after it")
			_check(not _game.can_place(WALL_ID, Vector2i(10, 30), 1, Vector2i(3, 3)), "a 3 x 3 wall is not a wall")
			_check(not _game.can_place(WALL_ID, Vector2i(10, 30), 1, Vector2i(30, 2)), "walls have a maximum length")
			# 2. A ring: top, left and right finished, bottom left to the workers.
			var top := _place_wall(Vector2i(30, 18), Vector2i(12, 2), true)
			var left := _place_wall(Vector2i(30, 20), Vector2i(2, 10), true)
			var right := _place_wall(Vector2i(40, 20), Vector2i(2, 10), true)
			_check(top != null and left != null and right != null, "walls should be allowed to touch our walls")
			_check(not _game.can_place(WALL_ID, Vector2i(35, 19), 1, Vector2i(4, 2)), "walls must not overlap")
			_check(not _game.can_place(HOUSE_ID, Vector2i(33, 15), 1), "other buildings keep their gap from walls")
			_bottom = _place_wall(Vector2i(30, 30), Vector2i(12, 2), false)
			_check(_bottom != null, "the bottom wall should fit")
			_game.keeps.refresh()
			_check(_game.keeps.keeps.is_empty(), "an open ring is no keep")
			for i in 3:
				var worker: Unit = _game._spawn_unit(_game.WORKER_SCENE, 1, 0, NavGrid.centre_of(Vector2i(34 + i, 34)))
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
				_check(found[0]["cells"].size() == 8 * 10, "the keep's inside should be 8 x 10 cells")
				_check(found[0]["owner_peer"] == 1, "the keep should be ours")
			_check(_game.can_place(HOUSE_ID, Vector2i(34, 22), 1), "a house should fit inside the keep")
			# 5. Closed: no way in, and a lone wall gets no door.
			var nav: NavGrid = _game.get_node("NavGrid")
			var outside := NavGrid.centre_of(Vector2i(35, 36))
			var inside := NavGrid.centre_of(Vector2i(35, 25))
			_check(not _reaches(nav.find_path(1, outside, inside), inside), "a closed keep should have no way in")
			var lone := _place_wall(Vector2i(50, 40), Vector2i(8, 2), true)
			_game.request_keep_door(lone.name, lone.block_centre(3))
			_check(not lone.has_door(), "a wall that closes no keep should get no door")
			# 6. Door in the middle of the bottom wall.
			_game.request_keep_door(_bottom.name, _bottom.block_centre(5))
			_check(_bottom.has_door(), "a keep wall should get a door")
			_check(_bottom.door_cells.count(1) == StoneWall.DOOR_WIDTH * StoneWall.THICKNESS,
					"the door should be %d sections wide, through the wall" % StoneWall.DOOR_WIDTH)
			_check(_bottom.max_hp_of(5) == StoneWall.KEEP_DOOR_HP and _bottom.block_hp[5] == StoneWall.KEEP_DOOR_HP,
					"door blocks should have door hp")
			_check(_reaches(nav.find_path(1, outside, inside), inside), "the owner should walk in through the door")
			_check(not _reaches(nav.find_path(ENEMY, outside, inside), inside), "an enemy should not pass the door")
			_game.request_keep_door(_bottom.name, _bottom.block_centre(5))
			_check(_bottom.door_cells.count(1) == StoneWall.DOOR_WIDTH * StoneWall.THICKNESS, "no second door on the first")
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
