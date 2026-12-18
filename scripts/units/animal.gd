class_name Animal
extends Unit
## Wild animal: belongs to nobody (owner NEUTRAL), lives round a home spot
## and is driven by the server like any other unit. Three species, three
## temperaments:
##   deer: shy, grazes in herds and runs from anyone who comes close or hits it,
##         but only for FLEE_BOUT seconds at a time: then it stops, tired.
##   boar: grazes alone or in pairs and charges whoever hurts it.
##   wolf: hunts in packs and attacks people who enter its territory; the
##         pack fights together and a badly hurt wolf runs off.
## Boars and wolves give up a chase they can't win (CHASE_TIME, LEASH).
## Every animal leaves a carcass (food, see Carcass; a wolf's also gives
## metal in a Tannery) when killed. Players hunt by attacking them like
## any enemy unit; troops only pick a fight with them on their own when
## they are hostile (is_hostile).
## Sprites: assets/sprites/units/<species>.png (cut from source/fauna.png).

enum Species { DEER, BOAR, WOLF }
enum Temper { SHY, DEFENSIVE, PREDATOR }

## owner_peer of every animal: real peer ids are positive, the AI is -1.
const NEUTRAL := 0

## Per species. Damage is [cutting, piercing, blunt].
const NAMES: Array[String] = ["Deer", "Boar", "Wolf"]
const TEMPER: Array[int] = [Temper.SHY, Temper.DEFENSIVE, Temper.PREDATOR]
const HP: Array[int] = [35, 70, 50]
const WALK_SPEED: Array[float] = [60.0, 55.0, 70.0]
const RUN_SPEED: Array[float] = [185.0, 150.0, 165.0]
const BITE: Array = [[0.0, 0.0, 0.0], [0.0, 10.0, 0.0], [9.0, 0.0, 0.0]]
const REACH: Array[float] = [0.0, 30.0, 30.0]
const ATTACK_EVERY: Array[float] = [1.0, 1.2, 1.0]
const SIZE: Array[float] = [13.0, 12.0, 11.0]
## Food left in the carcass (0 = none). A wolf carcass is worth more in a
## Tannery (food and metal) than butchered by hand.
const FOOD: Array[int] = [100, 150, 60]

## Grazing: a new spot within WANDER_RADIUS of home every few seconds. A
## herd shares one home, so it stays together.
const WANDER_RADIUS := 60.0
const WANDER_PAUSE := Vector2(3.0, 8.0)
## Deer run from people closer than this, and on any hit, for FLEE_TIME.
const FLEE_DISTANCE := 130.0
const FLEE_TIME := 3.0
const FLEE_STEP := 60.0
## A deer runs for at most FLEE_BOUT seconds in one go, then stands still to
## catch its breath for TIRED_TIME, whoever is near: a chance for hunters.
const FLEE_BOUT := 4.0
const TIRED_TIME := 5.0
## Wolves attack people this close to them, while they are within
## TERRITORY of home; anyone fighting them further away than LEASH from
## home (boars too) is let go and the animal walks back.
const WOLF_AGGRO := 150.0
const TERRITORY := 260.0
const LEASH := 300.0
## Boars and wolves chasing someone they can't reach for CHASE_TIME seconds
## give up, walk home and leave people alone for GIVE_UP_TIME (they still
## bite anyone right next to them).
const CHASE_TIME := 6.0
const GIVE_UP_TIME := 10.0
## A wolf below this share of its hp gives up and runs.
const WOLF_FLEE_HP := 0.3
## Pack mates within this distance join a wolf's fight.
const PACK_CALL := 220.0

@export var species: Species = Species.DEER:
	set(value):
		species = value
		queue_redraw()

## Server only: where the animal lives (its herd's or pack's centre).
var home := Vector2.ZERO
## Server only: animals with the same herd id graze and fight together.
var herd := 0

# Server-only state.
var _running := false
var _flee_from := Vector2.INF
var _flee_timer := 0.0
var _wander_timer := 0.0
var _wander_goal := Vector2.INF
var _going_home := false
var _run_time := 0.0
var _tired_timer := 0.0
var _chase_time := 0.0
var _give_up_timer := 0.0


func _init() -> void:
	owner_peer = NEUTRAL
	team = 0


func _ready() -> void:
	super()
	add_to_group("animals")


## Server only: a new animal of `species` at `pos`, living there.
static func create(scene: PackedScene, kind: Species, pos: Vector2, herd_id: int) -> Animal:
	var animal: Animal = scene.instantiate()
	animal.species = kind
	animal.hp = HP[kind]
	animal.position = pos
	animal.home = pos
	animal.herd = herd_id
	return animal


func temper() -> Temper:
	return TEMPER[species] as Temper


func display_name() -> String:
	return NAMES[species]


## Whether troops nearby should go for it on their own: wolves always,
## anything that is attacking someone right now.
func is_hostile() -> bool:
	return temper() == Temper.PREDATOR or current_target() != null


## Server only: a deer that ran out of breath and stands still.
func is_tired() -> bool:
	return _tired_timer > 0.0


## Server only: a boar or wolf that gave up a chase and leaves people alone.
func is_giving_up() -> bool:
	return _give_up_timer > 0.0


## Food its carcass holds.
func food() -> int:
	return FOOD[species]


# --- Stats (Unit overrides) ---

func max_hp() -> int:
	return HP[species]


func damage() -> int:
	var best := 0.0
	for amount: float in BITE[species]:
		best = maxf(best, amount)
	return int(best)


func damage_by_type() -> Array:
	return BITE[species].duplicate()


func speed() -> float:
	return RUN_SPEED[species] if _running else WALK_SPEED[species]


func attack_range() -> float:
	return REACH[species]


func attack_cooldown() -> float:
	return ATTACK_EVERY[species]


func aggro_range() -> float:
	return WOLF_AGGRO if temper() == Temper.PREDATOR else 0.0


func radius() -> float:
	return SIZE[species]


func can_equip() -> bool:
	return false


## Animals choose their own fights in _server_tick.
func auto_aggro() -> bool:
	return false


## Boars and wolves bite back; deer run.
func retaliates() -> bool:
	return temper() != Temper.SHY


func is_mine() -> bool:
	return false


func is_enemy_of(other: Unit) -> bool:
	return not other is Animal


# --- Behaviour (server) ---

func _receive(by_type: Array, attacker: Unit) -> void:
	if is_instance_valid(attacker):
		_flee_from = attacker.position
		_flee_timer = FLEE_TIME
	super(by_type, attacker)
	if hp > 0 and temper() == Temper.PREDATOR and is_instance_valid(attacker):
		_call_pack(attacker)


func _server_tick(delta: float) -> bool:
	_wander_timer = maxf(_wander_timer - delta, 0.0)
	_flee_timer = maxf(_flee_timer - delta, 0.0)
	_give_up_timer = maxf(_give_up_timer - delta, 0.0)
	_running = false
	if _moving:  # Told to move (e.g. out of a new building's footprint).
		_running = true
		return false
	match temper():
		Temper.SHY:
			return _shy_tick(delta)
		Temper.DEFENSIVE:
			return _fight_tick(delta)
		_:
			return _predator_tick(delta)


func _shy_tick(delta: float) -> bool:
	if _tired_timer > 0.0:
		_tired_timer = maxf(_tired_timer - delta, 0.0)
		_flee_timer = 0.0
		return true  # Stands still, catching its breath.
	var threat := _nearest_person(FLEE_DISTANCE)
	if threat:
		_flee_from = threat.position
		_flee_timer = maxf(_flee_timer, 0.5)
	if _flee_timer > 0.0 and _flee_from != Vector2.INF:
		_run_time += delta
		if _run_time >= FLEE_BOUT:
			_tire()
			return true
		_run_from(_flee_from, delta)
		return true
	_run_time = maxf(_run_time - delta, 0.0)  # Gets its breath back.
	_graze(delta)
	return true


## Out of breath: stop where it is. Once rested it walks back to its herd.
func _tire() -> void:
	_tired_timer = TIRED_TIME
	_run_time = 0.0
	_flee_timer = 0.0
	_flee_from = Vector2.INF
	_wander_goal = Vector2.INF
	_path = PackedVector2Array()


## Boars: fight back (Unit._receive set the target) until they give up.
func _fight_tick(delta: float) -> bool:
	if _keep_chasing(delta):
		_running = true
		return false
	_graze(delta)
	return true


func _predator_tick(delta: float) -> bool:
	if float(hp) / max_hp() < WOLF_FLEE_HP and _flee_from != Vector2.INF:
		_attack_target = null
		var threat := _nearest_person(FLEE_DISTANCE)
		_run_from(threat.position if threat else _flee_from, delta)
		return true
	if current_target() == null and _give_up_timer == 0.0 and position.distance_to(home) <= TERRITORY:
		var prey := _nearest_person(WOLF_AGGRO)
		if prey and prey.position.distance_to(home) <= TERRITORY:
			_attack_target = prey
			_call_pack(prey)
	if _keep_chasing(delta):
		_running = true
		return false
	_graze(delta)
	return true


## Whether to go on fighting the current target. A boar or wolf that has
## chased someone out of reach for CHASE_TIME, or been led past LEASH,
## gives up (see _give_up); while giving up it only bites back at whoever
## is right next to it.
func _keep_chasing(delta: float) -> bool:
	var target := current_target()
	if target == null:
		_attack_target = null
		_chase_time = 0.0
		return false
	var in_reach := position.distance_to(target.position) <= attack_range() * 1.5
	if _give_up_timer > 0.0:
		if in_reach:
			return true
		_attack_target = null
		return false
	if in_reach:
		_chase_time = 0.0
	else:
		_chase_time += delta
	if _chase_time >= CHASE_TIME or not _within_leash(target):
		_give_up()
		return false
	return true


## Let the target go and walk home.
func _give_up() -> void:
	_attack_target = null
	_chase_time = 0.0
	_give_up_timer = GIVE_UP_TIME
	_going_home = true


## Pack mates that aren't fighting yet join in against `prey`.
func _call_pack(prey: Unit) -> void:
	for other in get_tree().get_nodes_in_group("animals"):
		var mate := other as Animal
		if mate == self or mate.herd != herd or mate.species != species or mate.is_queued_for_deletion() \
				or mate.is_giving_up():
			continue
		if mate.current_target() == null and mate.position.distance_to(position) <= PACK_CALL:
			mate._attack_target = prey


func _within_leash(target: Unit) -> bool:
	return target.position.distance_to(home) <= LEASH and position.distance_to(home) <= LEASH


## Nearest living person (any player's unit) within `max_dist`, or null.
func _nearest_person(max_dist: float) -> Unit:
	var best: Unit = null
	var best_dist := max_dist
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit is Animal or unit.is_queued_for_deletion():
			continue
		var dist := position.distance_to(unit.position)
		if dist <= best_dist:
			best = unit
			best_dist = dist
	return best


func _run_from(point: Vector2, delta: float) -> void:
	_running = true
	_wander_goal = Vector2.INF
	var away := position - point
	if away.length() < 0.01:
		away = Vector2.RIGHT.rotated(rng.randf() * TAU)
	var goal := position + away.normalized() * FLEE_STEP
	var nav := _nav()
	if nav and not nav.is_walkable(NavGrid.cell_of(goal), owner_peer):
		# Cornered against water or a wall: slide along it instead.
		var side := away.orthogonal().normalized() * FLEE_STEP
		goal = position + side if nav.is_walkable(NavGrid.cell_of(position + side), owner_peer) else position - side
	_walk_to(goal, ARRIVE_DISTANCE, delta)


## Wander slowly round home, pausing now and then. Back home first if
## a chase or a flight took it far away.
func _graze(delta: float) -> void:
	if position.distance_to(home) > WANDER_RADIUS * 1.5:
		_going_home = true
	if _going_home:
		_running = position.distance_to(home) > LEASH
		if _walk_to(home, WANDER_RADIUS * 0.5, delta):
			_going_home = false
		return
	if _wander_goal != Vector2.INF:
		if _walk_to(_wander_goal, ARRIVE_DISTANCE, delta):
			_wander_goal = Vector2.INF
			_wander_timer = rng.randf_range(WANDER_PAUSE.x, WANDER_PAUSE.y)
	elif _wander_timer == 0.0:
		var goal := home + Vector2.RIGHT.rotated(rng.randf() * TAU) * rng.randf() * WANDER_RADIUS
		var nav := _nav()
		if nav == null or nav.is_walkable(NavGrid.cell_of(goal), owner_peer):
			_wander_goal = goal  # Else try another spot next frame.


# --- Drawing (every peer) ---

## The sprite (seen from above, head up) turned to where the animal faces.
func sprite() -> String:
	return "units/" + NAMES[species].to_lower()


func _draw() -> void:
	Sprites.draw_centred(self, sprite(), Vector2.ZERO, facing + Sprites.FACING_OFFSET)
	if hp < max_hp():
		_draw_health_bar()
	if _flash_time > 0.0:
		_draw_attack(to_local(_flash_to), 1.0 - _flash_time / attack_visual_time())
