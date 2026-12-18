class_name Keeps
extends Node2D
## Finds keeps: areas a player has closed in with finished stone walls (see
## StoneWall). Runs on every peer from replicated wall state, so nothing
## about keeps is sent over the network. Draws "Keep" in each one, and a
## floor under it (floor_layer(), drawn below the buildings).
##
## A keep stays a keep while its walls are breached: only removing a wall
## (demolish, or destroying it) opens it.

## Smallest inside, in cells, that counts as a keep.
const MIN_CELLS := 16
const REFRESH := 0.5

## The Buildings node to look in. Set before adding to the tree.
var buildings: Node
## Last result of find(): see find().
var keeps: Array[Dictionary] = []
var _timer := 0.0
var _floor: Node2D


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 or buildings == null:
		return
	_timer = REFRESH
	keeps = find(buildings.get_children())
	_redraw()


## A node that draws the keeps' floors. Add it to the tree below the
## buildings (the keeps' names are drawn by this node, above them).
func floor_layer() -> Node2D:
	if _floor == null:
		_floor = Node2D.new()
		_floor.name = "KeepFloors"
		_floor.draw.connect(_draw_floors)
	return _floor


## Placeholder floor colour of a keep: a muted colour picked from where the
## keep is, so it is the same on every peer and stays while it stands.
static func floor_colour(keep: Dictionary) -> Color:
	var rect: Rect2i = keep["rect"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([rect.position, rect.size])
	return Color.from_hsv(rng.randf(), rng.randf_range(0.15, 0.35), rng.randf_range(0.45, 0.6))


func _redraw() -> void:
	queue_redraw()
	if _floor:
		_floor.queue_redraw()


## Every keep among `nodes` (buildings): one Dictionary per enclosed area
## with "owner_peer", "cells" (Array[Vector2i], the inside), "rect" (Rect2i
## around the inside) and "walls" (Array[StoneWall] that touch the inside).
static func find(nodes: Array) -> Array[Dictionary]:
	var walls_by_peer: Dictionary[int, Array] = {}
	for node in nodes:
		var wall := node as StoneWall
		if wall and wall.is_complete and not wall.is_queued_for_deletion():
			if not walls_by_peer.has(wall.owner_peer):
				walls_by_peer[wall.owner_peer] = []
			walls_by_peer[wall.owner_peer].append(wall)
	var found: Array[Dictionary] = []
	for peer: int in walls_by_peer:
		found.append_array(_find_for(peer, walls_by_peer[peer]))
	return found


static func _find_for(peer: int, walls: Array) -> Array[Dictionary]:
	var wall_at: Dictionary[Vector2i, StoneWall] = {}
	for wall: StoneWall in walls:
		for cell in wall.blocks():
			wall_at[cell] = wall
	if wall_at.is_empty():
		return []
	# Only the walls' bounding box plus a 1-cell margin matters (big maps):
	# flood the outside from that box's edge; whatever stays dry is inside.
	var map := Rect2i(wall_at.keys()[0], Vector2i.ONE)
	for cell: Vector2i in wall_at:
		map = map.expand(cell)
	map = Rect2i(map.position, map.size + Vector2i.ONE).grow(1)
	var seen: Dictionary[Vector2i, bool] = {}
	var queue: Array[Vector2i] = []
	for x in range(map.position.x, map.end.x):
		queue.append(Vector2i(x, map.position.y))
		queue.append(Vector2i(x, map.end.y - 1))
	for y in range(map.position.y, map.end.y):
		queue.append(Vector2i(map.position.x, y))
		queue.append(Vector2i(map.end.x - 1, y))
	_flood(queue, seen, wall_at, map)
	var found: Array[Dictionary] = []
	for x in range(map.position.x, map.end.x):
		for y in range(map.position.y, map.end.y):
			var start := Vector2i(x, y)
			if seen.has(start) or wall_at.has(start):
				continue
			var before := seen.size()
			var from: Array[Vector2i] = [start]
			var area := _flood(from, seen, wall_at, map)
			if seen.size() - before < MIN_CELLS:
				continue
			var rect := Rect2i(area[0], Vector2i.ONE)
			var touching: Array[StoneWall] = []
			for cell in area:
				rect = rect.merge(Rect2i(cell, Vector2i.ONE))
				for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var wall: StoneWall = wall_at.get(cell + step)
					if wall and wall not in touching:
						touching.append(wall)
			found.append({"owner_peer": peer, "cells": area, "rect": rect, "walls": touching})
	return found


## 4-way flood fill from `queue` over cells that aren't walls. Marks them
## in `seen` and returns them.
static func _flood(queue: Array[Vector2i], seen: Dictionary[Vector2i, bool],
		wall_at: Dictionary[Vector2i, StoneWall], map: Rect2i) -> Array[Vector2i]:
	var area: Array[Vector2i] = []
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		if seen.has(cell) or wall_at.has(cell) or not map.has_point(cell):
			continue
		seen[cell] = true
		area.append(cell)
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			queue.append(cell + step)
	return area


## Whether `wall` closes in one of the keeps found last time.
func is_keep_wall(wall: StoneWall) -> bool:
	for keep in keeps:
		if wall in keep["walls"]:
			return true
	return false


## Recomputes now instead of waiting for the next refresh (server checks).
func refresh() -> void:
	_timer = 0.0
	keeps = find(buildings.get_children()) if buildings else []
	_redraw()


## Placeholder art: the word "Keep" near the top of each inside.
func _draw() -> void:
	var font := ThemeDB.fallback_font
	for keep in keeps:
		var rect: Rect2i = keep["rect"]
		var area := Rect2(Vector2(rect.position) * NavGrid.CELL, Vector2(rect.size) * NavGrid.CELL)
		draw_string(font, Vector2(area.position.x, area.position.y + 16), "Keep",
				HORIZONTAL_ALIGNMENT_CENTER, area.size.x, 14, Color(1, 1, 1, 0.7))


## Placeholder floor: every inside cell in the keep's colour, with a darker
## joint every StoneWall.BLOCK cells like flagstones.
func _draw_floors() -> void:
	var cell := NavGrid.CELL
	for keep in keeps:
		var colour := floor_colour(keep)
		var joint := colour.darkened(0.25)
		for c: Vector2i in keep["cells"]:
			var rect := Rect2(Vector2(c) * cell, Vector2(cell, cell))
			_floor.draw_rect(rect, colour)
			if c.x % StoneWall.BLOCK == 0:
				_floor.draw_line(rect.position, rect.position + Vector2(0, cell), joint, 1.0)
			if c.y % StoneWall.BLOCK == 0:
				_floor.draw_line(rect.position, rect.position + Vector2(cell, 0), joint, 1.0)
