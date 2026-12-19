extends SceneTree
## Forge on the starting stock: hosts a match (no clients) with the normal
## starting stock and empty storages, and plays it fast.
## Run: godot --headless --path . -s tests/test_forge_start_stock.gd
##  1. A new forge is on Auto.
##  2. With nothing gathered yet, the cart still supplies it from the
##     starting stock (Storage.take uses Game.unbanked), so it makes gear.
##  3. The stock goes down by what the cart took; the storage stays empty.

const STORAGE_ID := 4
const FORGE_ID := 9
const TIME_SCALE := 4.0
const TIMEOUT := 90.0

var _game: Node
var _storage: Storage
var _forge: Forge
var _stock_start := PackedInt32Array()
var _time := 0.0
var _failures: PackedStringArray = []
var _started := false


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	DebugSettings.reset()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	if root.get_node("Network").host(17796) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	_storage = _build(STORAGE_ID, Vector2i(60, 40)) as Storage
	_forge = _build(FORGE_ID, Vector2i(80, 40)) as Forge
	_check(_storage != null and _forge != null, "could not build the storage and forge")
	if _forge:
		_check(_forge.order == Forge.AUTO, "a new forge is not on Auto")
	_stock_start = _game.stock_of(1)


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	if _forge and Gear.total(_forge.output) > 0:
		var stock: PackedInt32Array = _game.stock_of(1)
		_check(stock[3] < _stock_start[3] or stock[0] < _stock_start[0], "the stock did not go down")
		_check(_storage.stored == PackedInt32Array([0, 0, 0, 0]),
				"goods appeared in the storage")
		return _finish()
	if _time > TIMEOUT:
		_check(false, "the forge made nothing from the starting stock (inputs %s)" % _forge.inputs)
		return _finish()
	return false


func _build(type_id: int, origin: Vector2i) -> Building:
	var building: Building = _game.place_building(1, type_id, origin)
	if building:
		while building.needs_work():
			building.work_block(building.next_block_to_work(building.centre()), 1000)
	return building


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_forge_start_stock: PASS")
	else:
		for failure in _failures:
			printerr("test_forge_start_stock: FAIL ", failure)
	Engine.time_scale = 1.0
	quit(0 if _failures.is_empty() else 1)
	return true
