class_name Minimap
extends Control
## Overview of the whole (square) map, flush in the bottom-right corner:
## ground, resources, every player's buildings (squares) and units (dots)
## in their team colour, and the camera's view. Left click or drag on it to move the camera there.
## Local to each peer: it only reads the game, never changes its state.

## How often the map is redrawn, in seconds.
const REFRESH := 0.1
const GROUND := Color("2b3a2f")
const FRAME := Color("6b5232")
const VIEW := Color(1, 1, 1, 0.9)
## Resources are terrain: plain greys, darker for wood and food, lighter
## for stone and metal (ResourceNode.Type order).
const RESOURCE_GREYS: Array[Color] = [Color("1c241e"), Color("9a9a9a"), Color("4c5a4e"), Color("6e6e6e")]
## Radius of a unit's dot, in minimap px.
const UNIT_DOT := 1.5
## Wild animals: a smaller dot in one neutral colour.
const ANIMAL_DOT := 1.0
const ANIMAL := Color("c8b28a")

## Set by main.gd. The minimap draws nothing until it has a game.
var game: Node2D = null
var _timer := 0.0
## The map's terrain, one pixel per cell, built once per map.
var _terrain: ImageTexture = null
var _terrain_map: GameMap = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST  # Crisp terrain cells.
	tooltip_text = "Minimap: click or drag to move the camera"


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_timer = REFRESH
		queue_redraw()


## The whole map in world px (its size changes per match).
static func map_px() -> Vector2:
	return Vector2(NavGrid.map_size) * NavGrid.CELL


## Map position (world px) -> point on the minimap (local px).
func world_to_minimap(point: Vector2) -> Vector2:
	return point / map_px() * size


## Point on the minimap (local px) -> map position (world px), kept on the map.
func minimap_to_world(point: Vector2) -> Vector2:
	return (point / size * map_px()).clamp(Vector2.ZERO, map_px())


func _gui_input(event: InputEvent) -> void:
	var on_press: bool = event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	var on_drag: bool = event is InputEventMouseMotion \
			and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if on_press or on_drag:
		move_camera_to(minimap_to_world((event as InputEventMouse).position))
		accept_event()


func move_camera_to(world_point: Vector2) -> void:
	var camera := _camera()
	if camera:
		camera.position = world_point
		queue_redraw()


## What the minimap shows right now, as world-space data:
## {"resources": [[pos, type]], "blocks": [[pos, team]], "units": [[pos, team]],
## "buildings": [[Rect2, team]], "animals": [pos]}. Only standing wall blocks
## count, so breaches show; "buildings" is each building's whole footprint.
func markers() -> Dictionary:
	var out := {"resources": [], "blocks": [], "units": [], "buildings": [], "animals": []}
	if game == null or not is_instance_valid(game):
		return out
	for node: ResourceNode in game.get_node("Resources").get_children():
		if not node.is_depleted():
			out["resources"].append([node.position, node.type])
	for building: Building in game.get_node("Buildings").get_children():
		out["buildings"].append([Rect2(building.position, Vector2(building.size_cells) * NavGrid.CELL), building.team])
		var blocks := building.blocks()
		for i in blocks.size():
			# Unfinished buildings show their whole outline.
			if building.is_block_standing(i) or not building.is_complete:
				out["blocks"].append([building.block_centre(i), building.team])
	for unit: Unit in game.get_node("Units").get_children():
		if unit is Animal:
			out["animals"].append(unit.position)
		else:
			out["units"].append([unit.position, unit.team])
	return out


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), GROUND)
	var terrain := _terrain_texture()
	if terrain:
		draw_texture_rect(terrain, Rect2(Vector2.ZERO, size), false)
	var marks := markers()
	for entry: Array in marks["resources"]:
		var p := world_to_minimap(entry[0])
		draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), RESOURCE_GREYS[int(entry[1]) % RESOURCE_GREYS.size()])
	for entry: Array in marks["buildings"]:
		var rect: Rect2 = entry[0]
		var on_map := Rect2(world_to_minimap(rect.position), (rect.size / map_px() * size).max(Vector2(3, 3)))
		draw_rect(on_map, _team_colour(entry[1]).darkened(0.25))
	for pos: Vector2 in marks["animals"]:
		draw_circle(world_to_minimap(pos), ANIMAL_DOT, ANIMAL)
	for entry: Array in marks["units"]:
		draw_circle(world_to_minimap(entry[0]), UNIT_DOT, _team_colour(entry[1]))
	# Clipped to the map, so it never draws outside the minimap.
	var view := _view_rect().intersection(Rect2(Vector2.ZERO, map_px()))
	if view.has_area():
		draw_rect(Rect2(world_to_minimap(view.position), view.size / map_px() * size), VIEW, false, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), FRAME, false, 2.0)


## Colour of each terrain kind on the minimap (GameMap.Terrain order).
const TERRAIN_COLOURS: Array[Color] = [
	GROUND, Color("243024"), Color("3d3a2c"), Color("2f5873"), Color("5b8aa0"), Color("6d6760"),
]


func _terrain_texture() -> ImageTexture:
	var map: GameMap = game.get("map") if game and is_instance_valid(game) else null
	if map == null:
		return null
	if map != _terrain_map:
		_terrain_map = map
		var image := Image.create(map.size.x, map.size.y, false, Image.FORMAT_RGB8)
		for y in map.size.y:
			for x in map.size.x:
				image.set_pixel(x, y, TERRAIN_COLOURS[map.terrain_at(Vector2i(x, y))])
		_terrain = ImageTexture.create_from_image(image)
	return _terrain


## The part of the map the camera shows, in world px.
func _view_rect() -> Rect2:
	var camera := _camera()
	if camera == null:
		return Rect2()
	var seen := get_viewport_rect().size / camera.zoom
	return Rect2(camera.position - seen / 2.0, seen)


func _camera() -> Camera2D:
	if game == null or not is_instance_valid(game):
		return null
	return game.get_node_or_null("Camera") as Camera2D


func _team_colour(team: int) -> Color:
	return Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
