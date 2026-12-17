class_name SelectionOverlay
extends Node2D
## Draws the drag-to-select box above the units.

var _rect := Rect2()


func show_rect(from: Vector2, to: Vector2) -> void:
	_rect = Rect2(from, Vector2.ZERO).expand(to)
	queue_redraw()


func clear() -> void:
	_rect = Rect2()
	queue_redraw()


func _draw() -> void:
	if _rect.size == Vector2.ZERO:
		return
	draw_rect(_rect, Color(1, 1, 1, 0.12), true)
	draw_rect(_rect, Color(1, 1, 1, 0.8), false, 1.0)
