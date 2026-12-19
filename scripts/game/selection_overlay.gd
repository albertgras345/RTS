class_name SelectionOverlay
extends Node2D
## Draws the drag-to-select box, the building placement ghost and a ring
## round what the player is inspecting, above everything else.

const INSPECT_COLOUR := Color(1.0, 0.85, 0.4, 0.9)

var _rect := Rect2()
var _ghost := Rect2()
var _ghost_ok := false
var _ghost_side := 0
## What the player clicked that isn't theirs (see Game.inspected_changed).
var inspected: Node2D = null:
	set(value):
		inspected = value
		queue_redraw()


## The inspected thing can move (animals, enemy units): follow it.
func _process(_delta: float) -> void:
	if inspected != null:
		queue_redraw()


## `door_side` is a Building.Side, or -1 for a stone wall (no ring or door).
func show_ghost(rect: Rect2, ok: bool, door_side := 0) -> void:
	_ghost = rect
	_ghost_ok = ok
	_ghost_side = door_side
	queue_redraw()


func clear_ghost() -> void:
	_ghost = Rect2()
	queue_redraw()


func show_rect(from: Vector2, to: Vector2) -> void:
	_rect = Rect2(from, Vector2.ZERO).expand(to)
	queue_redraw()


func clear() -> void:
	_rect = Rect2()
	queue_redraw()


func _draw() -> void:
	_draw_inspected()
	if _ghost.size != Vector2.ZERO:
		var colour := Color(0.3, 0.9, 0.4) if _ghost_ok else Color(0.95, 0.3, 0.25)
		draw_rect(_ghost, Color(colour, 0.25), true)
		draw_rect(_ghost, colour, false, 2.0)
	if _ghost.size != Vector2.ZERO and _ghost_side >= 0:  # -1: a stone wall, no ring or door.
		var colour := Color(0.3, 0.9, 0.4) if _ghost_ok else Color(0.95, 0.3, 0.25)
		var cell := NavGrid.CELL * Building.WALL_BLOCK
		# Wall ring and door, so you can see the shape before placing.
		draw_rect(_ghost.grow(-cell), Color(colour, 0.6), false, 1.0)
		# Middle block of each side, counted in whole blocks from the corner.
		var mid_x := floorf(roundf(_ghost.size.x / cell) / 2.0) * cell
		var mid_y := floorf(roundf(_ghost.size.y / cell) / 2.0) * cell
		var door_pos: Vector2
		match _ghost_side:  # Building.Side
			Building.Side.LEFT:
				door_pos = Vector2(_ghost.position.x, _ghost.position.y + mid_y)
			Building.Side.TOP:
				door_pos = Vector2(_ghost.position.x + mid_x, _ghost.position.y)
			Building.Side.RIGHT:
				door_pos = Vector2(_ghost.end.x - cell, _ghost.position.y + mid_y)
			_:
				door_pos = Vector2(_ghost.position.x + mid_x, _ghost.end.y - cell)
		var door := Rect2(door_pos, Vector2(cell, cell))
		draw_rect(door, Color("7a5230", 0.8), true)
	if _rect.size == Vector2.ZERO:
		return
	draw_rect(_rect, Color(1, 1, 1, 0.12), true)
	draw_rect(_rect, Color(1, 1, 1, 0.8), false, 1.0)


func _draw_inspected() -> void:
	if inspected == null or not is_instance_valid(inspected):
		return
	if inspected is Building:
		var building := inspected as Building
		draw_rect(Rect2(building.position, Vector2(building.size_cells) * NavGrid.CELL), INSPECT_COLOUR, false, 2.0)
		return
	var radius := GoodsPile.RADIUS
	if inspected is Unit:
		radius = (inspected as Unit).radius()
	elif inspected is ResourceNode:
		radius = (inspected as ResourceNode).radius()
	draw_arc(inspected.position, radius + 4.0, 0.0, TAU, 32, INSPECT_COLOUR, 2.0)
