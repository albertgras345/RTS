extends Node2D
## The ground: grass tiles over the whole map.

const CELL := NavGrid.CELL
const MAP_SIZE := Vector2(NavGrid.SIZE) * NavGrid.CELL
## World size of one grass tile (four cells).
const TILE := CELL * 4.0


func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


func _draw() -> void:
	var grass := Sprites.texture("terrain/grass")
	if grass == null:
		draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), Color("2b3a2f"))
		return
	# Tiled: the texture repeats every TILE world pixels.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * TILE / grass.get_width())
	draw_texture_rect(grass, Rect2(Vector2.ZERO, MAP_SIZE * grass.get_width() / TILE), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
