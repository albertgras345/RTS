class_name Building
extends Node2D
## A walled enclosure: a rectangle of wall blocks with one door in the middle
## of the bottom wall. Own units walk in and out through the door; enemies
## have to break the door (weaker) or a wall block first. Each block has its
## own hp; a broken block can be walked through by anyone.
##
## The node sits at the top-left corner of its first cell. Blocks are listed
## clockwise from the top-left corner, so every peer builds the same list.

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

## hp per block, same order as blocks(). Replicated.
@export var block_hp := PackedInt32Array():
	set(value):
		var old := block_hp
		block_hp = value
		_sync_nav(old)
		queue_redraw()

var _blocks: Array[Vector2i] = []
var _door_index := -1


func _ready() -> void:
	add_to_group("buildings")
	_build_block_list()
	if block_hp.size() != _blocks.size():
		var hp := PackedInt32Array()
		for i in _blocks.size():
			hp.append(DOOR_HP if i == _door_index else WALL_HP)
		block_hp = hp
	else:
		_sync_nav(PackedInt32Array())


func _exit_tree() -> void:
	var nav := _nav()
	if nav:
		for cell in _blocks:
			nav.set_block(cell, NavGrid.Block.OPEN, owner_peer)


## Cell of this building's top-left corner.
func origin_cell() -> Vector2i:
	return NavGrid.cell_of(position + Vector2.ONE)


func blocks() -> Array[Vector2i]:
	return _blocks


func door_index() -> int:
	return _door_index


func is_door(index: int) -> bool:
	return index == _door_index


func block_centre(index: int) -> Vector2:
	return NavGrid.centre_of(_blocks[index])


func is_block_standing(index: int) -> bool:
	return index >= 0 and index < block_hp.size() and block_hp[index] > 0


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
## changed, so damage that doesn't break a block costs nothing.
func _sync_nav(old: PackedInt32Array) -> void:
	var nav := _nav()
	if nav == null or _blocks.is_empty():
		return
	for i in _blocks.size():
		var standing := i < block_hp.size() and block_hp[i] > 0
		var was_standing := i < old.size() and old[i] > 0
		if standing == was_standing and old.size() == block_hp.size():
			continue
		var kind := NavGrid.Block.OPEN
		if standing:
			kind = NavGrid.Block.DOOR if i == _door_index else NavGrid.Block.WALL
		nav.set_block(_blocks[i], kind, owner_peer)


func _nav() -> NavGrid:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("nav_grid") as NavGrid


func _draw() -> void:
	var cell := NavGrid.CELL
	var team_colour := Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
	# Floor.
	var inner := Rect2(Vector2.ONE * cell, Vector2(size_cells - Vector2i(2, 2)) * cell)
	draw_rect(inner, Color(0.45, 0.38, 0.28, 0.35))
	var o := origin_cell()
	for i in _blocks.size():
		var rect := Rect2(Vector2(_blocks[i] - o) * cell, Vector2(cell, cell))
		var hp := block_hp[i] if i < block_hp.size() else 0
		if hp <= 0:
			# Rubble.
			for p: Vector2 in [Vector2(6, 8), Vector2(15, 5), Vector2(10, 16), Vector2(18, 17)]:
				draw_circle(rect.position + p, 2.5, WALL_COLOUR.darkened(0.3))
			continue
		var door := i == _door_index
		draw_rect(rect.grow(-1), DOOR_COLOUR if door else WALL_COLOUR)
		draw_rect(rect.grow(-1), team_colour.darkened(0.2), false, 2.0)
		if door:
			draw_line(rect.get_center() + Vector2(0, -8), rect.get_center() + Vector2(0, 8), Color("4f361f"), 2.0)
		var max_hp := DOOR_HP if door else WALL_HP
		if hp < max_hp:
			var ratio := float(hp) / max_hp
			draw_rect(Rect2(rect.position + Vector2(2, -5), Vector2((cell - 4) * ratio, 3)),
					Color("e0604f") if ratio < 0.35 else Color("e0c84f"))
	_draw_contents(inner)


## Hook for subclasses (e.g. Camp shows what it holds).
func _draw_contents(_inner: Rect2) -> void:
	pass
