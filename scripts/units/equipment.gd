class_name Equipment
extends RefCounted
## What a troop can carry: one weapon, one armour, one shield. A troop's
## fighting stats come from what it has equipped; workers carry nothing.
##
## Damage taken per hit = attacker's weapon damage - defender's defence
## (armour, plus shield, which is better against arrows), at least 1.

enum Weapon { NONE, SWORD, SPEAR, BOW }
enum Armor { NONE, LEATHER, MAIL }
enum Shield { NONE, ROUND }

const WEAPON_NAMES: Array[String] = ["Fists", "Sword", "Spear", "Bow"]
const ARMOR_NAMES: Array[String] = ["No armour", "Leather", "Mail"]
const SHIELD_NAMES: Array[String] = ["No shield", "Round shield"]

## Per Weapon: damage, reach (centre to centre), seconds between hits,
## distance at which an idle troop notices enemies, needs both hands, ranged.
const WEAPON_STATS: Array[Dictionary] = [
	{"damage": 3, "reach": 36.0, "cooldown": 1.0, "aggro": 140.0, "two_handed": false, "ranged": false},
	{"damage": 10, "reach": 48.0, "cooldown": 0.8, "aggro": 140.0, "two_handed": false, "ranged": false},
	{"damage": 12, "reach": 64.0, "cooldown": 1.1, "aggro": 150.0, "two_handed": false, "ranged": false},
	{"damage": 7, "reach": 170.0, "cooldown": 1.2, "aggro": 210.0, "two_handed": true, "ranged": true},
]
## Per Armor: defence against every hit, speed lost to the weight.
const ARMOR_STATS: Array[Dictionary] = [
	{"defence": 0, "weight": 0.0},
	{"defence": 2, "weight": 5.0},
	{"defence": 4, "weight": 20.0},
]
## Per Shield: defence against melee hits, against arrows, speed lost.
const SHIELD_STATS: Array[Dictionary] = [
	{"melee": 0, "ranged": 0, "weight": 0.0},
	{"melee": 1, "ranged": 4, "weight": 5.0},
]


static func damage(weapon: Weapon) -> int:
	return WEAPON_STATS[weapon]["damage"]


static func reach(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["reach"]


static func cooldown(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["cooldown"]


static func aggro(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["aggro"]


static func is_ranged(weapon: Weapon) -> bool:
	return WEAPON_STATS[weapon]["ranged"]


## False for loadouts that can't be carried, e.g. a bow with a shield.
static func is_valid(weapon: Weapon, _armor: Armor, shield: Shield) -> bool:
	return not (WEAPON_STATS[weapon]["two_handed"] and shield != Shield.NONE)


static func weight(armor: Armor, shield: Shield) -> float:
	return ARMOR_STATS[armor]["weight"] + SHIELD_STATS[shield]["weight"]


static func defence(armor: Armor, shield: Shield, against_ranged: bool) -> int:
	var from_shield: int = SHIELD_STATS[shield]["ranged" if against_ranged else "melee"]
	return ARMOR_STATS[armor]["defence"] + from_shield
