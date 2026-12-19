class_name Prices
## What things cost, in ResourceNode.Type order: [wood, stone, food, metal].
## Everything is charged unless the debug menu's "Free buildings" (buildings,
## carts and units) or "Free upgrades" (research) is on (see DebugSettings).
## Payment comes out of the player's stock: STARTING_STOCK plus what has
## reached a storage.
##
## Balance notes (see docs/design.md "Costs"): the starting stock pays for
## the four camps and the first storage with a little to spare, so the
## opening is a choice of order, not a wait. Units cost food, so a food
## camp (or a tannery) is what keeps an army coming.

## What every player has before their first storage: not in any building,
## so it can't be stolen or lost.
const STARTING_STOCK := [400, 150, 200, 60]

## By building name (BuildingTypes.LIST "name"). A building missing here is
## free.
const BUILDINGS := {
	"Lumber camp": [50, 0, 0, 0],
	"Quarry": [50, 0, 0, 0],
	"Mine": [60, 20, 0, 0],
	"Food gatherer": [40, 0, 0, 0],
	"Storage": [100, 50, 0, 0],
	"House": [60, 20, 0, 0],
	"Barracks": [120, 80, 0, 20],
	"Stable": [120, 40, 50, 0],
	"Church": [150, 120, 0, 0],
	"Forge": [80, 60, 0, 30],
	"Stone wall": [0, 20, 0, 0],  # Per block: a wall costs this times its blocks.
	"Armoury": [80, 40, 0, 0],
	"Tannery": [70, 20, 0, 0],
}
## An extra cart, bought at a storage (each storage gets its first free).
const CART := [60, 0, 20, 0]
## Each unit a producer makes, by Producer.unit_label(), charged when it
## comes out (a slot waits until its owner can pay). Troops come out naked:
## their gear is made by the forge.
const UNITS := {
	"Villager": [10, 0, 30, 0],
	"Troop": [15, 0, 40, 5],
	"Horse": [0, 0, 40, 0],
}
## Gear costs and forging times are in Gear (COSTS, TIMES): the forge reads
## them, and BuildingTypes (which Prices reads) loads the forge.


## The cost of building type `id` (a BuildingTypes.LIST index). For a
## stone wall, `size` is its footprint (zero: the default length).
static func of_building(id: int, size := Vector2i.ZERO) -> PackedInt32Array:
	if id < 0 or id >= BuildingTypes.LIST.size():
		return _from([])
	var cost := _from(BUILDINGS.get(BuildingTypes.LIST[id]["name"], []))
	if BuildingTypes.is_wall(id):
		@warning_ignore("integer_division")
		var blocks := StoneWall.DEFAULT_BLOCKS if size == Vector2i.ZERO else maxi(size.x, size.y) / StoneWall.BLOCK
		for type in cost.size():
			cost[type] *= maxi(blocks, 1)
	return cost


## The cost of one unit labelled `label` (Producer.unit_label()); free if
## not listed.
static func of_unit(label: String) -> PackedInt32Array:
	return _from(UNITS.get(label, []))


static func starting_stock() -> PackedInt32Array:
	return _from(STARTING_STOCK)


## A full-length cost array from a (maybe shorter) list.
static func _from(listed: Array) -> PackedInt32Array:
	var cost := PackedInt32Array()
	cost.resize(ResourceNode.TYPE_NAMES.size())
	for type in mini(listed.size(), cost.size()):
		cost[type] = listed[type]
	return cost


## The cost of an extra cart.
static func of_cart() -> PackedInt32Array:
	return PackedInt32Array(CART)


## True if `stock` holds at least `cost` of every resource.
static func can_afford(stock: PackedInt32Array, cost: PackedInt32Array) -> bool:
	for type in cost.size():
		if cost[type] > (stock[type] if type < stock.size() else 0):
			return false
	return true


## "Wood 50, Stone 20", or "Free".
static func text(cost: PackedInt32Array) -> String:
	var parts: PackedStringArray = []
	for type in cost.size():
		if cost[type] > 0:
			parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], cost[type]])
	return ", ".join(parts) if not parts.is_empty() else "Free"
