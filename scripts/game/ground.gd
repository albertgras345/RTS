extends Node2D
## Placeholder ground: a grid. Replace with a TileMapLayer once tiles exist.

const CELL := NavGrid.CELL
const MAP_SIZE := Vector2(NavGrid.SIZE) * NavGrid.CELL


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), Color("2b3a2f"))
	var line := Color(1, 1, 1, 0.06)
	for x in range(0, int(MAP_SIZE.x) + 1, int(CELL)):
		draw_line(Vector2(x, 0), Vector2(x, MAP_SIZE.y), line)
	for y in range(0, int(MAP_SIZE.y) + 1, int(CELL)):
		draw_line(Vector2(0, y), Vector2(MAP_SIZE.x, y), line)
