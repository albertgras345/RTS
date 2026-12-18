extends SceneTree
## Building info panel test: hosts a match (no clients) and plays it fast.
## Run: godot --headless --path . -s tests/test_building_panel.gd
##  1. Blueprints say how far they are built, and their slots/cart wait.
##  2. Finished: hp, the house slot countdowns, the storage cart timer and
##     the stable breeding timer are replicated and shown.
##  3. Once out, house villagers and the cart show as "out"; a dead
##     villager's slot counts down its 15 s.
##  4. A camp shows what it takes and holds, and when it is broken.
##  5. Selecting a building shows the panel; deselecting hides it.

const HOUSE_ID := 5
const STORAGE_ID := 4
const STABLE_ID := 7
const LUMBER_ID := 0
const TIME_SCALE := 4.0
const TIMEOUT := 40.0

var _main: Node
var _game: Node
var _panel: BuildingPanel
var _house: House
var _storage: Storage
var _stable: Stable
var _camp: Camp
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _failures: PackedStringArray = []
var _started := false


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	_game = _main.get_node("Game")
	for child in _main.get_children():
		if child is BuildingPanel:
			_panel = child
	_check(_panel != null, "main should add the building panel")
	if root.get_node("Network").host(17781) != OK:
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
			_check(BuildingTypes.LIST[HOUSE_ID]["name"] == "House", "house id moved")
			_check(BuildingTypes.LIST[STABLE_ID]["name"] == "Stable", "stable id moved")
			_house = _place(HOUSE_ID, Vector2i(60, 40)) as House
			_storage = _place(STORAGE_ID, Vector2i(72, 40)) as Storage
			_stable = _place(STABLE_ID, Vector2i(60, 54)) as Stable
			_camp = _place(LUMBER_ID, Vector2i(76, 56)) as Camp
			if not (_house and _storage and _stable and _camp):
				return _finish()
			var text := BuildingPanel.describe(_house)
			_check(text.contains("Blueprint: 0 / 12 blocks built (0%)"), "house blueprint line: " + text)
			_check(text.contains("Slot 2: starts when finished"), "house slots wait: " + text)
			_check(text.contains("C to cancel"), "blueprint hint")
			_check(BuildingPanel.describe(_storage).contains("Cart: comes when finished"), "storage cart wait")
			_check(BuildingPanel.describe(_stable).contains("Next horse: starts when finished"), "stable wait")
			_house.work_block(0, 10000)
			_check(BuildingPanel.describe(_house).contains("Blueprint: 1 / 12"), "one block built")
			_next()
		1:
			for building: Building in [_house, _storage, _stable, _camp]:
				while building.needs_work():
					building.work_block(building.next_block_to_work(building.centre()), 10000)
			_next()
		2:
			if _time - _mark > 1.0:
				var left := _house.slot_timers[0]
				_check(left > 2.0 and left < 3.5, "house slot counts down from 4 s, got %.1f" % left)
				_check(_storage.cart_left > 0.0 and _storage.cart_left < 1.5, "cart counts down from 2 s, got %.1f" % _storage.cart_left)
				_check(_stable.breed_left > 6.0 and _stable.breed_left < 7.5, "horse counts down from 8 s, got %.1f" % _stable.breed_left)
				var text := BuildingPanel.describe(_house)
				_check(text.contains("HP %d / %d   Blocks standing 12 / 12" % [_house.max_total_hp(), _house.max_total_hp()]), "house hp: " + text)
				_check(text.contains("Working") and text.contains("Slot 1: next in"), "house countdown text: " + text)
				_check(text.contains("Hold Delete to demolish"), "finished hint")
				_check(BuildingPanel.describe(_stable).contains("Riderless horses: 0 / 5"), "no horses yet")
				_next()
		3:
			if _time - _mark > 4.0:
				var text := BuildingPanel.describe(_house)
				_check(text.contains("Villagers: 2 / 2 out") and text.contains("Slot 1: out"), "villagers out: " + text)
				_check(BuildingPanel.describe(_storage).contains("Cart: out"), "cart out: " + BuildingPanel.describe(_storage))
				_house_worker().take_damage(10000, null)
				_next()
		4:
			if _time - _mark > 1.0:
				var waiting := 0
				for value in _house.slot_timers:
					if value > 12.5 and value < 14.5:
						waiting += 1
				_check(waiting == 1, "dead villager's slot counts down 15 s: %s" % _house.slot_timers)
				_check(BuildingPanel.describe(_house).contains("Villagers: 1 / 2 out"), "one villager out")
				_next()
		5:
			if _time - _mark > 3.0:  # The first horse came at 8 s.
				_check(_stable.riderless == 1, "stable counts its horse, got %d" % _stable.riderless)
				_next()
		6:
			_camp.store(ResourceNode.Type.WOOD, 12)
			var text := BuildingPanel.describe(_camp)
			_check(text.contains("Takes: Wood") and text.contains("Stored: Wood 12"), "camp goods: " + text)
			_check(BuildingPanel.title_of(_camp) == "Lumber camp", "camp title")
			_check(BuildingPanel.describe(_storage).contains("Stored: nothing"), "empty storage")
			@warning_ignore("integer_division")
			for i in _camp.blocks().size() / 2:
				_camp.damage_block(i, 10000)
			_check(BuildingPanel.describe(_camp).contains("Broken"), "broken camp")
			_game._set_selected_building(_house)
			_next()
		7:
			_check(_panel.panel.visible and _panel.title.text == "House", "panel shows the selected house")
			_game._set_selected_building(null)
			_next()
		8:
			_check(not _panel.panel.visible, "panel hides with no building selected")
			return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


func _place(id: int, origin: Vector2i) -> Building:
	var building: Building = _game.place_building(1, id, origin)
	_check(building != null, "%s should fit at %s" % [BuildingTypes.LIST[id]["name"], origin])
	return building


func _house_worker() -> Unit:
	for unit in _game.units.get_children():
		if unit is Worker and unit.has_meta("home") and unit.get_meta("home") == _house:
			return unit
	return null


func _next() -> void:
	_phase += 1
	_mark = _time


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_building_panel: PASS")
	else:
		print("test_building_panel: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
