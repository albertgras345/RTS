extends SceneTree
## Command card test: hosts a match (no clients) and drives the card.
## Run: godot --headless --path . -s tests/test_command_card.gd
##  1. Our workers: Economy (Q) and Military (W) categories and Stop; the
##     card claims those keys from the camera, not the empty ones.
##  2. Q opens Economy, Q again places a lumber camp and goes back to the
##     top; Esc closes an open category.
##  3. A barracks' Weapon category sets the gear its troops fetch.
##  4. An unfinished building offers Cancel on C.
##  5. Clicking a resource shows it in the info panel with amount left of
##     its total.

const BARRACKS_ID := 6
const TIMEOUT := 10.0

var _main: Node
var _game: Node
var _card: CommandCard
var _panel: BuildingPanel
var _time := 0.0
var _phase := 0
var _barracks: Barracks
var _failures: PackedStringArray = []
var _started := false


func _setup() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	_game = _main.get_node("Game")
	_card = _main.get_node("HUD/CommandCard")
	for child in _main.get_children():
		if child is BuildingPanel:
			_panel = child
	if root.get_node("Network").host(17783) != OK:
		_check(false, "could not host")
	_main.get_node("Lobby").hide()
	_game.start_server()


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			if _workers().is_empty():
				return _timed_out()
			_check_workers()
			_phase = 1
		1:
			_check_barracks()
			_phase = 2
		2:
			_check(_barracks.gear_loadout[0] == Equipment.Weapon.SWORD,
					"the card's Sword sets the barracks' weapon, got %d" % _barracks.gear_loadout[0])
			_check(_card.path() == PackedStringArray(["Weapon"]),
					"choosing a weapon stays in the Weapon category")
			_check_cancel()
			_check_resource()
			return _finish()
	return _timed_out()


func _check_workers() -> void:
	for worker in _workers():
		worker.selected = true
	_card.refresh()
	_check(_card.visible, "card shows with workers selected")
	_check(_card.entry_at(0).get("name") == "Economy" and _card.entry_at(1).get("name") == "Military",
			"Q = Economy, W = Military")
	_check(_card.entry_at(Commands.STOP_SLOT).get("name") == "Stop", "X = Stop")
	_check(_card.claims_key(KEY_W) and not _card.claims_key(KEY_A), "card claims W (filled) but not A (empty)")
	_key(KEY_Q)
	_check(_card.path() == PackedStringArray(["Economy"]), "Q opens Economy")
	_check(_card.entry_at(0).get("name") == "Lumber camp", "Economy starts with the lumber camp")
	_key(KEY_ESCAPE)
	_check(_card.path().is_empty(), "Esc goes back one level")
	_key(KEY_Q)
	_key(KEY_Q)
	_check(_game.is_placing(), "Q, Q starts placing a lumber camp")
	_check(_card.path().is_empty(), "placing goes back to the top page")
	_check(not _card.claims_key(KEY_W), "the card lets go of its keys while placing")
	_game.cancel_placing()
	for worker in _workers():
		worker.selected = false


func _check_barracks() -> void:
	_barracks = _game.place_building(1, BARRACKS_ID, Vector2i(60, 40)) as Barracks
	_check(_barracks != null, "barracks should fit")
	while _barracks.needs_work():
		_barracks.work_block(_barracks.next_block_to_work(_barracks.centre()), 10000)
	_game._set_selected_building(_barracks)
	_card.refresh()
	_check(_card.entry_at(0).get("name") == "Weapon", "barracks: Q = Weapon")
	_card.press(0)
	_card.press(Equipment.Weapon.SWORD)


func _check_cancel() -> void:
	var house: Building = _game.place_building(1, BuildingTypes.id_of("House"), Vector2i(80, 40))
	_game._set_selected_building(house)
	_card.refresh()
	_check(_card.entry_at(Commands.CANCEL_SLOT).get("name") == "Cancel", "blueprint: C = Cancel")
	_key(KEY_C)
	_check(house.is_queued_for_deletion(), "C cancels the blueprint")


func _check_resource() -> void:
	var tree: ResourceNode = preload("res://scenes/economy/resource_node.tscn").instantiate()
	tree.amount = 30
	tree.position = Vector2(1500, 300)
	_game.resources.add_child(tree, true)
	tree.take(10)
	_game._select(tree.position, tree.position, false)
	_panel._refresh()
	_check(_panel.panel.visible and _panel.title.text == "Tree", "clicking a tree inspects it")
	_check(_panel.body.text.contains("Wood left: 20 / 30"), "amount left of total: " + _panel.body.text)
	_check(not _card.visible, "nothing to do with a tree")


func _key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	_card._unhandled_key_input(event)


func _workers() -> Array[Unit]:
	var result: Array[Unit] = []
	for unit: Unit in _game.units.get_children():
		if unit is Worker and unit.is_mine():
			result.append(unit)
	return result


func _timed_out() -> bool:
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_command_card: PASS")
	else:
		print("test_command_card: FAIL: " + "; ".join(_failures))
	quit(0 if _failures.is_empty() else 1)
	return true
