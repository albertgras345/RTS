class_name Equipment
extends RefCounted
## What a troop can carry: one weapon, one armour, one shield. A troop's
## fighting stats come from what it has equipped; workers carry nothing.
##
## Damage types: cutting, piercing, blunt. A weapon has a damage value for
## each type it can deal (an axe cuts and bludgeons). Each hit uses the type
## that does the most damage against the target's armour:
##   damage = max over the weapon's types of (weapon damage - armour
##   protection against that type), at least 1.
## Fractions carry over to the next hit, so 6.5 per hit is 6, 7, 6, 7...
##
## A shield blocks BLOCK_CHANCE of the hits that come from the front
## (FRONT_ARC): a blocked cut or thrust does nothing, a blocked blunt hit
## still does BLUNT_THROUGH_BLOCK of its damage. Each block has BREAK_CHANCE
## of breaking the shield.
##
## Armour maneuverability (100 = moves freely): a troop attacks (or reloads)
## at maneuverability % of its weapon's speed. Weight (armour + weapon +
## shield): each point is 1 px/s less walking speed.
##
## On horseback only one-handed weapons (with or without a shield).

enum DamageType { CUT, PIERCE, BLUNT }
enum Weapon {
	NONE,
	# Tier 1.
	AXE, SPEAR, BOW,
	# Tier 2.
	SWORD, MACE, CROSSBOW,
	# Tier 3.
	HALBERD,
}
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
## What a troop rides. A horse comes from a stable (see Horse); riding it
## makes the troop faster (Unit.MOUNTED_SPEED_FACTOR).
enum Mount { NONE, HORSE }

const DAMAGE_TYPE_NAMES: Array[String] = ["Cutting", "Piercing", "Blunt"]
const WEAPON_NAMES: Array[String] = ["Fists", "Axe", "Spear", "Bow", "Sword", "Mace", "Crossbow", "Halberd"]
const ARMOR_NAMES: Array[String] = [
	"No armour", "Gambeson", "Hardened leather", "Mail", "Scale", "Lamellar",
	"Brigandine", "Half plate", "Full plate",
]
const SHIELD_NAMES: Array[String] = ["No shield", "Round shield"]
const MOUNT_NAMES: Array[String] = ["On foot", "Horse"]

## Per Weapon: tier, hands needed, damage by type [cutting, piercing, blunt]
## (0 = can't deal that type), reach (centre to centre), seconds between hits,
## distance at which an idle troop notices enemies, ranged, weight.
const WEAPON_STATS: Array[Dictionary] = [
	{"tier": 0, "hands": 1, "damage": [0.0, 0.0, 3.0], "reach": 36.0, "cooldown": 1.0, "aggro": 140.0, "ranged": false, "weight": 0.0},
	{"tier": 1, "hands": 2, "damage": [12.0, 0.0, 10.0], "reach": 52.0, "cooldown": 1.3, "aggro": 140.0, "ranged": false, "weight": 5.0},
	{"tier": 1, "hands": 2, "damage": [0.0, 13.0, 0.0], "reach": 70.0, "cooldown": 1.1, "aggro": 150.0, "ranged": false, "weight": 5.0},
	{"tier": 1, "hands": 2, "damage": [0.0, 9.0, 0.0], "reach": 170.0, "cooldown": 1.0, "aggro": 210.0, "ranged": true, "weight": 2.0},
	{"tier": 2, "hands": 1, "damage": [12.0, 7.0, 0.0], "reach": 46.0, "cooldown": 0.8, "aggro": 140.0, "ranged": false, "weight": 3.0},
	{"tier": 2, "hands": 1, "damage": [0.0, 6.0, 15.0], "reach": 40.0, "cooldown": 1.1, "aggro": 140.0, "ranged": false, "weight": 5.0},
	{"tier": 2, "hands": 2, "damage": [0.0, 16.0, 0.0], "reach": 220.0, "cooldown": 1.5, "aggro": 250.0, "ranged": true, "weight": 5.0},
	{"tier": 3, "hands": 2, "damage": [15.0, 15.0, 0.0], "reach": 68.0, "cooldown": 1.2, "aggro": 150.0, "ranged": false, "weight": 8.0},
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
## Per Shield: tier, weight.
const SHIELD_STATS: Array[Dictionary] = [
	{"tier": 0, "weight": 0.0},
	{"tier": 2, "weight": 5.0},
]
## Per Mount: tier, building it comes from ("" = none).
const MOUNT_STATS: Array[Dictionary] = [
	{"tier": 0, "building": ""},
	{"tier": 1, "building": "Stable"},
]
## Share of frontal hits a shield blocks.
const BLOCK_CHANCE := 0.3
## Chance that a block breaks the shield.
const BREAK_CHANCE := 0.1
## Share of a blocked blunt hit's damage that still gets through.
const BLUNT_THROUGH_BLOCK := 0.2
## A shield only blocks hits from attackers within this arc ahead (radians).
const FRONT_ARC := deg_to_rad(120.0)


## Highest raw damage of any type (used against buildings).
static func damage(weapon: Weapon) -> int:
	var best := 0.0
	for amount: float in WEAPON_STATS[weapon]["damage"]:
		best = maxf(best, amount)
	return roundi(best)


## Raw damage by type [cutting, piercing, blunt].
static func damage_by_type(weapon: Weapon) -> Array:
	return WEAPON_STATS[weapon]["damage"]


## Of the damage types in `by_type`, the one that does the most against
## `armor`, and that damage before the shield: [type, damage]. At least 1.
static func best_hit(by_type: Array, armor: Armor) -> Array:
	var best_type := DamageType.BLUNT
	var best := -INF
	for type: DamageType in DamageType.values():
		if by_type[type] <= 0.0:
			continue
		var amount: float = by_type[type] - protection(armor, type)
		if amount > best:
			best = amount
			best_type = type
	return [best_type, maxf(best, 1.0)]


static func tier_of_weapon(weapon: Weapon) -> int:
	return WEAPON_STATS[weapon]["tier"]


static func hands(weapon: Weapon) -> int:
	return WEAPON_STATS[weapon]["hands"]


static func reach(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["reach"]


## Seconds between hits (or shots): the weapon's own speed, slowed by stiff
## armour.
static func cooldown(weapon: Weapon, armor: Armor) -> float:
	return WEAPON_STATS[weapon]["cooldown"] * 100.0 / maneuverability(armor)


static func aggro(weapon: Weapon) -> float:
	return WEAPON_STATS[weapon]["aggro"]


static func is_ranged(weapon: Weapon) -> bool:
	return WEAPON_STATS[weapon]["ranged"]


## False for loadouts that can't be carried: a shield with a two-handed
## weapon, or a two-handed weapon on horseback.
static func is_valid(weapon: Weapon, _armor: Armor, shield: Shield, mounted := false) -> bool:
	if hands(weapon) == 2 and (shield != Shield.NONE or mounted):
		return false
	return true


## Total weight carried: armour, weapon and shield.
static func weight(weapon: Weapon, armor: Armor, shield: Shield) -> float:
	return ARMOR_STATS[armor]["weight"] + WEAPON_STATS[weapon]["weight"] + SHIELD_STATS[shield]["weight"]


static func tier(armor: Armor) -> int:
	return ARMOR_STATS[armor]["tier"]


static func tier_of_shield(shield: Shield) -> int:
	return SHIELD_STATS[shield]["tier"]


static func tier_of_mount(mount: Mount) -> int:
	return MOUNT_STATS[mount]["tier"]


## The building a mount comes from ("" for none).
static func mount_building(mount: Mount) -> String:
	return MOUNT_STATS[mount]["building"]


## The highest tier among the items of a loadout (0 = nothing needed).
static func required_tier(weapon: Weapon, armor: Armor, shield: Shield, mount: Mount) -> int:
	return maxi(maxi(tier_of_weapon(weapon), tier(armor)), maxi(tier_of_shield(shield), tier_of_mount(mount)))


static func maneuverability(armor: Armor) -> float:
	return ARMOR_STATS[armor]["maneuverability"]


## Damage the armour takes off a hit of `type`.
static func protection(armor: Armor, type: DamageType) -> float:
	return ARMOR_STATS[armor]["protection"][type]


static func armor_colour(armor: Armor) -> Color:
	return ARMOR_STATS[armor]["colour"]
