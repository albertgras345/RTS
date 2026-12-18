extends SceneTree
## Control groups test: hosts a match (no clients) and drives the groups.
## Run: godot --headless --path . -s tests/test_control_groups.gd
##  1. Ctrl+1 saves the selection; 1 brings it back after a deselect.
##  2. 1 pressed twice quickly centres the camera on the group; slowly does not.
##  3. Shift+2 adds group 2 to the selection; 2 replaces it.
##  4. An empty group leaves the selection alone.
##  5. Dead units drop out of their group.
##  6. Selecting a group deselects the selected building.

const HOUSE_ID := 5

var _game: Node
var _groups: ControlGroups
var _failures: PackedStringArray = []
var _frame := 0


func _setup() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	if root.get_node("Network").host(17781) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_setup()
		return not _failures.is_empty() and _finish()
	if _frame < 5:  # Let the starting units spawn.
		return false
	_run()
	return _finish()


func _run() -> void:
	_groups = _game.get_node("ControlGroups") as ControlGroups
	_check(_groups != null, "Game should have a ControlGroups node")
	if _groups == null:
		return
	var mine: Array[Unit] = []
	for unit: Unit in _game.units.get_children():
		if unit.is_mine():
			mine.append(unit)
	_check(mine.size() >= 4, "need 4 of our units, got %d" % mine.size())
	if mine.size() < 4:
		return
	var a := mine[0]
	var b := mine[1]
	var c := mine[2]
	var d := mine[3]
	a.position = Vector2(100, 100)
	b.position = Vector2(300, 500)

	# 1. Ctrl+1 saves a and b, then 1 brings them back.
	_select_only([a, b])
	_press(KEY_1, true)
	_select_only([c])
	_press(KEY_1)
	_check(_selected() == [a, b], "1 should select group 1 (a, b)")

	# 2. Double press centres the camera; a slow second press does not.
	_game.camera.position = Vector2.ZERO
	_groups.recall(1, false, 100.0)
	_groups.recall(1, false, 101.0)
	_check(_game.camera.position == Vector2.ZERO, "a slow second press should not move the camera")
	_groups.recall(1, false, 101.2)
	_check(_game.camera.position == Vector2(200, 300), "a double press should centre the camera, got %s" % _game.camera.position)

	# 3. Shift adds, plain replaces.
	_select_only([d])
	_press(KEY_2, true)
	_select_only([a])
	_press(KEY_2, false, true)
	_check(_selected() == [a, d], "Shift+2 should add d to the selection")
	_press(KEY_KP_2)
	_check(_selected() == [d], "keypad 2 should select only group 2")

	# 4. An empty group leaves the selection alone.
	_check(not _groups.recall(7, false, 200.0), "group 7 should be empty")
	_check(_selected() == [d], "an empty group should not change the selection")

	# 5. Dead units drop out.
	a.take_damage(100000, null)
	_check(_groups.group_units(1) == [b], "a dead unit should leave its group")

	# 6. A building selected by click is deselected by a group.
	var house: Building = _game.place_building(1, HOUSE_ID, Vector2i(30, 20))
	_game._set_selected_building(house)
	_press(KEY_1)
	_check(not house.selected, "selecting a group should deselect the building")
	_check(_selected() == [b], "group 1 should now hold only b")


func _press(key: Key, ctrl := false, shift := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	_groups._unhandled_key_input(event)


func _select_only(chosen: Array) -> void:
	for unit: Unit in _game.units.get_children():
		unit.selected = unit in chosen


func _selected() -> Array:
	var out: Array = []
	for unit: Unit in _game.units.get_children():
		if unit.selected and not unit.is_queued_for_deletion():
			out.append(unit)
	return out


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_control_groups: PASS")
	else:
		print("test_control_groups: FAIL: " + "; ".join(_failures))
	quit(0 if _failures.is_empty() else 1)
	return true
