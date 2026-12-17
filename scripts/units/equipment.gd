class_name Equipment
extends RefCounted
## What a troop can carry: one weapon, one armour, one shield. A troop's
## fighting stats come from what it has equipped; workers carry nothing.
##
## Every weapon deals one damage type: cutting, piercing or blunt.
## Damage taken per hit = attacker's weapon damage - defender's protection
## against that type (armour), - shield (better against arrows), at least 1.
## Fractions carry over to the next hit, so 6.5 per hit is 6, 7, 6, 7...
##
## Armour also has maneuverability (100 = moves freely): a troop attacks at
## maneuverability % of its weapon's speed. And weight: each point is 1 px/s
## less walking speed.

enum DamageType { CUT, PIERCE, BLUNT }
enum Weapon { NONE, SWORD, SPEAR, BOW }
enum Armor {
	NONE,
	# Tier 1: basic protection.
	GAMBESON, HARDENED_LEATHER,
	# Tier 2: composite protection.
	MAIL, SCALE, LAMELLAR,
	# Tier 3: advanced armour.
	BRIGANDINE, HALF_PLATE, FULL_PLATE,
}
enum Shield { NONE, ROUND }

const DAMAGE_TYPE_NAMES: Array[String] = ["Cutting", "Piercing", "Blunt"]
const WEAPON_NAMES: Array[String] = ["Fists", "Sword", "Spear", "Bow"]
const ARMOR_NAMES: Array[String] = [
	"No armour", "Gambeson", "Hardened leather", "Mail", "Scale", "Lamellar",
	"Brigandine", "Half plate", "Full plate",
]
const SHIELD_NAMES: Array[String] = ["No shield", "Round shield"]

## Per Weapon: damage, damage type, reach (centre to centre), seconds between
## hits, distance at which an idle troop notices enemies, needs both hands,
## ranged.
const WEAPON_STATS: Array[Dictionary] = [
	{"damage": 3, "type": DamageType.BLUNT, "reach": 36.0, "cooldown": 1.0, "aggro": 140.0, "two_handed": false, "ranged": false},
	{"damage": 10, "type": DamageType.CUT, "reach": 48.0, "cooldown": 0.8, "aggro": 140.0, "two_handed": false, "ranged": false},
	{"damage": 12, "type": DamageType.PIERCE, "reach": 64.0, "cooldown": 1.1, "aggro": 150.0, "two_handed": false, "ranged": false},
	{"damage": 7, "type": DamageType.PIERCE, "reach": 170.0, "cooldown": 1.2, "aggro": 210.0, "two_handed": true, "ranged": true},
]
## Per Armor: tier, damage taken off each hit by type [cutting, piercing,
## blunt], maneuverability (%), weight, placeholder colour.
const ARMOR_STATS: Array[Dictionary] = [
	{"tier": 0, "protection": [0.0, 0.0, 0.0], "maneuverability": 100.0, "weight": 0.0, "colour": Color.TRANSPARENT},
	{"tier": 1, "protection": [3.5, 1.5, 3.5], "maneuverability": 85.0, "weight": 8.0, "colour": Color("d9cfb0")},
	{"tier": 1, "protection": [2.0, 3.0, 1.5], "maneuverability": 100.0, "weight": 5.0, "colour": Color("7a5230")},
	{"tier": 2, "protection": [7.0, 3.5, 4.0], "maneuverability": 85.0, "weight": 14.0, "colour": Color("b8bcc2")},
	{"tier": 2, "protection": [6.0, 5.5, 5.5], "maneuverability": 65.0, "weight": 19.0, "colour": Color("9a8a5a")},
	{"tier": 2, "protection": [5.0, 7.0, 7.0], "maneuverability": 75.0, "weight": 16.0, "colour": Color("a0522d")},
	{"tier": 3, "protection": [8.0, 7.0, 6.5], "maneuverability": 90.0, "weight": 21.0, "colour": Color("4a3b6b")},
	{"tier": 3, "protection": [9.0, 8.0, 8.0], "maneuverability": 80.0, "weight": 25.0, "colour": Color("dfe3e8")},
	{"tier": 3, "protection": [10.0, 9.5, 8.5], "maneuverability": 70.0, "weight": 32.0, "colour": Color("ffffff")},
]
## Per Shield: damage taken off melee hits, off arrows, weight.
const SHIELD_STATS: Array[Dictionary] = [
	{"melee": 0.0, "ranged": 0.0, "weight": 0.0},
	{"melee": 1.0, "ranged": 4.0, "weight": 5.0},
]


static func damage(weapon: Weapon) -> int:
	return WEAPON_STATS[weapon]["damage"]


static func damage_type(weapon: Weapon) -> DamageType:
	return WEAPON_STATS[weapon]["type"]


static func reach(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["reach"]


## Seconds between hits: the weapon's own speed, slowed by stiff armour.
static func cooldown(weapon: Weapon, armor: Armor) -> float:
	return WEAPON_STATS[weapon]["cooldown"] * 100.0 / maneuverability(armor)


static func aggro(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["aggro"]


static func is_ranged(weapon: Weapon) -> bool:
	return WEAPON_STATS[weapon]["ranged"]


## False for loadouts that can't be carried, e.g. a bow with a shield.
static func is_valid(weapon: Weapon, _armor: Armor, shield: Shield) -> bool:
	return not (WEAPON_STATS[weapon]["two_handed"] and shield != Shield.NONE)


static func weight(armor: Armor, shield: Shield) -> float:
	return ARMOR_STATS[armor]["weight"] + SHIELD_STATS[shield]["weight"]


static func tier(armor: Armor) -> int:
	return ARMOR_STATS[armor]["tier"]


static func maneuverability(armor: Armor) -> float:
	return ARMOR_STATS[armor]["maneuverability"]


## Damage the armour alone takes off a hit of `type`.
static func protection(armor: Armor, type: DamageType) -> float:
	return ARMOR_STATS[armor]["protection"][type]


## Damage taken off a hit of `type`: armour plus shield.
static func defence(armor: Armor, shield: Shield, type: DamageType, against_ranged: bool) -> float:
	var from_shield: float = SHIELD_STATS[shield]["ranged" if against_ranged else "melee"]
	return protection(armor, type) + from_shield


static func armor_colour(armor: Armor) -> Color:
	return ARMOR_STATS[armor]["colour"]
