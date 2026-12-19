class_name Building
extends Node2D
## A walled enclosure: a rectangle of wall blocks with one door in the middle
## of one wall (the bottom by default; `door_side` turns it). Own units walk in and out through the door; enemies
## have to break the door (weaker) or a wall block first.
##
## Every block has hp and a "standing" flag. A block that isn't standing
## (not built yet, or broken) can be walked through by anyone. Workers raise
## a block's hp until it reaches its max, and then it stands. Damage lowers
## hp; at 0 the block falls and needs rebuilding.
##
## Damage: with half its blocks down a finished building stops working
## (is_working() is false until repaired); with 80% down it is destroyed.
## An unfinished one can be hit too, and is destroyed when nothing of it is
## left (a blueprint nobody started falls at the first hit).
##
## The node sits at the top-left corner of its first cell. Each wall block
## is WALL_BLOCK x WALL_BLOCK cells; blocks() gives each block's top-left cell,
## listed clockwise from the top-left corner, so every peer builds the same
## list.

signal completed
## Server only: emitted just before the building is freed for damage.
signal destroyed

## Which wall the door is in.
enum Side { BOTTOM, LEFT, TOP, RIGHT }
## Fraction of blocks down at which it stops working, and is destroyed.
const BROKEN_AT := 0.5
const DESTROYED_AT := 0.8

## Cells per side of a wall block.
const WALL_BLOCK := 2
const WALL_HP := 300
const DOOR_HP := 120
const WALL_COLOUR := Color("8d8478")
const DOOR_COLOUR := Color("7a5230")

@export var owner_peer: int = 1:
	set(value):
		owner_peer = value
		queue_redraw()

@export var team: int = 0:
	set(value):
		team = value
		queue_redraw()

## Outer size in cells, walls included: whole blocks, at least 3 x 3 blocks.
@export var size_cells := Vector2i(12, 10)

## The wall the door is in (Side). Set before it enters the tree.
@export var door_side := 0

## Server, before adding to the tree: false places a blueprint that workers
## must build; true (default, used by tests) places it already finished.
var start_complete := true
## Its BuildingTypes.LIST index (set by BuildingTypes.instantiate, server
## side; -1 for a building made another way).
var type_id := -1

## Local only: whether this player has the building selected.
var selected := false:
	set(value):
		selected = value
		queue_redraw()
## Local only: 0..1 while the player holds Delete to demolish it.
var demolish_progress := 0.0:
	set(value):
		demolish_progress = value
		queue_redraw()

## hp per block, same order as blocks(). Replicated.
@export var block_hp := PackedInt32Array():
	set(value):
		block_hp = value
		queue_redraw()

## 1 where the block stands, same order as blocks(). Replicated.
@export var standing := PackedByteArray():
	set(value):
		var old := standing
		standing = value
		_sync_nav(old)
		queue_redraw()

## Where units made here walk to once they appear, in world coordinates;
## Vector2.INF for none. Only used when can_rally() is true. Set by the
## server (Game.request_rally), replicated so the owner sees the marker.
@export var rally_point := Vector2.INF:
	set(value):
		rally_point = value
		queue_redraw()

## True once every block has stood at least once. Only then does the
## building do its job (camps accept goods, storage spawns its cart...).
@export var is_complete := false:
	set(value):
		is_complete = value
		queue_redraw()

var _blocks: Array[Vector2i] = []
var _door_index := -1


func _ready() -> void:
	add_to_group("buildings")
	_build_block_list()
	if block_hp.size() != _blocks.size():
		var hp := PackedInt32Array()
		var up := PackedByteArray()
		for i in _blocks.size():
			hp.append(max_hp_of(i) if start_complete else 0)
			up.append(1 if start_complete else 0)
		block_hp = hp
		standing = up
		is_complete = start_complete
	else:
		_sync_nav(PackedByteArray())


func _exit_tree() -> void:
	var nav := _nav()
	if nav:
		for i in _blocks.size():
			for cell in block_cells(i):
				nav.set_block(cell, NavGrid.Block.OPEN, owner_peer)
		# A stone wall split in two (one block demolished) is replaced by
		# new walls on the same cells, which may have entered first.
		for other: Building in get_tree().get_nodes_in_group("buildings"):
			if other != self and other.footprint().intersects(footprint()):
				other._sync_nav(PackedByteArray())


## Cell of this building's top-left corner.
func origin_cell() -> Vector2i:
	return NavGrid.cell_of(position + Vector2.ONE)


func footprint() -> Rect2i:
	return Rect2i(origin_cell(), size_cells)


func blocks() -> Array[Vector2i]:
	return _blocks


## Cells per side of one entry of blocks(). StoneWall lists single cells.
func _span() -> int:
	return WALL_BLOCK


## Every cell that block `index` covers.
func block_cells(index: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var span := _span()
	for y in span:
		for x in span:
			out.append(_blocks[index] + Vector2i(x, y))
	return out


func door_index() -> int:
	return _door_index


func is_door(index: int) -> bool:
	return index == _door_index


func max_hp_of(index: int) -> int:
	return DOOR_HP if index == _door_index else WALL_HP


func block_centre(index: int) -> Vector2:
	return (Vector2(_blocks[index]) + Vector2.ONE * _span() / 2.0) * NavGrid.CELL


func is_block_standing(index: int) -> bool:
	return index >= 0 and index < standing.size() and standing[index] == 1


## Whether an enemy can hit this block: a standing one, or any block of an
## unfinished building.
func can_be_hit(index: int) -> bool:
	if is_queued_for_deletion() or index < 0 or index >= _blocks.size():
		return false
	return not is_complete or is_block_standing(index)


## Share of blocks that are down, 0..1.
func fallen_fraction() -> float:
	if standing.is_empty():
		return 0.0
	return float(standing.count(0)) / standing.size()


## A finished building with less than half its blocks down does its job.
func is_working() -> bool:
	return is_complete and fallen_fraction() < BROKEN_AT and not is_queued_for_deletion()


## The working building of `peer_id` in `group` nearest `from` that also
## passes `accept` (a func(Building) -> bool), or null.
static func nearest_working(tree: SceneTree, group: StringName, peer_id: int, from: Vector2,
		accept := Callable()) -> Building:
	var best: Building = null
	var best_dist := INF
	for building: Building in tree.get_nodes_in_group(group):
		if building.owner_peer != peer_id or not building.is_working() \
				or (accept.is_valid() and not accept.call(building)):
			continue
		var dist := from.distance_squared_to(building.centre())
		if dist < best_dist:
			best = building
			best_dist = dist
	return best


## True if any block is missing or damaged, so workers have something to do.
func needs_work() -> bool:
	return next_block_to_work(centre()) != -1


## Nearest block to `from` that isn't standing or is damaged, or -1.
func next_block_to_work(from: Vector2) -> int:
	var best := -1
	var best_dist := INF
	for i in mini(_blocks.size(), standing.size()):
		if standing[i] == 1 and block_hp[i] >= max_hp_of(i):
			continue
		var dist := from.distance_squared_to(block_centre(i))
		if dist < best_dist:
			best = i
			best_dist = dist
	return best


## Interior (inside the walls) in world space.
func interior_rect() -> Rect2:
	var wall := _span() * NavGrid.CELL
	return Rect2(position + Vector2.ONE * wall, Vector2(size_cells) * NavGrid.CELL - Vector2.ONE * wall * 2.0)


func centre() -> Vector2:
	return position + Vector2(size_cells) * NavGrid.CELL / 2.0


## Index of the block covering `point`, or -1.
func block_at(point: Vector2) -> int:
	var cell := NavGrid.cell_of(point)
	var span := Vector2i.ONE * _span()
	for i in _blocks.size():
		if Rect2i(_blocks[i], span).has_point(cell):
			return i
	return -1


## Server only.
func damage_block(index: int, amount: int) -> void:
	if not can_be_hit(index):
		return
	if not is_complete and block_hp[index] == 0:
		index = _most_built_block()  # Hit whatever has been built.
	var hp := block_hp.duplicate()
	hp[index] = maxi(hp[index] - amount, 0)
	block_hp = hp
	if hp[index] == 0 and standing[index] == 1:
		var up := standing.duplicate()
		up[index] = 0
		standing = up
	var gone := fallen_fraction() >= DESTROYED_AT if is_complete else _total_hp() == 0
	if gone:
		destroyed.emit()
		queue_free()


## Sum of every block's max hp.
func max_total_hp() -> int:
	var sum := 0
	for i in _blocks.size():
		sum += max_hp_of(i)
	return sum


## Seconds left on a server timer, rounded to 0.1 s so the replicated value
## changes at most ten times a second. 0 for no timer.
static func seconds_left(timer: SceneTreeTimer) -> float:
	return snappedf(timer.time_left, 0.1) if timer != null and timer.time_left > 0.0 else 0.0


## Sum of every block's hp.
func total_hp() -> int:
	return _total_hp()


func _total_hp() -> int:
	var sum := 0
	for value in block_hp:
		sum += value
	return sum


func _most_built_block() -> int:
	var best := 0
	for i in block_hp.size():
		if block_hp[i] > block_hp[best]:
			best = i
	return best


## Server only: add build/repair work to a block. Returns true once the
## block stands at full hp.
func work_block(index: int, amount: int) -> bool:
	var hp := block_hp.duplicate()
	hp[index] = mini(hp[index] + amount, max_hp_of(index))
	block_hp = hp
	if hp[index] < max_hp_of(index):
		return false
	if standing[index] == 0:
		var up := standing.duplicate()
		up[index] = 1
		standing = up
		for cell in block_cells(index):
			_evict(cell)
		if not is_complete and not up.has(0):
			is_complete = true
			completed.emit()
	return true


## Move any unit standing in a cell that just became a wall to a free
## neighbour cell, so nobody gets stuck inside a block.
func _evict(cell: Vector2i) -> void:
	var nav := _nav()
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if NavGrid.cell_of(unit.position) != cell:
			continue
		for offset: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0),
				Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			if nav == null or nav.is_walkable(cell + offset, unit.owner_peer):
				unit.position = NavGrid.centre_of(cell + offset)
				break


func _build_block_list() -> void:
	_blocks.clear()
	var o := origin_cell()
	# Counted in blocks, then turned into cells.
	@warning_ignore_start("integer_division")
	var w := size_cells.x / WALL_BLOCK
	var h := size_cells.y / WALL_BLOCK
	var mid := Vector2i(w / 2, h / 2)  # Door block in the middle of its side.
	@warning_ignore_restore("integer_division")
	var ring: Array[Vector2i] = []
	for x in w:                       # top, left to right
		ring.append(Vector2i(x, 0))
	for y in range(1, h):             # right, top to bottom
		ring.append(Vector2i(w - 1, y))
	for x in range(w - 2, -1, -1):    # bottom, right to left
		ring.append(Vector2i(x, h - 1))
	for y in range(h - 2, 0, -1):     # left, bottom to top
		ring.append(Vector2i(0, y))
	var door: Vector2i
	match door_side:
		Side.LEFT:
			door = Vector2i(0, mid.y)
		Side.TOP:
			door = Vector2i(mid.x, 0)
		Side.RIGHT:
			door = Vector2i(w - 1, mid.y)
		_:
			door = Vector2i(mid.x, h - 1)
	_door_index = ring.find(door)
	for block in ring:
		_blocks.append(o + block * WALL_BLOCK)


## Tell the nav grid which blocks are solid. Only touches blocks whose state
## changed.
func _sync_nav(old: PackedByteArray) -> void:
	var nav := _nav()
	if nav == null or _blocks.is_empty():
		return
	for i in mini(_blocks.size(), standing.size()):
		var up := standing[i] == 1
		var was_up := i < old.size() and old[i] == 1
		if up == was_up and old.size() == standing.size():
			continue
		var kind := NavGrid.Block.OPEN
		if up:
			kind = NavGrid.Block.DOOR if is_door(i) else NavGrid.Block.WALL
		for cell in block_cells(i):
			nav.set_block(cell, kind, owner_peer)


func _nav() -> NavGrid:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("nav_grid") as NavGrid


func _draw() -> void:
	var cell := NavGrid.CELL * WALL_BLOCK  # One wall block.
	var team_colour := Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
	@warning_ignore("integer_division")
	var blocks_size := size_cells / WALL_BLOCK
	var inner := Rect2(Vector2.ONE * cell, Vector2(blocks_size - Vector2i(2, 2)) * cell)
	var floor_tint := Color(1, 1, 1, 0.45 if is_complete else 0.15)
	for x in range(1, blocks_size.x - 1):
		for y in range(1, blocks_size.y - 1):
			Sprites.draw_in_rect(self, "tiles/wood_floor", Rect2(Vector2(x, y) * cell, Vector2(cell, cell)),
					Color.WHITE, floor_tint)
	var o := origin_cell()
	for i in _blocks.size():
		var rect := Rect2(Vector2(_blocks[i] - o) * NavGrid.CELL, Vector2(cell, cell))
		var hp := block_hp[i] if i < block_hp.size() else 0
		var max_hp := max_hp_of(i)
		var door := i == _door_index
		var colour := DOOR_COLOUR if door else WALL_COLOUR
		if not is_block_standing(i):
			if is_complete:
				# Rubble.
				for p: Vector2 in [Vector2(6, 8), Vector2(15, 5), Vector2(10, 16), Vector2(18, 17)]:
					draw_circle(rect.position + p, 2.5, WALL_COLOUR.darkened(0.3))
			else:
				# Blueprint outline.
				draw_rect(rect.grow(-2), Color(team_colour, 0.5), false, 1.0)
			if hp > 0:
				# Being (re)built: fills from the bottom up.
				var fill := rect.size.y * hp / max_hp
				draw_rect(Rect2(rect.position + Vector2(1, rect.size.y - fill), Vector2(rect.size.x - 2, fill)),
						Color(colour, 0.7))
			continue
		Sprites.draw_in_rect(self, "tiles/wood_door" if door else "tiles/wood_wall", rect)
		draw_rect(rect, Color(team_colour, 0.6), false, 1.0)
		if hp < max_hp:
			var ratio := float(hp) / max_hp
			draw_rect(Rect2(rect.position + Vector2(2, -5), Vector2((cell - 4) * ratio, 3)),
					Color("e0604f") if ratio < 0.35 else Color("e0c84f"))
	_draw_label(inner)
	var whole := Rect2(Vector2.ZERO, Vector2(size_cells) * NavGrid.CELL)
	if selected:
		draw_rect(whole.grow(3.0), Color.WHITE, false, 2.0)
		_draw_rally()
	if demolish_progress > 0.0:
		draw_rect(Rect2(whole.position + Vector2(0, -10), Vector2(whole.size.x * demolish_progress, 5)), Color("e0604f"))
		Sprites.draw_fitted(self, "icons/demolish", Rect2(whole.position + Vector2(-16, -14), Vector2(12, 12)))


## The building's emblem in the middle, with its name (and what it holds)
## written under it.
func _draw_label(inner: Rect2) -> void:
	var font := ThemeDB.fallback_font
	var text := label()
	if is_complete and not is_working():
		text += "\n(broken)"
	var lines := text.split("\n")
	var size := 13
	var height := font.get_height(size)
	var y := inner.get_center().y - height * lines.size() / 2.0 + font.get_ascent(size)
	var emblem := Sprites.emblem_of(lines[0])
	if emblem != "":
		var side := minf(40.0, minf(inner.size.x, inner.size.y) - height * lines.size())
		if side >= 16.0:
			y += side / 2.0
			var box := Rect2(inner.get_center() - Vector2(side / 2.0, side / 2.0 + height * lines.size() / 2.0),
					Vector2(side, side))
			Sprites.draw_fitted(self, emblem, box, Color.WHITE, Color(1, 1, 1, 1.0 if is_complete else 0.5))
	for line in lines:
		draw_string(font, Vector2(inner.position.x, y), line, HORIZONTAL_ALIGNMENT_CENTER,
				inner.size.x, size, Color.WHITE if is_complete else Color(1, 1, 1, 0.5))
		y += height


## A line from the centre to the rally point, and a team flag there. Only
## while selected, so only its owner sees it.
func _draw_rally() -> void:
	if not can_rally() or rally_point == Vector2.INF:
		return
	var target := to_local(rally_point)
	draw_line(to_local(centre()), target, Color(1, 1, 1, 0.6), 1.0)
	var team_colour := Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
	Sprites.draw_fitted(self, "icons/rally", Rect2(target + Vector2(-4, -22), Vector2(22, 22)), team_colour)


## Whether a right click with this building selected sets its rally point
## (buildings that make units).
func can_rally() -> bool:
	return false


## Text shown on the building. Subclasses add what they hold.
func label() -> String:
	return "Building"
