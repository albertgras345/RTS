class_name SelectionOverlay
extends Node2D
## Draws the drag-to-select box and the building placement ghost above
## everything else.

var _rect := Rect2()
var _ghost := Rect2()
var _ghost_ok := false


func show_ghost(rect: Rect2, ok: bool) -> void:
	_ghost = rect
	_ghost_ok = ok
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
	if _ghost.size != Vector2.ZERO:
		var colour := Color(0.3, 0.9, 0.4) if _ghost_ok else Color(0.95, 0.3, 0.25)
		draw_rect(_ghost, Color(colour, 0.25), true)
		draw_rect(_ghost, colour, false, 2.0)
		var cell := NavGrid.CELL
		# Wall ring and door, so you can see the shape before placing.
		draw_rect(_ghost.grow(-cell), Color(colour, 0.6), false, 1.0)
		var columns := int(round(_ghost.size.x / cell))
		var door := Rect2(Vector2(_ghost.position.x + (columns / 2) * cell, _ghost.end.y - cell), Vector2(cell, cell))
		draw_rect(door, Color("7a5230", 0.8), true)
	if _rect.size == Vector2.ZERO:
		return
	draw_rect(_rect, Color(1, 1, 1, 0.12), true)
	draw_rect(_rect, Color(1, 1, 1, 0.8), false, 1.0)
