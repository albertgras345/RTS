extends SceneTree
## Headless tactical AI test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_tactical_ai.gd
## Exits with code 0 if every check passes, 1 otherwise. Four scenarios, far
## apart so they can't see each other:
## A: a lone troop picks the badly wounded enemy over a slightly closer healthy one.
## B: ordered to attack the healthy one, it sticks to that order.
## C: a bowman backs away from a swordsman while reloading, and comes out
##    ahead (less of its hp lost when the test ends).
## D: four swordsmen ordered onto one enemy spread round it instead of piling up.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield
const MAX_TIME := 12.0
## Inside the default map (NavGrid.map_size, 3072 x 1728 px): units can't
## leave it. C gets a row of its own: the bowman backs away towards -x.
const ORIGIN_A := Vector2(600, 400)
const ORIGIN_B := Vector2(2400, 400)
const ORIGIN_C := Vector2(2900, 1300)
const ORIGIN_D := Vector2(1500, 400)
## How long the swordsmen in D get to form up round their target.
const SURROUND_TIME := 4.0
## Minimum spread (degrees) of the four attackers round the target in D.
const MIN_SPREAD := 150.0

var _world: Node2D
var _time := 0.0
var _failures: PackedStringArray = []

var _a_healthy: Unit
var _a_wounded: Unit
var _a_first_hit := ""

var _b_healthy: Unit
var _b_wounded: Unit
var _b_first_hit := ""

var _c_bowman: Unit
var _c_swordsman: Unit
var _c_start := Vector2.ZERO
var _c_max_retreat := 0.0

var _d_target: Unit
var _d_attackers: Array[Unit] = []
var _d_spread := -1.0


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)

	# A and B: enemies are unarmed and have no armour so they don't matter as
	# fighters; only who gets hit first is checked.
	_spawn(1, ORIGIN_A, W.SWORD, A.HARDENED_LEATHER, S.ROUND)
	_a_healthy = _spawn(2, ORIGIN_A + Vector2(60, 0), W.NONE, A.NONE, S.NONE)
	_a_wounded = _spawn(2, ORIGIN_A + Vector2(0, 90), W.NONE, A.NONE, S.NONE)
	_a_wounded.hp = 10

	var b_unit := _spawn(1, ORIGIN_B, W.SWORD, A.HARDENED_LEATHER, S.ROUND)
	_b_healthy = _spawn(2, ORIGIN_B + Vector2(60, 0), W.NONE, A.NONE, S.NONE)
	_b_wounded = _spawn(2, ORIGIN_B + Vector2(0, 90), W.NONE, A.NONE, S.NONE)
	_b_wounded.hp = 10
	b_unit.command_attack(_b_healthy)

	_c_bowman = _spawn(1, ORIGIN_C, W.BOW, A.HARDENED_LEATHER, S.NONE)
	_c_start = _c_bowman.position
	_c_swordsman = _spawn(2, ORIGIN_C + Vector2(110, 0), W.SWORD, A.HARDENED_LEATHER, S.NONE)

	_d_target = _spawn(2, ORIGIN_D + Vector2(200, 0), W.NONE, A.MAIL, S.ROUND)
	_d_target.hp = 1000000  # Must outlive the test.
	for i in 4:
		_d_attackers.append(_spawn(1, ORIGIN_D + Vector2(0, -45 + i * 30), W.SWORD, A.HARDENED_LEATHER, S.ROUND))


func _spawn(peer: int, pos: Vector2, weapon: Equipment.Weapon, armor: Equipment.Armor,
		shield: Equipment.Shield) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	unit.equip(weapon, armor, shield)
	unit.owner_peer = peer
	unit.team = 0 if peer == 1 else 1
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(delta: float) -> bool:
	_time += delta
	if _time > 0.0 and _d_attackers[0].current_target() == null:
		# Orders given here, not in _initialize: _ready() resets unit state.
		for attacker in _d_attackers:
			attacker.command_attack(_d_target)
	_a_first_hit = _first_hit(_a_first_hit, _a_healthy, _a_wounded, 10)
	_b_first_hit = _first_hit(_b_first_hit, _b_healthy, _b_wounded, 10)
	if is_instance_valid(_c_bowman):
		var away := _c_start.x - _c_bowman.position.x  # The swordsman comes from +x.
		_c_max_retreat = maxf(_c_max_retreat, away)
	if _d_spread < 0.0 and _time >= SURROUND_TIME:
		_d_spread = _spread_degrees()

	var c_done := not is_instance_valid(_c_bowman) or not is_instance_valid(_c_swordsman)
	var done := not _a_first_hit.is_empty() and not _b_first_hit.is_empty() and c_done and _d_spread >= 0.0
	if not done and _time < MAX_TIME:
		return false

	_check(_a_first_hit == "wounded", "A: should go for the wounded enemy first (hit %s)" % _a_first_hit)
	_check(_b_first_hit == "healthy", "B: should keep to the ordered target (hit %s)" % _b_first_hit)
	_check(_c_max_retreat > 40.0, "C: bowman should back away (moved %.0f px back)" % _c_max_retreat)
	var bow_left := _hp_ratio(_c_bowman)
	var sword_left := _hp_ratio(_c_swordsman)
	_check(bow_left > 0.0 and bow_left > sword_left,
			"C: kiting bowman should come out ahead (bowman %.0f%% hp, swordsman %.0f%%)" \
			% [bow_left * 100.0, sword_left * 100.0])
	_check(_d_spread >= MIN_SPREAD, "D: attackers should surround the target (spread %.0f deg)" % _d_spread)
	_finish()
	return true


## Records which of two enemies was hit first (hp below where it started):
## "wounded", "healthy" or "" if neither yet. Untyped on purpose: either
## enemy may already have been freed.
func _first_hit(already: String, healthy: Variant, wounded: Variant, wounded_hp: int) -> String:
	if not already.is_empty():
		return already
	if not is_instance_valid(wounded) or wounded.hp < wounded_hp:
		return "wounded"
	if not is_instance_valid(healthy) or healthy.hp < healthy.max_hp():
		return "healthy"
	return ""


## Share of hp left, 0 if dead. Untyped: the unit may have been freed.
func _hp_ratio(unit: Variant) -> float:
	if not is_instance_valid(unit):
		return 0.0
	return float(unit.hp) / unit.max_hp()


## Angle covered by the attackers round the target, in degrees.
func _spread_degrees() -> float:
	var angles: Array[float] = []
	for attacker in _d_attackers:
		angles.append((attacker.position - _d_target.position).angle())
	angles.sort()
	# Spread = 360 minus the largest empty gap between neighbours.
	var largest_gap := TAU - (angles[-1] - angles[0])
	for i in range(1, angles.size()):
		largest_gap = maxf(largest_gap, angles[i] - angles[i - 1])
	return rad_to_deg(TAU - largest_gap)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("test_tactical_ai: PASS (%.1f s)" % _time)
	else:
		for f in _failures:
			printerr("test_tactical_ai: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
