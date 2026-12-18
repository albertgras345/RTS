extends Node2D
## The ground: grass tiles over the whole map, then the map's terrain
## (GameMap): dark grass and dirt patches, water, fords and rock.

## Terrain is drawn per map tile (GameMap.TILE_CELLS cells).
const CELL := NavGrid.CELL * GameMap.TILE_CELLS
## World size of one grass texture repeat (four map tiles).
const TILE := CELL * 4.0
const WATER := Color("2f5873")
const FORD := Color("5b8aa0")
const ROCK := Color("6d6458")
const TEXTURES := {
	GameMap.Terrain.DARK_GRASS: "terrain/dark_grass",
	GameMap.Terrain.DIRT: "terrain/dirt",
}

## Set by Game when the map is generated. Null: plain grass.
var map: GameMap = null:
	set(value):
		map = value
		queue_redraw()


func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


func _draw() -> void:
	var map_px := Vector2(NavGrid.map_size) * NavGrid.CELL
	var grass := Sprites.texture("terrain/grass")
	if grass == null:
		draw_rect(Rect2(Vector2.ZERO, map_px), Color("2b3a2f"))
	else:
		# Tiled: the texture repeats every TILE world pixels.
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * TILE / grass.get_width())
		draw_texture_rect(grass, Rect2(Vector2.ZERO, map_px * grass.get_width() / TILE), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if map == null:
		return
	for y in map.size.y:
		for x in map.size.x:
			var cell := Vector2i(x, y)
			var kind := map.terrain_at(cell)
			if kind != GameMap.Terrain.GRASS:
				_draw_cell(cell, kind)


func _draw_cell(cell: Vector2i, kind: GameMap.Terrain) -> void:
	var rect := Rect2(Vector2(cell) * CELL, Vector2.ONE * CELL)
	match kind:
		GameMap.Terrain.WATER:
			draw_rect(rect, WATER)
		GameMap.Terrain.FORD:
			draw_rect(rect, FORD)
		GameMap.Terrain.ROCK:
			# Flat, with a little shade per cell, so it doesn't read as a wall.
			var shade := float((cell.x * 7 + cell.y * 13) % 5) * 0.03
			draw_rect(rect, ROCK.darkened(shade))
		_:
			var texture := Sprites.texture(TEXTURES[kind])
			if texture == null:
				draw_rect(rect, Color("3a3226") if kind == GameMap.Terrain.DIRT else Color("22301f"))
				return
			# The part of the texture this cell covers, so patches line up
			# with the TILE grid like the grass.
			var part := Vector2(texture.get_size()) / 4.0
			var source := Rect2(Vector2(cell.x % 4, cell.y % 4) * part, part)
			draw_texture_rect_region(texture, rect, source)
