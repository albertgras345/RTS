extends SceneTree
## Fauna test: hosts a match (no clients) and checks wild animals.
## Run: godot --headless --path . -s tests/test_fauna.gd
##  1. Fauna.plan: generated maps get deer, boars and wolves on open ground
##     (no resource within Fauna.CLEARANCE) away from the bases, in tight
##     herds, point-symmetric; the OPEN test map gets none.
##  2. Animals belong to nobody: troops don't attack deer on their own but
##     can be ordered to; troops do fight wolves on sight.
##  3. A deer runs from a troop that comes close.
##  4. A boar charges whoever hits it.
##  5. Wolves attack a troop in their territory, the whole pack.
##  6. A dead deer and a dead wolf each leave a carcass (food).
##  7. A chased deer tires and stops after Animal.FLEE_BOUT.
##  8. A wolf that can't reach its prey gives up after Animal.CHASE_TIME.

const PORT := 17796
## Frames each behaviour gets (60 per second).
const STEP_FRAMES := 90

var _game: Node
var _main: Node
var _failures: PackedStringArray = []
var _frame := 0
var _stage := 0
var _stage_start := 0
var _deer: Animal
var _boar: Animal
var _wolves: Array[Animal] = []
var _troop: Unit
var _troop2: Unit
var _hunter: Unit
var _deer_start_distance := 0.0


func _setup() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	_game = _main.get_node("Game")
	var network := root.get_node("Network")
	if network.host(PORT) != OK:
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
	var elapsed := _frame - _stage_start
	match _stage:
		0:
			_check_plan()
			_check_open_map()
			_start_behaviour()
			_next_stage()
		1:
			if elapsed < STEP_FRAMES:
				return false
			_check_behaviour()
			_start_pack()
			_next_stage()
		2:
			if elapsed < STEP_FRAMES * 2:
				return false
			_check_pack()
			_start_carcass()
			_next_stage()
		3:
			if elapsed < 5:
				return false
			_check_carcass()
			_start_chase()
			_next_stage()
		4:
			_keep_chasing()
			if Engine.get_physics_frames() - _chase_start < int((Animal.CHASE_TIME + 0.5) * Engine.physics_ticks_per_second):
				return false
			_check_chase()
			return _finish()
	return false


func _next_stage() -> void:
	_stage += 1
	_stage_start = _frame


# 1. Placement.
func _check_plan() -> void:
	for map_id in GameMap.NAMES.size():
		var map := GameMap.generate(map_id, 4242)
		var plan := Fauna.plan(map, 4242)
		_check(plan == Fauna.plan(map, 4242), "plan is the same for the same seed")
		var per_species := [0, 0, 0]
		var cells: Dictionary[Vector2i, int] = {}
		var resource_cells: Dictionary[Vector2i, bool] = {}
		for entry: Array in map.resources:
			resource_cells[entry[1]] = true
		for entry: Array in plan:
			var cell: Vector2i = entry[1]
			var centre: Vector2i = entry[3]
			var clear := true
			for dx in range(-Fauna.CLEARANCE, Fauna.CLEARANCE + 1):
				for dy in range(-Fauna.CLEARANCE, Fauna.CLEARANCE + 1):
					if resource_cells.has(cell + Vector2i(dx, dy)):
						clear = false
			_check(clear, "%s: animal on open ground, not in a forest or bush" % GameMap.NAMES[map_id])
			var spread := (cell - centre).abs()
			_check(maxi(spread.x, spread.y) <= 2, "%s: herd is tight" % GameMap.NAMES[map_id])
			per_species[entry[0]] += 1
			cells[cell] = entry[0]
			_check(map.in_map(cell) and not map.is_blocked(cell), "%s: animal on a free cell" % GameMap.NAMES[map_id])
			_check(Fauna._base_distance(map, cell) >= Fauna.BASE_DISTANCE - 2,
					"%s: animal away from bases" % GameMap.NAMES[map_id])
		for species in 3:
			_check(per_species[species] > 0, "%s: has %s" % [GameMap.NAMES[map_id], Animal.NAMES[species]])
		for cell: Vector2i in cells:
			_check(cells.get(map.mirror(cell), -1) == cells[cell], "%s: fauna is point-symmetric" % GameMap.NAMES[map_id])


func _check_open_map() -> void:
	_check(_game.get_tree().get_nodes_in_group("animals").is_empty(), "the OPEN test map has no animals")


# 2-4. Ownerless animals, deer flee, boar charges.
func _start_behaviour() -> void:
	var base := Vector2(1900, 1300)  # Open grass far from the OPEN map's bases.
	_troop = _spawn_troop(base)
	_deer = _game.spawn_animal(Animal.Species.DEER, base + Vector2(60, 0), 1)
	_deer_start_distance = _troop.position.distance_to(_deer.position)
	_check(_deer.owner_peer == Animal.NEUTRAL and not _deer.is_mine(), "an animal belongs to nobody")
	_check(_troop.is_enemy_of(_deer), "a troop may attack an animal")
	UnitGrid.invalidate()  # Units spawned this frame aren't in the grid yet.
	_check(TacticalAI.choose_target(_troop, 500.0) == null, "troops don't pick a fight with deer")

	_boar = _game.spawn_animal(Animal.Species.BOAR, base + Vector2(0, 200), 2)
	_hunter = _spawn_troop(base + Vector2(-60, 200))
	_hunter.equip(Equipment.Weapon.BOW, Equipment.Armor.MAIL, Equipment.Shield.NONE)
	_game.request_attack(PackedStringArray([_hunter.name]), _boar.name)
	_check(_hunter.current_target() == _boar, "a troop can be ordered to hunt")


func _check_behaviour() -> void:
	_check(is_instance_valid(_deer) and _troop.position.distance_to(_deer.position) > _deer_start_distance + 40.0,
			"the deer ran away from the troop")
	_check(_troop.current_target() == null, "the troop left the deer alone")
	if is_instance_valid(_boar):
		_check(_boar.current_target() == _hunter, "the boar charges its hunter")
		_check(_boar.hp < _boar.max_hp(), "the hunter hit the boar")
	else:
		_check(false, "boar shouldn't die so fast")
	for unit: Unit in [_deer, _boar, _troop, _hunter]:
		if is_instance_valid(unit):
			unit.queue_free()


# 5. Wolves.
func _start_pack() -> void:
	var den := Vector2(1900, 1900)
	for i in 3:
		_wolves.append(_game.spawn_animal(Animal.Species.WOLF, den + Vector2(i * 20, 0), 7))
	_troop2 = _spawn_troop(den + Vector2(120, 0))
	UnitGrid.invalidate()  # Units spawned this frame aren't in the grid yet.
	_check(TacticalAI.choose_target(_troop2, 500.0) is Animal, "troops fight wolves on sight")


func _check_pack() -> void:
	var biting := 0
	for wolf in _wolves:
		if is_instance_valid(wolf) and wolf.current_target() == _troop2:
			biting += 1
	_check(not is_instance_valid(_troop2) or _troop2.hp < _troop2.max_hp(), "wolves bit the troop")
	_check(biting >= 2 or not is_instance_valid(_troop2), "the pack attacks together")
	for wolf in _wolves:
		if is_instance_valid(wolf):
			wolf.queue_free()
	if is_instance_valid(_troop2):
		_troop2.queue_free()


# 6. Carcasses.
var _deer_spot := Vector2.ZERO
var _resources_before := 0


func _start_carcass() -> void:
	_resources_before = _game.get_node("Resources").get_child_count()
	_deer_spot = Vector2(1100, 1700)
	var deer := _game.spawn_animal(Animal.Species.DEER, _deer_spot, 9) as Animal
	deer.take_damage(500, null)
	var wolf := _game.spawn_animal(Animal.Species.WOLF, Vector2(1200, 1700), 9) as Animal
	wolf.take_damage(500, null)


func _check_carcass() -> void:
	var carcasses: Array[Carcass] = []
	for node in _game.get_node("Resources").get_children():
		if node is Carcass:
			carcasses.append(node)
	_check(carcasses.size() == 2, "the deer and the wolf each leave a carcass (got %d)" % carcasses.size())
	var deer: Carcass = null
	for carcass in carcasses:
		if carcass.species == Animal.Species.DEER:
			deer = carcass
	if deer == null:
		_check(false, "the deer leaves a carcass")
		return
	_check(deer.type == ResourceNode.Type.FOOD and deer.amount == Animal.FOOD[Animal.Species.DEER],
			"the carcass holds the deer's food")
	_check(deer.position.distance_to(_deer_spot) < 1.0, "the carcass lies where the deer fell")


# 7-8. Deer tire, wolves give up. The troop is put next to each animal every
# frame, so it is always close but out of reach.
var _tired_deer: Animal
var _chaser: Animal
var _deer_troop: Unit
var _wolf_troop: Unit
var _deer_was_tired := false
var _chase_start := 0


func _start_chase() -> void:
	_chase_start = Engine.get_physics_frames()
	_tired_deer = _game.spawn_animal(Animal.Species.DEER, Vector2(1900, 1300), 11)
	_deer_troop = _spawn_troop(Vector2(1840, 1300))
	_chaser = _game.spawn_animal(Animal.Species.WOLF, Vector2(1900, 1900), 12)
	_wolf_troop = _spawn_troop(Vector2(1990, 1900))


func _keep_chasing() -> void:
	if is_instance_valid(_tired_deer) and is_instance_valid(_deer_troop):
		_deer_troop.position = _tired_deer.position + Vector2(-60, 0)
		_deer_was_tired = _deer_was_tired or _tired_deer.is_tired()
	if is_instance_valid(_chaser) and is_instance_valid(_wolf_troop):
		_chaser.home = _chaser.position  # Only the chase timer can stop it, not the leash.
		_wolf_troop.position = _chaser.position + Vector2(90, 0)
		_wolf_troop.command_move(_wolf_troop.position)  # Don't fight back.


func _check_chase() -> void:
	_check(_deer_was_tired, "a chased deer tires and stops running")
	_check(is_instance_valid(_chaser) and _chaser.is_giving_up() and _chaser.current_target() == null,
			"a wolf gives up a chase it can't win")


func _spawn_troop(pos: Vector2) -> Unit:
	return _game.spawn_for(1, _game.UNIT_SCENE, pos, [Equipment.Weapon.SWORD, Equipment.Armor.MAIL, Equipment.Shield.ROUND])


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_fauna: PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("test_fauna: FAIL: ", f)
		quit(1)
	return true
