extends SceneTree
## Forge and armoury test: hosts a match (no clients) on a free port and
## plays it fast.
## Run: godot --headless --path . -s tests/test_forge.gd
##  1. The storage's cart brings the forge wood, food and metal; the stock
##     goes down by what it took.
##  2. On Auto the forge makes tier 1 gear only, and a cart takes it to the
##     armoury.
##  3. A tier 2 order (sword) is refused; a bow order is kept and the forge
##     makes bows.
##  4. A demolished armoury drops its gear as a pile.

const STORAGE_ID := 4
const FORGE_ID := 9
const ARMOURY_ID := 11
const TIME_SCALE := 4.0
const TIMEOUT := 120.0

var _game: Node
var _storage: Storage
var _forge: Forge
var _armoury: Armoury
var _stock_start := PackedInt32Array()
var _bows_before := 0
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _failures: PackedStringArray = []
var _started := false


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	DebugSettings.reset()
	DebugSettings.timer_scale = 0.25
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	var network := root.get_node("Network")
	if network.host(17791) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	_game._stock[1] = PackedInt32Array([0, 0, 0, 0])  # No starting stock: only the storages count.


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			_check(BuildingTypes.LIST[ARMOURY_ID]["name"] == "Armoury", "armoury id moved")
			_check(BuildingTypes.LIST[FORGE_ID]["name"] == "Forge", "forge id moved")
			_storage = _build(STORAGE_ID, Vector2i(60, 40)) as Storage
			_forge = _build(FORGE_ID, Vector2i(80, 40)) as Forge
			_armoury = _build(ARMOURY_ID, Vector2i(60, 60)) as Armoury
			if _storage == null or _forge == null or _armoury == null:
				_check(false, "buildings should be placed")
				return _finish()
			for type in [ResourceNode.Type.WOOD, ResourceNode.Type.FOOD, ResourceNode.Type.METAL]:
				_storage.store(type, 200)
			_stock_start = _game.stock_of(1)
			_next()
		1:  # 1. Supply.
			if Gear.total(_forge.inputs) > 0 or _forge.making != Gear.NONE:
				var stock: PackedInt32Array = _game.stock_of(1)
				_check(Gear.total(stock) < Gear.total(_stock_start), "goods taken to the forge leave the stock")
				_check(stock == _storage.stored, "stock matches the storage")
				_next()
		2:  # 2. Auto makes tier 1 gear; a cart takes it to the armoury.
			if _armoury.gear_total() >= 2:
				for item in Gear.count():
					if _armoury.gear[item] > 0:
						_check(Gear.tier(item) == 1, "auto made %s, above tier 1" % Gear.name_of(item))
				_next()
		3:  # 3. Orders.
			var sword := Gear.item_of(Gear.Kind.WEAPON, Equipment.Weapon.SWORD)
			var bow := Gear.item_of(Gear.Kind.WEAPON, Equipment.Weapon.BOW)
			_game.request_forge_order(_forge.name, sword)
			_check(_forge.order == Forge.AUTO, "sword (tier 2) refused without research")
			_game.request_forge_order(_forge.name, bow)
			_check(_forge.order == bow, "bow order kept")
			_bows_before = _bows()
			_next()
		4:
			if _bows() >= _bows_before + 2:
				_next()
		5:  # 4. Pile.
			var held := _armoury.gear_total()
			var piles_before: int = _game.piles.get_child_count()
			_game.request_remove(_armoury.name)
			_check(_game.piles.get_child_count() == piles_before + 1, "armoury drops a pile")
			if _game.piles.get_child_count() > piles_before:
				var pile: GoodsPile = _game.piles.get_child(_game.piles.get_child_count() - 1)
				_check(pile.gear_total() == held, "pile holds the armoury's gear")
			return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


## Bows made so far: in the forge, the armoury and carts.
func _bows() -> int:
	var bow := Gear.item_of(Gear.Kind.WEAPON, Equipment.Weapon.BOW)
	var count: int = _forge.output[bow] + _armoury.gear[bow]
	for cart: Cart in _game.get_tree().get_nodes_in_group("carts"):
		count += cart.gear_cargo[bow]
	return count


func _build(type_id: int, origin: Vector2i) -> Building:
	var building: Building = _game.place_building(1, type_id, origin)
	if building:
		while building.needs_work():
			building.work_block(building.next_block_to_work(building.centre()), 1000)
	return building


func _next() -> void:
	_phase += 1
	_mark = _time


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_forge: PASS")
	else:
		print("test_forge: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	DebugSettings.reset()
	quit(0 if _failures.is_empty() else 1)
	return true
