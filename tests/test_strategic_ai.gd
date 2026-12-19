extends SceneTree
## Headless strategic AI test: a real match, host vs AI, on the plain map.
## Run: godot --headless --path . -s tests/test_strategic_ai.gd
## Exits with code 0 if every check passes, 1 otherwise.
##  1. Economy: the AI pays for its buildings and works down its build
##     plan (camps, storage, house, barracks, forge, armoury, church), buys
##     a second cart once it has a forge, gives its barracks a loadout and
##     researches in its church.
##  2. King: an enemy troop walks up to the AI king: he steps away and the
##     AI troops attack it.
##  3. Attack: once allowed, the AI army marches on the host's king.
## Timed in physics frames (headless process frames run faster).

const PORT := 17793
const TIME_SCALE := 4.0
const FPS := 60
## Game seconds allowed per phase.
const ECONOMY_TIME := 360.0
const KING_TIME := 30.0
const ATTACK_TIME := 90.0
## An AI troop this close to the host king counts as having reached him.
const CONTACT := 260.0

var _game: Node
var _ai: StrategicAI
var _phase := 0
var _phase_start := 0
var _started := false
var _paid := false
var _intruder: Unit
var _king_start := Vector2.ZERO
var _stock_start := PackedInt32Array()
var _moved := false
var _defended := false
## Where the host king stands; he stays there until the attack phase.
var _host_king_home := Vector2.ZERO
var _failures: PackedStringArray = []


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_setup()
		return false
	var seconds := float(Engine.get_physics_frames() - _phase_start) / FPS * TIME_SCALE  # Game seconds.
	if _phase < 2:
		_hold_host_king()
	match _phase:
		0:
			_paid = _paid or _game.stock_of(_ai.peer_id) != _stock_start
			if _has_all() or seconds > ECONOMY_TIME:
				_check_economy()
				_start_king_phase()
		1:
			var king := _king(_ai.peer_id)
			_moved = _moved or (king != null and king.position.distance_to(_king_start) > 40.0)
			_defended = _defended or _ai_troop_on(_intruder) or not is_instance_valid(_intruder)
			if (_moved and _defended) or seconds > KING_TIME:
				_check(_moved, "the AI king should step away from the intruder")
				_check(_defended, "AI troops should go for the intruder by their king")
				if is_instance_valid(_intruder):
					_intruder.queue_free()
				_ai.attack_after = 0.0
				_ai.attack_size = 1
				_next()
		2:
			var target := _king(1)
			if target and _ai_troop_near(target.position) or seconds > ATTACK_TIME:
				_check(_ai.is_aggressive(), "the AI should be attacking")
				_check(target != null and _ai_troop_near(target.position), "the AI army should march on the host king")
				return _finish()
	return false


func _setup() -> void:
	Engine.time_scale = TIME_SCALE
	DebugSettings.reset()
	DebugSettings.timer_scale = 0.1
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_game = main.get_node("Game")
	_game.king_look_path = "user://test_strategic_ai_no_king_look.json"
	if root.get_node("Network").host(PORT) != OK:
		_check(false, "could not host")
	main.get_node("Lobby").hide()
	_game.start_server()
	_game.add_ai_player()
	_ai = _game.get_node("AI")
	_ai.attack_after = INF  # No attack until phase 3.
	# Plenty of goods, so this checks the plan and not gathering speed.
	for type in ResourceNode.TYPE_NAMES.size():
		_game.add_stock(_ai.peer_id, type, 3000)
	_stock_start = _game.stock_of(_ai.peer_id)
	_host_king_home = _king(1).position
	# The host is only a king to aim at: no army to fight back, no workers.
	for unit: Unit in _game.units.get_children():
		if unit.owner_peer == 1 and not unit is King:
			unit.free()
	_phase_start = Engine.get_physics_frames()


func _has_all() -> bool:
	var have := _types()
	for name in ["Storage", "House", "Barracks", "Forge", "Armoury", "Church"]:
		if not have.has(name):
			return false
	var storage := _own(Storage) as Storage
	var barracks := _own(Barracks) as Barracks
	return storage and storage.count_carts() >= StrategicAI.CARTS \
		and barracks and barracks.has_loadout() and _researching()


func _check_economy() -> void:
	var have := _types()
	for name in ["Lumber camp", "Food gatherer", "Quarry", "Mine", "Storage", "House", "Barracks", "Forge", "Armoury", "Church"]:
		_check(have.has(name), "the AI should build a %s (has %s)" % [name, have.keys()])
	_check(have.get("Storage", 0) == 1, "only one storage in the plan's first steps")
	var storage := _own(Storage) as Storage
	_check(storage != null and storage.count_carts() >= StrategicAI.CARTS, "the AI should buy a second cart")
	var barracks := _own(Barracks) as Barracks
	_check(barracks != null and barracks.has_loadout(), "the AI barracks should have a loadout")
	_check(_researching(), "the AI church should research")
	_check(_paid, "the AI should pay for what it builds")


func _start_king_phase() -> void:
	var king := _king(_ai.peer_id)
	if king == null:
		_check(false, "the AI king is missing")
		return
	_king_start = king.position
	# An enemy troop right by the AI king (it stands still: no orders).
	var troop: Unit = load("res://scenes/units/unit.tscn").instantiate()
	troop.equip(Equipment.Weapon.SPEAR, Equipment.Armor.NONE, Equipment.Shield.NONE)
	troop.owner_peer = 1
	troop.team = 0
	troop.hp = troop.max_hp()
	troop.position = king.position + Vector2(StrategicAI.KING_DANGER * 0.5, 0.0)
	_game.units.add_child(troop, true)
	troop.process_mode = Node.PROCESS_MODE_DISABLED  # A target dummy.
	_intruder = troop
	_next()


## The host king would chase AI workers that pass by (their first camps
## are near the host on the plain map) all the way into the AI base and die
## there, ending the match. Until the attack phase he holds his ground.
func _hold_host_king() -> void:
	var king := _king(1)
	if king and king.is_attacking():
		king.command_move(_host_king_home)


func _next() -> void:
	_phase += 1
	_phase_start = Engine.get_physics_frames()


func _types() -> Dictionary:
	var out := {}
	for building: Building in _game.buildings.get_children():
		if building.owner_peer == _ai.peer_id and building.type_id >= 0:
			var name: String = BuildingTypes.LIST[building.type_id]["name"]
			out[name] = out.get(name, 0) + 1
	return out


func _own(type: Variant) -> Building:
	for building: Building in _game.buildings.get_children():
		if building.owner_peer == _ai.peer_id and is_instance_of(building, type) and building.is_complete:
			return building
	return null


func _researching() -> bool:
	for building: Building in _game.buildings.get_children():
		if building is Church and building.owner_peer == _ai.peer_id \
				and ((building as Church).researching != Research.NONE or _game.gear_tier(_ai.peer_id, 0) > Gear.BASE_TIER):
			return true
	return false


func _king(peer: int) -> King:
	for unit in _game.units.get_children():
		if unit is King and unit.owner_peer == peer and not unit.is_queued_for_deletion():
			return unit
	return null


func _ai_troop_on(target: Unit) -> bool:
	for unit: Unit in _game.units.get_children():
		if unit.owner_peer == _ai.peer_id and not unit is Worker and not unit is King \
				and is_instance_valid(target) and unit.current_target() == target:
			return true
	return false


func _ai_troop_near(point: Vector2) -> bool:
	for unit: Unit in _game.units.get_children():
		if unit.owner_peer == _ai.peer_id and unit.can_equip() and not unit is King \
				and unit.position.distance_to(point) < CONTACT:
			return true
	return false


func _check(ok: bool, message: String) -> void:
	if not ok and message not in _failures:
		_failures.append(message)
		printerr("test_strategic_ai: FAIL: " + message)


func _finish() -> bool:
	Engine.time_scale = 1.0
	if _failures.is_empty():
		print("test_strategic_ai: PASS")
		quit(0)
	else:
		quit(1)
	return true
