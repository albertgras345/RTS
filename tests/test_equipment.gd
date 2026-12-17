extends SceneTree
## Headless equipment test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_equipment.gd
## Exits with code 0 if every check passes, 1 otherwise.
##
## Rules: stats follow the equipment, armour cuts damage by damage type and
## shields cut it too, stiff armour slows attacks and heavy armour walking,
## a bow can't be used with a shield, workers can't be equipped.
## A: a troop with a bow shoots an enemy worker from range without walking up.
## B: a bowman lands the first arrow on a charging swordsman before melee range.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const MAX_FRAMES := 1800
## Scenarios are placed far apart so they can't see each other.
const B_ORIGIN := Vector2(5000, 5000)
const RULES_ORIGIN := Vector2(-5000, -5000)
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield

var _world: Node2D
var _frames := 0
var _failures: PackedStringArray = []

var _bow_a: Unit
var _worker: Worker
var _bow_a_start := Vector2.ZERO
var _bow_a_max_drift := 0.0

var _bow_b: Unit
var _swordsman: Unit
var _sword_first_hit_dist := -1.0


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_check_rules()

	_bow_a = _spawn_troop(1, Vector2.ZERO, W.BOW, A.HARDENED_LEATHER, S.NONE)
	_bow_a_start = _bow_a.position
	_worker = _spawn(WORKER_SCENE.instantiate(), 2, Vector2(150, 0))

	_bow_b = _spawn_troop(1, B_ORIGIN, W.BOW, A.HARDENED_LEATHER, S.NONE)
	_swordsman = _spawn_troop(2, B_ORIGIN + Vector2(200, 0), W.SWORD, A.HARDENED_LEATHER, S.ROUND)


func _check_rules() -> void:
	var bowman := _spawn_troop(1, RULES_ORIGIN, W.BOW, A.NONE, S.NONE)
	_check(bowman.is_ranged() and bowman.attack_range() > 100.0, "a bow makes a troop ranged")
	_check(not bowman.equip(W.BOW, A.NONE, S.ROUND), "a bow and a shield can't go together")
	_check(bowman.shield == S.NONE, "a refused loadout changes nothing")

	var light := _spawn_troop(1, RULES_ORIGIN + Vector2(0, 100), W.SWORD, A.HARDENED_LEATHER, S.NONE)
	var heavy := _spawn_troop(1, RULES_ORIGIN + Vector2(0, 200), W.SWORD, A.MAIL, S.ROUND)
	_check(heavy.speed() < light.speed(), "mail and a shield slow a troop down")

	var swordsman := _spawn_troop(2, RULES_ORIGIN + Vector2(0, 300), W.SWORD, A.NONE, S.NONE)
	heavy.take_damage(swordsman.damage(), swordsman)
	_check(heavy.hp == Unit.MAX_HP - 2, "mail (7 cutting) + shield (1) take 8 off a sword hit (hp %d)" % heavy.hp)
	var naked := _spawn_troop(1, RULES_ORIGIN + Vector2(0, 400), W.NONE, A.NONE, S.NONE)
	naked.take_damage(bowman.damage(), bowman)
	_check(naked.hp == Unit.MAX_HP - 7, "an arrow does full damage without armour (hp %d)" % naked.hp)
	var shielded := _spawn_troop(1, RULES_ORIGIN + Vector2(0, 500), W.SWORD, A.NONE, S.ROUND)
	shielded.take_damage(bowman.damage(), bowman)
	_check(shielded.hp == Unit.MAX_HP - 3, "a shield stops most of an arrow (hp %d)" % shielded.hp)

	# Damage types: mail is good against cuts, poor against thrusts.
	var spearman := _spawn_troop(2, RULES_ORIGIN + Vector2(0, 700), W.SPEAR, A.NONE, S.NONE)
	var mailed := _spawn_troop(1, RULES_ORIGIN + Vector2(0, 800), W.NONE, A.MAIL, S.NONE)
	mailed.take_damage(spearman.damage(), spearman)
	_check(mailed.hp == Unit.MAX_HP - 8, "mail takes 3.5 off a spear thrust: 8.5, rounded down first (hp %d)" % mailed.hp)
	mailed.take_damage(spearman.damage(), spearman)
	_check(mailed.hp == Unit.MAX_HP - 17, "the half point carries over: two thrusts = 17 (hp %d)" % mailed.hp)
	var plated := _spawn_troop(1, RULES_ORIGIN + Vector2(0, 900), W.SWORD, A.FULL_PLATE, S.NONE)
	plated.take_damage(naked.damage(), naked)
	_check(plated.hp == Unit.MAX_HP - 1, "a hit always does at least 1 (fists on full plate, hp %d)" % plated.hp)
	plated.take_damage(swordsman.damage(), swordsman)
	_check(plated.hp == Unit.MAX_HP - 2, "full plate stops a sword cut down to 1 (hp %d)" % plated.hp)

	# Maneuverability slows attacks, weight slows walking.
	_check(is_equal_approx(plated.attack_cooldown(), 0.8 / 0.7), "full plate (70) attacks at 70%% speed (%.3f s)" % plated.attack_cooldown())
	_check(is_equal_approx(light.attack_cooldown(), 0.8), "hardened leather (100) doesn't slow attacks")
	_check(is_equal_approx(plated.speed(), Unit.SPEED - 32.0), "full plate (weight 32) walks 32 px/s slower")
	for armor in Equipment.Armor.values():
		_check(Equipment.ARMOR_STATS[armor]["protection"].size() == Equipment.DamageType.size(),
				"%s has a protection per damage type" % Equipment.ARMOR_NAMES[armor])
	_check(Equipment.ARMOR_NAMES.size() == Equipment.Armor.size() and Equipment.ARMOR_STATS.size() == Equipment.Armor.size(),
			"every armour has a name and stats")

	var worker: Worker = _spawn(WORKER_SCENE.instantiate(), 1, RULES_ORIGIN + Vector2(0, 600))
	_check(not worker.equip(W.SWORD, A.HARDENED_LEATHER, S.NONE), "workers can't be equipped")
	_check(worker.weapon == W.NONE, "workers carry no weapon")

	for unit: Unit in [bowman, light, heavy, swordsman, naked, shielded, spearman, mailed, plated, worker]:
		unit.free()


func _spawn_troop(peer: int, pos: Vector2, weapon: Equipment.Weapon, armor: Equipment.Armor,
		shield: Equipment.Shield) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	unit.equip(weapon, armor, shield)
	return _spawn(unit, peer, pos)


func _spawn(unit: Unit, peer: int, pos: Vector2) -> Unit:
	unit.owner_peer = peer
	unit.team = 0 if peer == 1 else 1
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(_delta: float) -> bool:
	_frames += 1
	if is_instance_valid(_bow_a):
		_bow_a_max_drift = maxf(_bow_a_max_drift, _bow_a.position.distance_to(_bow_a_start))
	if _sword_first_hit_dist < 0.0 and is_instance_valid(_swordsman) and is_instance_valid(_bow_b) \
			and _swordsman.hp < _swordsman.max_hp():
		_sword_first_hit_dist = _swordsman.position.distance_to(_bow_b.position)

	var a_done := not is_instance_valid(_worker)
	var b_done := _sword_first_hit_dist >= 0.0
	if not (a_done and b_done) and _frames < MAX_FRAMES:
		return false

	_check(a_done, "bowman should kill the worker it can reach from range")
	_check(_bow_a_max_drift < 5.0, "bowman should shoot from where it stands (drifted %.1f px)" % _bow_a_max_drift)
	_check(b_done, "bowman should hit the swordsman")
	_check(_sword_first_hit_dist > Unit.ATTACK_RANGE,
			"first arrow should land before melee range (hit at %.1f px)" % _sword_first_hit_dist)
	_finish()
	return true


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("test_equipment: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_equipment: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
