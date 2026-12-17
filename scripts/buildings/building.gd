class_name Building
extends Node2D
## A walled enclosure: a rectangle of wall blocks with one door in the middle
## of the bottom wall. Own units walk in and out through the door; enemies
## have to break the door (weaker) or a wall block first.
##
## Every block has hp and a "standing" flag. A block that isn't standing
## (not built yet, or broken) can be walked through by anyone. Workers raise
## a block's hp until it reaches its max, and then it stands. Damage lowers
## hp; at 0 the block falls and needs rebuilding.
##
## The node sits at the top-left corner of its first cell. Blocks are listed
## clockwise from the top-left corner, so every peer builds the same list.

signal completed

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

## Outer size in cells, walls included. Minimum 3 x 3.
@export var size_cells := Vector2i(6, 5)

## Server, before adding to the tree: false places a blueprint that workers
## must build; true (default, used by tests) places it already finished.
var start_complete := true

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
		for cell in _blocks:
			nav.set_block(cell, NavGrid.Block.OPEN, owner_peer)


## Cell of this building's top-left corner.
func origin_cell() -> Vector2i:
	return NavGrid.cell_of(position + Vector2.ONE)


func footprint() -> Rect2i:
	return Rect2i(origin_cell(), size_cells)


func blocks() -> Array[Vector2i]:
	return _blocks


func door_index() -> int:
	return _door_index


func is_door(index: int) -> bool:
	return index == _door_index


func max_hp_of(index: int) -> int:
	return DOOR_HP if index == _door_index else WALL_HP


func block_centre(index: int) -> Vector2:
	return NavGrid.centre_of(_blocks[index])


func is_block_standing(index: int) -> bool:
	return index >= 0 and index < standing.size() and standing[index] == 1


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
	return Rect2(position + Vector2.ONE * NavGrid.CELL, Vector2(size_cells - Vector2i(2, 2)) * NavGrid.CELL)


func centre() -> Vector2:
	return position + Vector2(size_cells) * NavGrid.CELL / 2.0


## Index of the block covering `point`, or -1.
func block_at(point: Vector2) -> int:
	return _blocks.find(NavGrid.cell_of(point))


## Server only.
func damage_block(index: int, amount: int) -> void:
	if not is_block_standing(index):
		return
	var hp := block_hp.duplicate()
	hp[index] = maxi(hp[index] - amount, 0)
	block_hp = hp
	if hp[index] == 0:
		var up := standing.duplicate()
		up[index] = 0
		standing = up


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
		_evict(_blocks[index])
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
	var w := size_cells.x
	var h := size_cells.y
	for x in w:                       # top, left to right
		_blocks.append(o + Vector2i(x, 0))
	for y in range(1, h):             # right, top to bottom
		_blocks.append(o + Vector2i(w - 1, y))
	for x in range(w - 2, -1, -1):    # bottom, right to left
		_blocks.append(o + Vector2i(x, h - 1))
	for y in range(h - 2, 0, -1):     # left, bottom to top
		_blocks.append(o + Vector2i(0, y))
	_door_index = _blocks.find(o + Vector2i(w / 2, h - 1))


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
			kind = NavGrid.Block.DOOR if i == _door_index else NavGrid.Block.WALL
		nav.set_block(_blocks[i], kind, owner_peer)


func _nav() -> NavGrid:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("nav_grid") as NavGrid


func _draw() -> void:
	var cell := NavGrid.CELL
	var team_colour := Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
	var inner := Rect2(Vector2.ONE * cell, Vector2(size_cells - Vector2i(2, 2)) * cell)
	draw_rect(inner, Color(0.45, 0.38, 0.28, 0.35 if is_complete else 0.15))
	var o := origin_cell()
	for i in _blocks.size():
		var rect := Rect2(Vector2(_blocks[i] - o) * cell, Vector2(cell, cell))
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
		draw_rect(rect.grow(-1), colour)
		draw_rect(rect.grow(-1), team_colour.darkened(0.2), false, 2.0)
		if door:
			draw_line(rect.get_center() + Vector2(0, -8), rect.get_center() + Vector2(0, 8), Color("4f361f"), 2.0)
		if hp < max_hp:
			var ratio := float(hp) / max_hp
			draw_rect(Rect2(rect.position + Vector2(2, -5), Vector2((cell - 4) * ratio, 3)),
					Color("e0604f") if ratio < 0.35 else Color("e0c84f"))
	_draw_label(inner)
	var whole := Rect2(Vector2.ZERO, Vector2(size_cells) * cell)
	if selected:
		draw_rect(whole.grow(3.0), Color.WHITE, false, 2.0)
	if demolish_progress > 0.0:
		draw_rect(Rect2(whole.position + Vector2(0, -10), Vector2(whole.size.x * demolish_progress, 5)), Color("e0604f"))


## Placeholder art until sprites: just the building's name (and what it
## holds) written in the middle.
func _draw_label(inner: Rect2) -> void:
	var font := ThemeDB.fallback_font
	var lines := label().split("\n")
	var size := 13
	var height := font.get_height(size)
	var y := inner.get_center().y - height * lines.size() / 2.0 + font.get_ascent(size)
	for line in lines:
		draw_string(font, Vector2(inner.position.x, y), line, HORIZONTAL_ALIGNMENT_CENTER,
				inner.size.x, size, Color.WHITE if is_complete else Color(1, 1, 1, 0.5))
		y += height


## Text shown on the building. Subclasses add what they hold.
func label() -> String:
	return "Building"
