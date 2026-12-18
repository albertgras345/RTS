class_name StoneWall
extends Building
## A straight stone wall made of square blocks, each BLOCK x BLOCK cells,
## dragged out to 1..MAX_BLOCKS blocks. Unlike other buildings it has no
## inside and no door of its own.
##
## Walls sit on a block grid (cells with even x and y start a block), so
## the blocks of walls that meet line up.
##
## Each block is one piece: its cells share hp, rise together when built
## and fall together when broken. Selecting a wall selects the block that
## was clicked (selected_block); the wall menu and Delete act on that block.
##
## Walls may touch each other and other buildings. When they close a ring,
## the area inside becomes a keep (see Keeps). Clicking a block of any
## wall, keep or not, offers a "Door" button that turns it into a door.
##
## The base class still keeps hp and "standing" per cell: blocks() lists
## the cells block by block, so cells 4k..4k+3 are block k.

## Cells per side of a block.
const BLOCK := 4
const CELLS_PER_BLOCK := BLOCK * BLOCK
## Wall thickness in cells: one block.
const THICKNESS := BLOCK
const MAX_BLOCKS := 12
## Blocks used for the ghost before the drag starts.
const DEFAULT_BLOCKS := 2
## hp of one block (every cell of it holds this much).
const STONE_HP := 1200
const KEEP_DOOR_HP := 600
const STONE_COLOUR := Color("a39d93")

## 1 where the cell is part of a keep door, same order as blocks().
## Replicated.
@export var door_cells := PackedByteArray():
	set(value):
		door_cells = value
		_sync_nav(PackedByteArray())  # Doors change who can pass.
		queue_redraw()

## Local only: the block this player selected, or -1.
var selected_block := -1:
	set(value):
		selected_block = value
		queue_redraw()


func _ready() -> void:
	if door_cells.size() != size_cells.x * size_cells.y:
		var none := PackedByteArray()
		none.resize(size_cells.x * size_cells.y)
		door_cells = none
	super._ready()


## Cell `cell` snapped down to the block grid.
static func snap(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(cell.x / float(BLOCK)), floori(cell.y / float(BLOCK))) * BLOCK


## Footprint of a wall dragged from cell `from` to cell `to`: straight along
## the longer axis, one block thick, 1..MAX_BLOCKS blocks long, on the
## block grid.
static func drag_rect(from: Vector2i, to: Vector2i) -> Rect2i:
	@warning_ignore("integer_division")
	var a := snap(from) / BLOCK
	@warning_ignore("integer_division")
	var b := snap(to) / BLOCK
	var d := b - a
	if absi(d.x) >= absi(d.y):
		var across := mini(absi(d.x) + 1, MAX_BLOCKS)
		var x := a.x if d.x >= 0 else a.x - across + 1
		return Rect2i(Vector2i(x, a.y) * BLOCK, Vector2i(across, 1) * BLOCK)
	var count := mini(absi(d.y) + 1, MAX_BLOCKS)
	var y := a.y if d.y >= 0 else a.y - count + 1
	return Rect2i(Vector2i(a.x, y) * BLOCK, Vector2i(1, count) * BLOCK)


## Shortens `rect` at either end while that end's block overlaps one of
## `taken` (our walls), so a drag that starts or ends on a wall joins it
## instead of being refused. Returns an empty rect if nothing is left.
static func trim(rect: Rect2i, taken: Array[Rect2i]) -> Rect2i:
	var step := Vector2i(BLOCK, 0) if rect.size.x >= rect.size.y else Vector2i(0, BLOCK)
	var square := Vector2i(BLOCK, BLOCK)
	while _length_of(rect) > 0 and _hits(Rect2i(rect.position, square), taken):
		rect = Rect2i(rect.position + step, rect.size - step)
	while _length_of(rect) > 0 and _hits(Rect2i(rect.end - square, square), taken):
		rect = Rect2i(rect.position, rect.size - step)
	return rect if _length_of(rect) > 0 else Rect2i()


## True if a wall may stand at `rect`: on the block grid, one block thick,
## 1..MAX_BLOCKS blocks long.
static func is_valid_rect(rect: Rect2i) -> bool:
	var length := maxi(rect.size.x, rect.size.y)
	return snap(rect.position) == rect.position and mini(rect.size.x, rect.size.y) == THICKNESS \
			and length % BLOCK == 0 and length >= BLOCK and length <= MAX_BLOCKS * BLOCK


static func _length_of(rect: Rect2i) -> int:
	return maxi(rect.size.x, rect.size.y) if mini(rect.size.x, rect.size.y) > 0 else 0


static func _hits(rect: Rect2i, taken: Array[Rect2i]) -> bool:
	for other in taken:
		if other.intersects(rect):
			return true
	return false


func is_horizontal() -> bool:
	return size_cells.x >= size_cells.y


## Number of blocks.
func block_count() -> int:
	@warning_ignore("integer_division")
	return maxi(size_cells.x, size_cells.y) / BLOCK


## The block that cell index `index` belongs to.
func block_of(index: int) -> int:
	@warning_ignore("integer_division")
	return index / CELLS_PER_BLOCK


## Cell indices of block `block`.
func cells_of(block: int) -> Array[int]:
	var out: Array[int] = []
	for i in range(block * CELLS_PER_BLOCK, (block + 1) * CELLS_PER_BLOCK):
		out.append(i)
	return out


## Top-left of block `block`, local to the wall, in pixels.
func block_rect(block: int) -> Rect2:
	var offset := Vector2(block * BLOCK, 0) if is_horizontal() else Vector2(0, block * BLOCK)
	return Rect2(offset * NavGrid.CELL, Vector2.ONE * BLOCK * NavGrid.CELL)


## Block under `point` (clamped to the wall).
func block_index_at(point: Vector2) -> int:
	var offset := NavGrid.cell_of(point) - origin_cell()
	@warning_ignore("integer_division")
	return clampi((offset.x if is_horizontal() else offset.y) / BLOCK, 0, block_count() - 1)


## World centre of block `block`.
func block_world_centre(block: int) -> Vector2:
	return position + block_rect(block).get_center()


func is_door(index: int) -> bool:
	return index >= 0 and index < door_cells.size() and door_cells[index] == 1


func is_door_block(block: int) -> bool:
	return is_door(block * CELLS_PER_BLOCK)


func max_hp_of(index: int) -> int:
	return KEEP_DOOR_HP if is_door(index) else STONE_HP


func has_door() -> bool:
	return door_cells.has(1)


## hp of block `block` (its cells share it).
func hp_of_block(block: int) -> int:
	var i := block * CELLS_PER_BLOCK
	return block_hp[i] if i < block_hp.size() else 0


## Whether the block under `point` could become a door: not one yet.
func can_add_door_at(point: Vector2) -> bool:
	return not is_door_block(block_index_at(point))


## Server only: turns the block under `point` into a keep door. It keeps
## its state (a broken block stays broken) but never holds more than a
## door's hp. Returns false if it already is one.
func add_door_at(point: Vector2) -> bool:
	if not can_add_door_at(point):
		return false
	var doors := door_cells.duplicate()
	var hp := block_hp.duplicate()
	for i in cells_of(block_index_at(point)):
		doors[i] = 1
		hp[i] = mini(hp[i], KEEP_DOOR_HP)
	block_hp = hp
	door_cells = doors
	return true


## Damage to one cell hits its whole block.
func damage_block(index: int, amount: int) -> void:
	if not can_be_hit(index):
		return
	if not is_complete and block_hp[index] == 0:
		index = _most_built_block()  # Hit whatever has been built.
	var hp := block_hp.duplicate()
	var up := standing.duplicate()
	for i in cells_of(block_of(index)):
		hp[i] = maxi(hp[i] - amount, 0)
		if hp[i] == 0:
			up[i] = 0
	block_hp = hp
	if up != standing:
		standing = up
	var gone := fallen_fraction() >= DESTROYED_AT if is_complete else _total_hp() == 0
	if gone:
		destroyed.emit()
		queue_free()


## Work on one cell goes to its whole block, which rises as one: so the
## last block of a ring can be finished from outside.
func work_block(index: int, amount: int) -> bool:
	var cells := cells_of(block_of(index))
	var hp := block_hp.duplicate()
	for i in cells:
		hp[i] = mini(hp[i] + amount, max_hp_of(i))
	block_hp = hp
	if hp[index] < max_hp_of(index):
		return false
	if standing[index] == 0:
		var up := standing.duplicate()
		for i in cells:
			up[i] = 1
		standing = up
		for i in cells:
			_evict(_blocks[i])
		if not is_complete and not up.has(0):
			is_complete = true
			completed.emit()
	return true


## What is left of this wall without block `block`: one Dictionary per
## remaining stretch, with "rect" (Rect2i footprint) and "block_hp",
## "standing", "door_cells" (cell arrays in blocks() order) and
## "is_complete".
func pieces_without(block: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for run: Vector2i in [Vector2i(0, block), Vector2i(block + 1, block_count())]:
		if run.y <= run.x:
			continue
		var count := run.y - run.x
		var start := origin_cell() + (Vector2i(run.x * BLOCK, 0) if is_horizontal() else Vector2i(0, run.x * BLOCK))
		var size := Vector2i(count * BLOCK, BLOCK) if is_horizontal() else Vector2i(BLOCK, count * BLOCK)
		var from := run.x * CELLS_PER_BLOCK
		var to := run.y * CELLS_PER_BLOCK
		var up := standing.slice(from, to)
		out.append({
			"rect": Rect2i(start, size),
			"block_hp": block_hp.slice(from, to),
			"standing": up,
			"door_cells": door_cells.slice(from, to),
			"is_complete": is_complete or not up.has(0),
		})
	return out


func _build_block_list() -> void:
	_blocks.clear()
	var o := origin_cell()
	for k in block_count():
		var corner := o + (Vector2i(k * BLOCK, 0) if is_horizontal() else Vector2i(0, k * BLOCK))
		for y in BLOCK:
			for x in BLOCK:
				_blocks.append(corner + Vector2i(x, y))
	_door_index = -1


func label() -> String:
	return "Stone wall"


## blocks() lists single cells here; this class groups them (see BLOCK).
func _span() -> int:
	return 1


## One stone sprite per block (a keep door: the building door, scaled up),
## rubble where a block fell, an outline for blueprint blocks.
func _draw() -> void:
	var team_colour := Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
	for k in block_count():
		var rect := block_rect(k)
		var i := k * CELLS_PER_BLOCK
		var hp := block_hp[i] if i < block_hp.size() else 0
		var max_hp := max_hp_of(i)
		var door := is_door(i)
		var colour := DOOR_COLOUR if door else STONE_COLOUR
		if not is_block_standing(i):
			if is_complete:
				for p: Vector2 in [Vector2(10, 14), Vector2(30, 9), Vector2(20, 30), Vector2(37, 36), Vector2(8, 38)]:
					draw_circle(rect.position + p, 4.0, STONE_COLOUR.darkened(0.4))
			else:
				draw_rect(rect.grow(-2), Color(team_colour, 0.5), false, 1.0)
			if hp > 0:
				var fill := rect.size.y * hp / max_hp
				draw_rect(Rect2(rect.position + Vector2(1, rect.size.y - fill), Vector2(rect.size.x - 2, fill)),
						Color(colour, 0.7))
			continue
		if door:
			draw_rect(rect, STONE_COLOUR.darkened(0.2))
			Sprites.draw_in_rect(self, "tiles/wood_door", rect)
		else:
			Sprites.draw_in_rect(self, "tiles/stone_wall", rect)
		draw_rect(rect, Color(team_colour, 0.6), false, 1.0)
		if hp < max_hp:
			var ratio := float(hp) / max_hp
			draw_rect(Rect2(rect.position + Vector2(3, 3), Vector2((rect.size.x - 6) * ratio, 4)),
					Color("e0604f") if ratio < 0.35 else Color("e0c84f"))
	var whole := Rect2(Vector2.ZERO, Vector2(size_cells) * NavGrid.CELL)
	draw_rect(whole, team_colour.darkened(0.2), false, 2.0)
	if not selected:
		return
	draw_rect(whole.grow(2.0), Color(1, 1, 1, 0.35), false, 1.0)
	var picked := block_rect(clampi(selected_block, 0, block_count() - 1))
	draw_rect(picked.grow(3.0), Color.WHITE, false, 2.0)
	if demolish_progress > 0.0:
		draw_rect(Rect2(picked.position + Vector2(0, -10), Vector2(picked.size.x * demolish_progress, 5)),
				Color("e0604f"))
		Sprites.draw_fitted(self, "icons/demolish", Rect2(picked.position + Vector2(-16, -14), Vector2(12, 12)))
