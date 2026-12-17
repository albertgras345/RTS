class_name Formation
extends RefCounted
## Where each unit of a group stands when the group is sent to a point.
##
## Rows are perpendicular to the direction of travel and the formation is
## centred on the point. Melee units take the front rows, ranged units the
## rows behind them, workers the back. Units are matched to slots by where
## they already are, so their paths don't cross.

const SPACING := 30.0
const MAX_COLUMNS := 8
## A unit whose attack reaches further than this counts as ranged.
const RANGED_FROM := 100.0


## Returns a slot (world position) for every unit in `units`.
static func plan(units: Array[Unit], point: Vector2) -> Dictionary[Unit, Vector2]:
	var slots: Dictionary[Unit, Vector2] = {}
	if units.is_empty():
		return slots
	if units.size() == 1:
		slots[units[0]] = point
		return slots

	var centroid := Vector2.ZERO
	for unit in units:
		centroid += unit.position
	centroid /= units.size()
	var forward := (point - centroid).normalized()
	if forward == Vector2.ZERO:
		forward = Vector2.UP
	var side := forward.orthogonal()

	var columns := clampi(ceili(sqrt(units.size() * 2.0)), 2, MAX_COLUMNS)
	# Front to back: melee, ranged, workers. Each group starts a new row.
	var rows: Array[Array] = []
	for group in _groups(units):
		# Units furthest ahead fill the front row of their group.
		group.sort_custom(func(a: Unit, b: Unit) -> bool:
			return a.position.dot(forward) > b.position.dot(forward))
		for start in range(0, group.size(), columns):
			rows.append(group.slice(start, start + columns))

	var depth := (rows.size() - 1) * SPACING
	for r in rows.size():
		var row: Array = rows[r]
		# Left to right on the ground matches left to right in the row.
		row.sort_custom(func(a: Unit, b: Unit) -> bool:
			return a.position.dot(side) < b.position.dot(side))
		var row_centre := point + forward * (depth / 2.0 - r * SPACING)
		for i in row.size():
			slots[row[i]] = row_centre + side * (i - (row.size() - 1) / 2.0) * SPACING
	return slots


static func is_ranged(unit: Unit) -> bool:
	return unit.attack_range() > RANGED_FROM


static func _groups(units: Array[Unit]) -> Array[Array]:
	var melee: Array[Unit] = []
	var ranged: Array[Unit] = []
	var workers: Array[Unit] = []
	for unit in units:
		if unit is Worker:
			workers.append(unit)
		elif is_ranged(unit):
			ranged.append(unit)
		else:
			melee.append(unit)
	var groups: Array[Array] = []
	for group: Array[Unit] in [melee, ranged, workers]:
		if not group.is_empty():
			groups.append(group)
	return groups
