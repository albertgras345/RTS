class_name Gear
## Gear as goods: every weapon, armour and shield a troop can carry (see
## Equipment) is one item here, so buildings and carts can count it in a
## PackedInt32Array indexed by item. The forge makes it, carts take it to an
## armoury, troops pick it up there.
##
## Each item belongs to a research track (weapons, or armour and shields)
## and has the tier of its Equipment entry: tier 1 can be made from the
## start, tiers 2 and 3 need research.

enum Kind { WEAPON, ARMOR, SHIELD }
## Research tracks: weapons, and armour (shields go with armour).
enum Track { WEAPONS, ARMOUR }

## Tier every player can forge without research.
const BASE_TIER := 1
const TRACK_NAMES: Array[String] = ["Weapons", "Armour"]

## [kind, Equipment enum value] per item. The index is what is counted and
## sent over the network, so only append.
const ITEMS: Array = [
	[Kind.WEAPON, Equipment.Weapon.AXE],
	[Kind.WEAPON, Equipment.Weapon.SPEAR],
	[Kind.WEAPON, Equipment.Weapon.BOW],
	[Kind.WEAPON, Equipment.Weapon.SWORD],
	[Kind.WEAPON, Equipment.Weapon.MACE],
	[Kind.WEAPON, Equipment.Weapon.CROSSBOW],
	[Kind.WEAPON, Equipment.Weapon.HALBERD],
	[Kind.ARMOR, Equipment.Armor.GAMBESON],
	[Kind.ARMOR, Equipment.Armor.HARDENED_LEATHER],
	[Kind.ARMOR, Equipment.Armor.MAIL],
	[Kind.ARMOR, Equipment.Armor.SCALE],
	[Kind.ARMOR, Equipment.Armor.LAMELLAR],
	[Kind.ARMOR, Equipment.Armor.BRIGANDINE],
	[Kind.ARMOR, Equipment.Armor.HALF_PLATE],
	[Kind.ARMOR, Equipment.Armor.FULL_PLATE],
	[Kind.SHIELD, Equipment.Shield.ROUND],
]
const NONE := -1

## What the forge uses up to make one item, in ResourceNode.Type order
## [wood, stone, food, metal], by item. It comes out of the forge's own
## inputs, which carts bring from the storage, so it is always charged (the
## debug switches don't apply). Food stands in for cloth and leather until
## there are more resources.
const COSTS: Array = [
	[10, 0, 0, 10],  # Axe
	[15, 0, 0, 5],   # Spear
	[20, 0, 0, 0],   # Bow
	[5, 0, 0, 20],   # Sword
	[5, 0, 0, 20],   # Mace
	[20, 0, 0, 15],  # Crossbow
	[10, 0, 0, 35],  # Halberd
	[0, 0, 15, 0],   # Gambeson
	[0, 0, 20, 0],   # Hardened leather
	[0, 0, 0, 30],   # Mail
	[0, 0, 5, 35],   # Scale
	[5, 0, 5, 30],   # Lamellar
	[0, 0, 10, 40],  # Brigandine
	[0, 0, 0, 50],   # Half plate
	[0, 0, 0, 70],   # Full plate
	[15, 0, 0, 5],   # Round shield
]
## Seconds the forge takes per item, by tier (times the debug timer scale).
const TIMES: Array[float] = [0.0, 8.0, 14.0, 22.0]


static func count() -> int:
	return ITEMS.size()


## An empty count per item.
static func empty() -> PackedInt32Array:
	var list := PackedInt32Array()
	list.resize(ITEMS.size())
	return list


static func total(counts: PackedInt32Array) -> int:
	var sum := 0
	for amount in counts:
		sum += amount
	return sum


static func kind(item: int) -> Kind:
	return ITEMS[item][0]


## The Equipment enum value (Weapon, Armor or Shield, by kind).
static func value(item: int) -> int:
	return ITEMS[item][1]


## The item for an Equipment value of `item_kind`, or NONE (nothing, e.g.
## fists or no armour).
static func item_of(item_kind: Kind, equipment_value: int) -> int:
	for item in ITEMS.size():
		if ITEMS[item][0] == item_kind and ITEMS[item][1] == equipment_value:
			return item
	return NONE


static func name_of(item: int) -> String:
	match kind(item):
		Kind.WEAPON:
			return Equipment.WEAPON_NAMES[value(item)]
		Kind.ARMOR:
			return Equipment.ARMOR_NAMES[value(item)]
		_:
			return Equipment.SHIELD_NAMES[value(item)]


static func tier(item: int) -> int:
	match kind(item):
		Kind.WEAPON:
			return Equipment.tier_of_weapon(value(item))
		Kind.ARMOR:
			return Equipment.tier(value(item))
		_:
			return Equipment.SHIELD_STATS[value(item)]["tier"]


static func track(item: int) -> Track:
	return Track.WEAPONS if kind(item) == Kind.WEAPON else Track.ARMOUR


## What the forge uses up to make one `item`.
static func cost(item: int) -> PackedInt32Array:
	return PackedInt32Array(COSTS[item])


## Seconds to forge one `item`.
static func time(item: int) -> float:
	return TIMES[clampi(tier(item), 0, TIMES.size() - 1)]


## "Axe 2, Mail 1", or "nothing".
static func text(counts: PackedInt32Array) -> String:
	var parts: PackedStringArray = []
	for item in mini(counts.size(), ITEMS.size()):
		if counts[item] > 0:
			parts.append("%s %d" % [name_of(item), counts[item]])
	return ", ".join(parts) if not parts.is_empty() else "nothing"


## The items of a loadout [weapon, armour, shield]: up to three, NONE left out.
static func items_of_loadout(loadout: Array) -> Array[int]:
	var items: Array[int] = []
	if loadout.size() < 3:
		return items
	for entry in [[Kind.WEAPON, loadout[0]], [Kind.ARMOR, loadout[1]], [Kind.SHIELD, loadout[2]]]:
		var item := item_of(entry[0], entry[1])
		if item != NONE:
			items.append(item)
	return items
