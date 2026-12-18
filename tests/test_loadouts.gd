extends SceneTree
## Loadout test: hosts a match (no clients) on a free port and plays it fast.
## Run: godot --headless --path . -s tests/test_loadouts.gd
##  1. A barracks loadout that can't be carried (spear + shield) is refused;
##     spear + gambeson is kept.
##  2. The new troops walk to the armoury and take what is there: 3 spears
##     and 5 gambesons for 5 troops. Then they walk on to the rally point.
##  3. Once 2 more spears reach the armoury, the two troops without one go
##     back for them on their own.
##  4. The forge's Auto makes what the loadout lacks.

const BARRACKS_ID := 6
const FORGE_ID := 9
const ARMOURY_ID := 11
const TIME_SCALE := 4.0
const TIMEOUT := 120.0

var _game: Node
var _barracks: Barracks
var _armoury: Armoury
var _forge: Forge
var _spear := Gear.item_of(Gear.Kind.WEAPON, Equipment.Weapon.SPEAR)
var _gambeson := Gear.item_of(Gear.Kind.ARMOR, Equipment.Armor.GAMBESON)
var _rally := Vector2(1300, 400)
var _time := 0.0
var _mark := 0.0
var _phase := 0
var _failures: PackedStringArray = []
var _started := false


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	DebugSettings.reset()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	var network := root.get_node("Network")
	if network.host(17792) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	DebugSettings.free_buildings = true  # Not about costs (see test_debug_menu).


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return not _failures.is_empty() and _finish()
	_time += delta
	match _phase:
		0:
			_armoury = _build(ARMOURY_ID, Vector2i(60, 60)) as Armoury
			_forge = _build(FORGE_ID, Vector2i(100, 60)) as Forge
			_barracks = _game.place_building(1, BARRACKS_ID, Vector2i(80, 40)) as Barracks
			if _armoury == null or _barracks == null or _forge == null:
				_check(false, "buildings should be placed")
				return _finish()
			var stock := Gear.empty()
			stock[_spear] = 3
			stock[_gambeson] = 5
			_armoury.store_gear(stock)
			# 1. Loadouts.
			_game.request_loadout(_barracks.name, Equipment.Weapon.SPEAR, Equipment.Armor.NONE, Equipment.Shield.ROUND)
			_check(not _barracks.has_loadout(), "spear + shield refused")
			_game.request_loadout(_barracks.name, Equipment.Weapon.SPEAR, Equipment.Armor.GAMBESON, Equipment.Shield.NONE)
			_check(_barracks.wanted() == [Equipment.Weapon.SPEAR, Equipment.Armor.GAMBESON, Equipment.Shield.NONE],
					"spear + gambeson kept")
			_game.request_rally(_barracks.name, _rally)
			_check(_barracks.rally_point == _rally, "rally point set")
			while _barracks.needs_work():
				_barracks.work_block(_barracks.next_block_to_work(_barracks.centre()), 1000)
			_next()
		1:  # 2. They fetch what is there.
			var troops := _troops()
			if troops.size() == 5 and _armoury.gear[_spear] == 0 and _armoury.gear[_gambeson] == 0 \
					and _count(Equipment.Armor.GAMBESON, true) == 5:
				_check(_count(Equipment.Weapon.SPEAR, false) == 3, "3 troops got a spear, got %d" % _count(Equipment.Weapon.SPEAR, false))
				_next()
		2:  # ... and walk on to the rally point.
			var near := 0
			for unit in _troops():
				if unit.position.distance_to(_rally) < 60.0:
					near += 1
			if near == 5:
				var more := Gear.empty()
				more[_spear] = 2
				_armoury.store_gear(more)
				_next()
		3:  # 3. The two without a spear go back for one.
			if _count(Equipment.Weapon.SPEAR, false) == 5:
				_check(_armoury.gear_total() == 0, "armoury emptied")
				_next()
		4:  # 4. Auto makes what the loadout lacks.
			_forge.store(ResourceNode.Type.WOOD, 50)
			_forge.store(ResourceNode.Type.FOOD, 50)
			_forge.store(ResourceNode.Type.METAL, 50)
			_game.request_loadout(_barracks.name, Equipment.Weapon.AXE, Equipment.Armor.GAMBESON, Equipment.Shield.NONE)
			var pick := _forge._auto_pick()
			_check(pick == Gear.item_of(Gear.Kind.WEAPON, Equipment.Weapon.AXE),
					"auto makes axes for the loadout, picked %s" % (Gear.name_of(pick) if pick != Gear.NONE else "nothing"))
			return _finish()
	if _time > TIMEOUT:
		_check(false, "timed out in phase %d (troops %d, spears %d, gambesons %d)" % [_phase, _troops().size(),
				_count(Equipment.Weapon.SPEAR, false), _count(Equipment.Armor.GAMBESON, true)])
		return _finish()
	return false


## Barracks troops alive.
func _troops() -> Array:
	var list := []
	for unit in _game.units.get_children():
		if unit.has_meta("home") and unit.get_meta("home") == _barracks and not unit.is_queued_for_deletion():
			list.append(unit)
	return list


## Barracks troops carrying `value` (a weapon, or with `armour` an armour).
func _count(value: int, armour: bool) -> int:
	var count := 0
	for unit in _troops():
		if (unit.armor if armour else unit.weapon) == value:
			count += 1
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
		print("test_loadouts: PASS")
	else:
		print("test_loadouts: FAIL: " + "; ".join(_failures))
	Engine.time_scale = 1.0
	DebugSettings.reset()
	quit(0 if _failures.is_empty() else 1)
	return true
