extends SceneTree
## Headless equipment test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_equipment.gd
## Exits with code 0 if every check passes, 1 otherwise.
##
## Rules: two-handed weapons take no shield and can't be ridden with; each
## hit uses the weapon's damage type that does most against the armour;
## stiff armour slows attacks, everything carried slows walking; a shield
## blocks about 30% of frontal hits (blunt ones still do 20%), never hits
## from behind, sometimes breaks and can be restored; workers can't be
## equipped.
## A: a troop with a bow shoots an enemy worker from range without walking up.
## B: a bowman lands the first arrow on a charging swordsman before melee
##    range, and the swordsman faces the bowman it is fighting.
## C: the attack cooldown keeps running while a troop walks.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const MAX_FRAMES := 1800
## Scenarios are placed far apart so they can't see each other, on a map
## big enough to hold them all (units can't leave the map).
const MAP_CELLS := Vector2i(1000, 1000)
const A_ORIGIN := Vector2(1000, 1000)
const B_ORIGIN := Vector2(6000, 6000)
const C_ORIGIN := Vector2(1000, 6000)
const RULES_ORIGIN := Vector2(6000, 1000)
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield
## Shield statistics: hits per roll test.
const SHIELD_HITS := 4000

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
var _sword_facing_ok := false

var _walker: Unit
var _walk_time := 0.0
var _walker_checked := false


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	NavGrid.map_size = MAP_CELLS
	_check_loadouts()
	_check_damage()
	_check_shield()

	_bow_a = _spawn_troop(1, A_ORIGIN, W.BOW, A.HARDENED_LEATHER, S.NONE)
	_bow_a_start = _bow_a.position
	_worker = _spawn(WORKER_SCENE.instantiate(), 2, A_ORIGIN + Vector2(150, 0))

	_bow_b = _spawn_troop(1, B_ORIGIN, W.BOW, A.HARDENED_LEATHER, S.NONE)
	_swordsman = _spawn_troop(2, B_ORIGIN + Vector2(200, 0), W.SWORD, A.HARDENED_LEATHER, S.NONE)

	_walker = _spawn_troop(1, C_ORIGIN, W.CROSSBOW, A.NONE, S.NONE)
	_walker._cooldown = _walker.attack_cooldown()
	_walker.command_move(C_ORIGIN + Vector2(2000, 0))


func _check_loadouts() -> void:
	var o := RULES_ORIGIN
	var bowman := _spawn_troop(1, o, W.BOW, A.NONE, S.NONE)
	_check(bowman.is_ranged() and bowman.attack_range() > 100.0, "a bow makes a troop ranged")
	_check(not bowman.equip(W.BOW, A.NONE, S.ROUND), "a two-handed bow and a shield can't go together")
	_check(not bowman.equip(W.AXE, A.NONE, S.ROUND), "nor a two-handed axe and a shield")
	_check(bowman.weapon == W.BOW and bowman.shield == S.NONE, "a refused loadout changes nothing")
	_check(bowman.equip(W.MACE, A.NONE, S.ROUND), "a one-handed mace takes a shield")
	bowman.equip(W.BOW, A.NONE, S.NONE)
	_check(not bowman.can_mount(), "a troop with a two-handed weapon can't ride")

	var rider := _spawn_troop(1, o + Vector2(0, 100), W.SWORD, A.NONE, S.ROUND)
	_check(rider.can_mount(), "a troop with sword and shield can ride")
	rider.mounted = true
	_check(not rider.can_mount(), "a rider can't mount again")
	_check(not rider.equip(W.SPEAR, A.NONE, S.NONE), "no two-handed weapon on horseback")
	_check(rider.equip(W.MACE, A.MAIL, S.ROUND), "one-handed weapons on horseback are fine")

	# Maneuverability slows attacks; armour, weapon and shield slow walking.
	var plated := _spawn_troop(1, o + Vector2(0, 200), W.SWORD, A.FULL_PLATE, S.NONE)
	_check(is_equal_approx(plated.attack_cooldown(), 0.8 / 0.7), "full plate (70) swings a sword at 70%% speed (%.3f s)" % plated.attack_cooldown())
	_check(is_equal_approx(plated.speed(), Unit.SPEED - 32.0 - 3.0), "full plate (32) + sword (3) walk 35 px/s slower")
	var xbow := _spawn_troop(1, o + Vector2(0, 300), W.CROSSBOW, A.SCALE, S.NONE)
	_check(is_equal_approx(xbow.attack_cooldown(), 1.5 / 0.65), "scale (65) reloads a crossbow at 65%% speed")
	var light := _spawn_troop(1, o + Vector2(0, 400), W.SWORD, A.HARDENED_LEATHER, S.ROUND)
	_check(is_equal_approx(light.attack_cooldown(), 0.8), "hardened leather (100) doesn't slow attacks")
	_check(is_equal_approx(light.speed(), Unit.SPEED - 5.0 - 3.0 - 5.0), "leather + sword + shield weigh 13")

	for armor in Equipment.Armor.values():
		_check(Equipment.ARMOR_STATS[armor]["protection"].size() == Equipment.DamageType.size(),
				"%s has a protection per damage type" % Equipment.ARMOR_NAMES[armor])
	for weapon in Equipment.Weapon.values():
		_check(Equipment.WEAPON_STATS[weapon]["damage"].size() == Equipment.DamageType.size(),
				"%s has a damage per damage type" % Equipment.WEAPON_NAMES[weapon])
	_check(Equipment.ARMOR_NAMES.size() == Equipment.Armor.size() and Equipment.ARMOR_STATS.size() == Equipment.Armor.size(),
			"every armour has a name and stats")
	_check(Equipment.WEAPON_NAMES.size() == Equipment.Weapon.size() and Equipment.WEAPON_STATS.size() == Equipment.Weapon.size(),
			"every weapon has a name and stats")

	var worker: Worker = _spawn(WORKER_SCENE.instantiate(), 1, o + Vector2(0, 500))
	_check(not worker.equip(W.SWORD, A.HARDENED_LEATHER, S.NONE), "workers can't be equipped")
	_check(worker.weapon == W.NONE, "workers carry no weapon")
	_check(not worker.can_mount(), "workers can't ride")

	for unit: Unit in [bowman, rider, plated, xbow, light, worker]:
		unit.free()


## Option A: every hit uses the weapon's best damage type against the armour.
## Two hits each, so half points add up to whole ones.
func _check_damage() -> void:
	var o := RULES_ORIGIN + Vector2(1000, 0)
	var attacker := _spawn_troop(2, o, W.NONE, A.NONE, S.NONE)
	var target := _spawn_troop(1, o + Vector2(40, 0), W.NONE, A.NONE, S.NONE)
	var cases := [
		# [weapon, armour, damage per hit, why]
		[W.NONE, A.NONE, 3.0, "fists"],
		[W.AXE, A.NONE, 12.0, "axe cuts the unarmoured"],
		[W.AXE, A.MAIL, 6.0, "axe bludgeons mail (10-4 beats 12-7)"],
		[W.SWORD, A.GAMBESON, 8.5, "sword cuts gambeson"],
		[W.SWORD, A.FULL_PLATE, 2.0, "sword barely dents full plate"],
		[W.MACE, A.FULL_PLATE, 6.5, "mace crushes full plate"],
		[W.CROSSBOW, A.FULL_PLATE, 6.5, "crossbow bolts go through full plate"],
		[W.BOW, A.FULL_PLATE, 1.0, "arrows do the minimum 1 against full plate"],
		[W.SPEAR, A.MAIL, 9.5, "spear thrusts through mail"],
		[W.HALBERD, A.GAMBESON, 13.5, "halberd thrusts gambeson (15-1.5 beats 15-3.5)"],
	]
	for c: Array in cases:
		attacker.equip(c[0], A.NONE, S.NONE)
		target.equip(W.NONE, c[1], S.NONE)
		target.hp = target.max_hp()
		target._damage_carry = 0.0
		target.take_hit(attacker)
		target.take_hit(attacker)
		var lost: int = target.max_hp() - target.hp
		_check(lost == roundi(c[2] * 2.0), "%s: two hits should take %d, took %d" % [c[3], roundi(c[2] * 2.0), lost])
	attacker.free()
	target.free()


## Shield: ~30% of frontal hits blocked, none from behind, ~10% of blocks
## break it; a blocked blunt hit still does 20%; the broken shield can be
## restored once.
func _check_shield() -> void:
	var o := RULES_ORIGIN + Vector2(2000, 0)
	var defender := _spawn_troop(1, o, W.SWORD, A.NONE, S.ROUND)
	defender.rng.seed = 12345
	defender.facing = 0.0  # Looking along +x.
	var front := _spawn_troop(2, o + Vector2(40, 0), W.SWORD, A.NONE, S.NONE)
	var side := _spawn_troop(2, o + Vector2(20, 34), W.SWORD, A.NONE, S.NONE)  # ~60 deg: just inside.
	var behind := _spawn_troop(2, o + Vector2(-40, 0), W.SWORD, A.NONE, S.NONE)

	var blocks := 0
	var breaks := 0
	for i in SHIELD_HITS:
		if _shield_blocked(defender, front):
			blocks += 1
		if defender.shield == S.NONE:
			breaks += 1
			_check(defender.lost_shield == S.ROUND, "a broken shield is remembered")
			_check(defender.restore_shield(), "a broken shield can be restored")
			_check(not defender.restore_shield(), "a shield can only be restored once")
	var rate := float(blocks) / SHIELD_HITS
	var break_rate := float(breaks) / maxi(blocks, 1)
	_check(rate > 0.26 and rate < 0.34, "a shield should block ~30%% of frontal hits, blocked %.1f%%" % (rate * 100.0))
	_check(break_rate > 0.06 and break_rate < 0.14, "~10%% of blocks should break it, broke %.1f%%" % (break_rate * 100.0))

	var side_blocks := 0
	var behind_blocks := 0
	for i in 500:
		if _shield_blocked(defender, side):
			side_blocks += 1
		if _shield_blocked(defender, behind):
			behind_blocks += 1
		defender.restore_shield()
	_check(side_blocks > 0, "hits from 60 deg to the side still meet the shield")
	_check(behind_blocks == 0, "a shield never blocks hits from behind, blocked %d" % behind_blocks)

	# Blunt: a blocked mace blow (15) still does 20%, i.e. 3.
	front.equip(W.MACE, A.NONE, S.NONE)
	var blunt_blocked := 0
	for i in 300:
		defender.hp = defender.max_hp()
		defender._damage_carry = 0.0
		defender.take_hit(front)
		var lost := defender.max_hp() - defender.hp
		_check(lost == 15 or lost == 3, "a mace blow does 15, or 3 if blocked (did %d)" % lost)
		if lost == 3:
			blunt_blocked += 1
		defender.restore_shield()
	_check(blunt_blocked > 0, "some mace blows should be blocked")

	defender.shield = S.NONE
	defender.lost_shield = S.ROUND
	defender.equip(W.SWORD, A.NONE, S.NONE)
	_check(not defender.restore_shield(), "re-equipping clears the lost shield")

	for unit: Unit in [defender, front, side, behind]:
		unit.free()


## One hit from `attacker` on a full-hp `defender`; true if it did nothing.
func _shield_blocked(defender: Unit, attacker: Unit) -> bool:
	defender.hp = defender.max_hp()
	defender._damage_carry = 0.0
	defender.take_hit(attacker)
	return defender.hp == defender.max_hp()


func _spawn_troop(peer: int, pos: Vector2, weapon: Equipment.Weapon, armor: Equipment.Armor,
		shield: Equipment.Shield) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	if not unit.equip(weapon, armor, shield):
		_check(false, "test loadout %s should be valid" % [[weapon, armor, shield]])
	return _spawn(unit, peer, pos)


func _spawn(unit: Unit, peer: int, pos: Vector2) -> Unit:
	unit.owner_peer = peer
	unit.team = 0 if peer == 1 else 1
	unit.hp = unit.max_hp()
	unit.position = pos
	_world.add_child(unit, true)
	return unit


func _process(delta: float) -> bool:
	_frames += 1
	if is_instance_valid(_bow_a):
		_bow_a_max_drift = maxf(_bow_a_max_drift, _bow_a.position.distance_to(_bow_a_start))
	if _sword_first_hit_dist < 0.0 and is_instance_valid(_swordsman) and is_instance_valid(_bow_b) \
			and _swordsman.hp < _swordsman.max_hp():
		_sword_first_hit_dist = _swordsman.position.distance_to(_bow_b.position)
		var to_bow := (_bow_b.position - _swordsman.position).angle()
		_sword_facing_ok = absf(angle_difference(_swordsman.facing, to_bow)) < 0.3

	_walk_time += delta
	if not _walker_checked and _walk_time > _walker.attack_cooldown() + 0.2:
		_walker_checked = true
		_check(not _walker.is_reloading(), "the crossbow should finish reloading while walking")
		_check(_walker.position.distance_to(C_ORIGIN) > 50.0, "the crossbowman should have walked meanwhile")

	var a_done := not is_instance_valid(_worker)
	var b_done := _sword_first_hit_dist >= 0.0
	if not (a_done and b_done and _walker_checked) and _frames < MAX_FRAMES:
		return false

	_check(a_done, "bowman should kill the worker it can reach from range")
	_check(_bow_a_max_drift < 5.0, "bowman should shoot from where it stands (drifted %.1f px)" % _bow_a_max_drift)
	_check(b_done, "bowman should hit the swordsman")
	_check(_sword_first_hit_dist > Unit.ATTACK_RANGE,
			"first arrow should land before melee range (hit at %.1f px)" % _sword_first_hit_dist)
	_check(_sword_facing_ok, "the swordsman should face the bowman it charges")
	_check(_walker_checked, "never checked the walking crossbowman")
	_finish()
	return true


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("test_equipment: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_equipment: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
