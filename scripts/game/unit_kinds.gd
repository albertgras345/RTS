class_name UnitKinds
## What kind a unit is, for the player: "Worker", "Archer", "Mounted archer"...
## The unit panel groups a selection by it and a double click selects every
## unit of the same kind on screen.

## Troop names by weapon (Equipment.Weapon order). A troop is what it carries.
const TROOP_NAMES: Array[String] = [
	"Recruit", "Axeman", "Spearman", "Archer", "Swordsman", "Maceman", "Crossbowman", "Halberdier",
]


static func name_of(unit: Unit) -> String:
	if unit is Worker:
		return "Worker"
	if unit is Cart:
		return "Cart"
	if unit is Horse:
		return "Horse"
	if unit is King:
		return (unit as King).title()
	var troop := TROOP_NAMES[unit.weapon] if unit.weapon < TROOP_NAMES.size() else "Troop"
	return "Mounted " + troop.to_lower() if unit.mounted else troop


## The selection split by kind: an Array of [kind name, Array[Unit]], the
## most common kind first (ties by name), units in the order given.
static func group(selection: Array[Unit]) -> Array:
	var by_kind: Dictionary[String, Array] = {}
	for unit in selection:
		var kind := name_of(unit)
		if not by_kind.has(kind):
			by_kind[kind] = []
		by_kind[kind].append(unit)
	var kinds := by_kind.keys()
	kinds.sort_custom(func(a: String, b: String) -> bool:
		var na := by_kind[a].size()
		var nb := by_kind[b].size()
		return na > nb or (na == nb and a < b))
	var result: Array = []
	for kind: String in kinds:
		result.append([kind, by_kind[kind]])
	return result


## Double click on `clicked`: the units in `candidates` of the same kind and
## owner as it whose position is inside `view` (the visible world rect).
static func same_kind_in(candidates: Array, clicked: Unit, view: Rect2) -> Array[Unit]:
	var kind := name_of(clicked)
	var result: Array[Unit] = []
	for node in candidates:
		var unit := node as Unit
		if unit and unit.owner_peer == clicked.owner_peer and not unit.is_queued_for_deletion() \
				and view.has_point(unit.position) and name_of(unit) == kind:
			result.append(unit)
	return result
