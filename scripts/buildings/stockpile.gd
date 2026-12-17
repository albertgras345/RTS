class_name Stockpile
extends Node2D
## A player's drop-off point. Workers bring what they gather here.
## Later: carts haul from stockpiles to a central warehouse.

const SIZE := Vector2(48, 40)
## Workers deposit when their centre is this close to the stockpile's edge.
const REACH := 14.0

@export var owner_peer: int = 1:
	set(value):
		owner_peer = value
		queue_redraw()

@export var team: int = 0:
	set(value):
		team = value
		queue_redraw()


func _ready() -> void:
	add_to_group("stockpiles")


func radius() -> float:
	return SIZE.x / 2.0


func is_in_reach(point: Vector2) -> bool:
	var rect := Rect2(position - SIZE / 2.0, SIZE).grow(REACH)
	return rect.has_point(point)


func _draw() -> void:
	var rect := Rect2(-SIZE / 2.0, SIZE)
	draw_rect(rect, Color("6b4a2b"))
	# Planks.
	for y in range(int(rect.position.y) + 8, int(rect.end.y), 8):
		draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), Color("4f361f"), 1.0)
	draw_rect(rect, Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()], false, 3.0)
