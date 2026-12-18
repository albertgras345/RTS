class_name Prices
## What things cost, in ResourceNode.Type order: [wood, stone, food, metal].
## Reference prices for now: a building is only charged when the debug menu's
## "Free buildings" is off (see DebugSettings). Payment comes out of the
## player's stock, i.e. what has reached a storage.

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
	"Stone wall": [0, 40, 0, 0],
	"Armoury": [80, 40, 0, 0],
	"Tannery": [70, 20, 0, 0],
}
## An extra cart, bought at a storage (each storage gets its first free).
const CART := [60, 0, 20, 0]
## Gear costs and forging times are in Gear (COSTS, TIMES): the forge reads
## them, and BuildingTypes (which Prices reads) loads the forge.


## The cost of building type `id` (a BuildingTypes.LIST index).
static func of_building(id: int) -> PackedInt32Array:
	var cost := PackedInt32Array()
	cost.resize(ResourceNode.TYPE_NAMES.size())
	if id < 0 or id >= BuildingTypes.LIST.size():
		return cost
	var listed: Array = BUILDINGS.get(BuildingTypes.LIST[id]["name"], [])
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
