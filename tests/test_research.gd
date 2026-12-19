extends SceneTree
## Research test: hosts a match (no clients) on a free port and plays it fast.
## Run: godot --headless --path . -s tests/test_research.gd
##  1. Only the next tier of a track can be researched (not steel before
##     iron), and with "Free upgrades" off a player who can't pay gets nothing.
##  2. Iron weapons is charged when it starts; the church is busy meanwhile.
##  3. When it is done the weapons tier is 2 on the server and on the host's
##     screen, and the forge takes a sword order it refused before.

const STORAGE_ID := 4
const CHURCH_ID := 8
const FORGE_ID := 9
const TIME_SCALE := 4.0
const TIMEOUT := 60.0
const IRON := 0
const STEEL := 1
const MAIL := 2

var _game: Node
var _storage: Storage
var _church: Church
var _forge: Forge
var _sword := Gear.item_of(Gear.Kind.WEAPON, Equipment.Weapon.SWORD)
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
	if network.host(17793) != OK:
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
			_check(Research.name_of(IRON) == "Iron weapons" and Research.name_of(STEEL) == "Steel weapons",
					"topic ids moved")
			_storage = _build(STORAGE_ID, Vector2i(60, 40)) as Storage
			_church = _build(CHURCH_ID, Vector2i(80, 40)) as Church
			_forge = _build(FORGE_ID, Vector2i(60, 60)) as Forge
			if _storage == null or _church == null or _forge == null:
				_check(false, "buildings should be placed")
				return _finish()
			_game.request_forge_order(_forge.name, _sword)
			_check(_forge.order == Forge.AUTO, "sword refused before research")
			# 1. Order of tiers, and paying.
			DebugSettings.free_upgrades = false  # After the match start reset the settings.
			_game._stock[1] = PackedInt32Array([0, 0, 0, 0])  # Spend the starting stock.
			_game.request_research(_church.name, STEEL)
			_check(_church.researching == Research.NONE, "steel refused before iron")
			_game.request_research(_church.name, IRON)
			_check(_church.researching == Research.NONE, "iron refused without the goods")
			for type in ResourceNode.TYPE_NAMES.size():
				_storage.store(type, 500)
			var before: PackedInt32Array = _game.stock_of(1)
			# 2. Charged; busy.
			_game.request_research(_church.name, IRON)
			_check(_church.researching == IRON, "iron weapons started")
			var after: PackedInt32Array = _game.stock_of(1)
			var cost := Research.cost(IRON)
			for type in cost.size():
				_check(after[type] == before[type] - cost[type], "iron weapons charged")
			_game.request_research(_church.name, MAIL)
			_check(_church.researching == IRON, "a busy church takes no second topic")
			_next()
		1:  # 3. Done.
			if _church.researching == Research.NONE:
				_check(_game.gear_tier(1, Gear.Track.WEAPONS) == 2, "weapons tier 2 on the server")
				_check(_game.gear_tier(1, Gear.Track.ARMOUR) == 1, "armour still tier 1")
				_next()
		2:
			if _time - _mark > 0.5:  # The tiers RPC reaches the host's screen.
				_check(_game.my_gear_tier(Gear.Track.WEAPONS) == 2, "weapons tier 2 on the host's screen")
				_game.request_forge_order(_forge.name, _sword)
				_check(_forge.order == _sword, "sword order taken after research")
				_check(Research.is_next(STEEL, _game.tiers_of(1)), "steel weapons is next")
				return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d" % _phase)
		return _finish()
	return false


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
		print("test_research: PASS")
	else:
		print("test_research: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	DebugSettings.reset()
	quit(0 if _failures.is_empty() else 1)
	return true
