extends SceneTree
## Minimap test: hosts a match (no clients) and checks the minimap.
## Run: godot --headless --path . -s tests/test_minimap.gd
##  1. The minimap sits on the HUD and maps map corners to its corners.
##  2. It shows every unit and resource, and each building's blocks, with
##     their team, and drops blocks that are knocked down.
##  3. A left click on it moves the camera to that spot of the map.

var _game: Node
var _main: Node
var _failures: PackedStringArray = []
var _frame := 0


func _setup() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	_game = _main.get_node("Game")
	var network := root.get_node("Network")
	if network.host(17790) != OK:
		_check(false, "could not host")
	_main.get_node("Lobby").hide()
	_game.start_server()


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_setup()
		return false
	if _frame < 5:
		return false  # Let the starting units spawn.
	_run_checks()
	return _finish()


func _run_checks() -> void:
	var minimap := _find_minimap()
	_check(minimap != null, "minimap should be on the HUD")
	if minimap == null:
		return
	minimap.size = Vector2(240, 135)

	# 1. Mapping.
	var map_size := Vector2(NavGrid.map_size) * NavGrid.CELL
	_check(minimap.world_to_minimap(map_size).is_equal_approx(minimap.size), "map corner -> minimap corner")
	_check(minimap.minimap_to_world(minimap.size / 2.0).is_equal_approx(map_size / 2.0), "minimap centre -> map centre")
	_check(minimap.minimap_to_world(Vector2(-50, 999)) == Vector2(0, map_size.y), "clicks outside are kept on the map")

	# 2. Markers.
	var marks: Dictionary = minimap.markers()
	_check(marks["units"].size() == _game.units.get_child_count() and marks["units"].size() > 0,
		"every unit is shown (%d of %d)" % [marks["units"].size(), _game.units.get_child_count()])
	_check(marks["resources"].size() == _game.resources.get_child_count() and marks["resources"].size() > 0,
		"every resource is shown")
	var building: Building = _game.place_building(1, 0, Vector2i(30, 20))
	_check(building != null, "a building should be placed")
	if building:
		building.is_complete = true
		var standing := building.standing.duplicate()
		for i in standing.size():
			standing[i] = 1
		building.standing = standing
		var blocks: Array = minimap.markers()["blocks"]
		_check(blocks.size() == building.blocks().size(), "every standing block is shown")
		_check(blocks.all(func(b: Array) -> bool: return b[1] == building.team), "blocks carry the owner's team")
		standing[0] = 0
		building.standing = standing
		_check(minimap.markers()["blocks"].size() == building.blocks().size() - 1, "a fallen block is not shown")

	# 3. Click moves the camera.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(60, 30)
	minimap._gui_input(click)
	var expected: Vector2 = minimap.minimap_to_world(click.position)
	_check(_game.camera.position.is_equal_approx(expected),
		"camera should move to %s, is at %s" % [expected, _game.camera.position])


func _find_minimap() -> Minimap:
	for child in _main.get_node("HUD").get_children():
		if child is Minimap:
			return child
	return null


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("FAIL: ", what)


func _finish() -> bool:
	root.get_node("Network").leave()
	if _failures.is_empty():
		print("test_minimap: all checks passed")
		quit(0)
	else:
		quit(1)
	return true
