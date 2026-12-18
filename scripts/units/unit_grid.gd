class_name UnitGrid
extends RefCounted
## Server only: where the units are, so nearby checks (pushing apart, picking
## a target, spotting threats) only look at units close by instead of every
## unit on the map, and who is attacking whom.
##
## Rebuilt at most once per physics frame, the first time someone asks, from
## the units' positions at that moment. A unit moves a few px a frame, so
## queries add MARGIN to the distance asked for; callers still check the
## exact distance themselves.

## Side of a bucket, in px.
const BUCKET := 48.0
## Extra reach for units that moved since the grid was built this frame.
const MARGIN := 8.0

static var _tree: SceneTree
static var _frame := -1
## bucket -> units in it
static var _buckets: Dictionary[Vector2i, Array] = {}
## target -> units whose current target it is
static var _attackers: Dictionary[Unit, Array] = {}
static var _max_radius := 0.0


## Units (the one asking included) that may be within `distance` of
## `point`. May include a few further away; never misses a closer one.
static func near(tree: SceneTree, point: Vector2, distance: float) -> Array[Unit]:
	_refresh(tree)
	var out: Array[Unit] = []
	var reach := distance + MARGIN
	var low := _bucket_of(point - Vector2(reach, reach))
	var high := _bucket_of(point + Vector2(reach, reach))
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for unit: Unit in _buckets.get(Vector2i(x, y), []):
				if is_instance_valid(unit) and not unit.is_queued_for_deletion():
					out.append(unit)
	return out


## Units attacking `target` (whose current target it is), as of this frame.
static func attackers_of(target: Unit) -> Array[Unit]:
	_refresh(target.get_tree())
	var out: Array[Unit] = []
	for unit: Unit in _attackers.get(target, []):
		if is_instance_valid(unit) and not unit.is_queued_for_deletion():
			out.append(unit)
	return out


## The biggest unit radius on the map, for overlap checks.
static func max_radius(tree: SceneTree) -> float:
	_refresh(tree)
	return _max_radius


## Forces a rebuild on the next query (tests that move units by hand).
static func invalidate() -> void:
	_frame = -1


static func _refresh(tree: SceneTree) -> void:
	var frame := Engine.get_physics_frames()
	if frame == _frame and tree == _tree:
		return
	_frame = frame
	_tree = tree
	_buckets.clear()
	_attackers.clear()
	_max_radius = 0.0
	for unit: Unit in tree.get_nodes_in_group("units"):
		if unit.is_queued_for_deletion():
			continue
		var bucket := _bucket_of(unit.position)
		if not _buckets.has(bucket):
			_buckets[bucket] = []
		_buckets[bucket].append(unit)
		_max_radius = maxf(_max_radius, unit.radius())
		var target := unit.current_target()
		if target:
			if not _attackers.has(target):
				_attackers[target] = []
			_attackers[target].append(unit)


static func _bucket_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET))
