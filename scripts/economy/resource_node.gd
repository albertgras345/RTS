class_name ResourceNode
extends Node2D
## A tree, rock, berry bush or metal vein that workers harvest. The server owns the
## amount; it is replicated so every peer can show what's left.
## Stone and metal are blocks: one square map tile (2 x 2 nav cells) of a
## bigger rock, placed at the tile's centre. A block is
## solid (units walk around the rock) and breaks when mined out, so workers
## dig into a rock from the outside.

enum Type { WOOD, STONE, FOOD, METAL }

const TYPE_NAMES: Array[String] = ["Wood", "Stone", "Food", "Metal"]
const TYPE_COLOURS: Array[Color] = [Color("8a5a2b"), Color("9a9a9a"), Color("c0392b"), Color("4a5563")]
const START_AMOUNT: Array[int] = [100, 60, 100, 50]
const RADIUS: Array[float] = [16.0, 12.0, 12.0, 12.0]  # Blocks: half a map tile.
const BLOCK_COLOURS: Array[Color] = [Color.WHITE, Color("8d8a84"), Color.WHITE, Color("515a68")]
const ORE_COLOUR := Color("c9a15a")

@export var type: Type = Type.WOOD:
	set(value):
		type = value
		queue_redraw()

@export var amount: int = -1:
	set(value):
		amount = value
		queue_redraw()
## What it held at the start, for "amount left of total". Replicated once.
@export var total: int = -1


func _ready() -> void:
	add_to_group("resources")
	if amount < 0:
		amount = START_AMOUNT[type]
	if total < 0:
		total = amount
	if is_block():
		_set_nav(NavGrid.Block.WALL)


func _exit_tree() -> void:
	if is_block():
		_set_nav(NavGrid.Block.OPEN)


## A zero amount per resource type (stock, cargo, costs...).
static func no_goods() -> PackedInt32Array:
	var amounts := PackedInt32Array()
	amounts.resize(TYPE_NAMES.size())
	return amounts


static func is_block_type(kind: int) -> bool:
	return kind == Type.STONE or kind == Type.METAL


func is_block() -> bool:
	return is_block_type(type)


func radius() -> float:
	return RADIUS[type]


## Top-left nav cell of the 2 x 2 cells a block covers.
func _first_cell() -> Vector2i:
	return NavGrid.cell_of(position - Vector2.ONE * NavGrid.CELL * 0.5)


## Server: a block is solid for pathfinding while it stands.
func _set_nav(kind: NavGrid.Block) -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	var nav := get_tree().get_first_node_in_group("nav_grid") as NavGrid
	if nav:
		var first := _first_cell()
		for offset: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			nav.set_block(first + offset, kind, 0)


## True if a worker can stand next to it: always for trees and bushes; for
## a block, when a side is open (the outside of a rock, or dug free).
func is_exposed() -> bool:
	if not is_block() or not is_inside_tree():
		return true
	var nav := get_tree().get_first_node_in_group("nav_grid") as NavGrid
	if nav == null:
		return true
	var first := _first_cell()
	for side: Vector2i in [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(2, 0), Vector2i(2, 1),
			Vector2i(0, -1), Vector2i(1, -1), Vector2i(0, 2), Vector2i(1, 2)]:
		if nav.is_walkable(first + side, 0):
			return true
	return false


## What a worker sent here should mine: this node, or for a block inside a
## rock the nearest exposed block of the same kind (within a few cells).
func harvest_target() -> ResourceNode:
	if is_exposed():
		return self
	var best: ResourceNode = self
	var best_dist := NavGrid.CELL * 10.0
	for node: ResourceNode in get_tree().get_nodes_in_group("resources"):
		if node.type == type and not node.is_depleted() and node.is_exposed():
			var dist := node.position.distance_to(position)
			if dist < best_dist:
				best = node
				best_dist = dist
	return best


## Server only. Removes up to `wanted` and returns how much was taken.
func take(wanted: int) -> int:
	var taken := mini(wanted, amount)
	amount -= taken
	if amount <= 0:
		queue_free()  # MultiplayerSpawner removes it on every client.
	return taken


func is_depleted() -> bool:
	return amount <= 0 or is_queued_for_deletion()


const SPRITES: Array[String] = ["resources/tree", "resources/stone", "resources/berry_bush", "resources/ore"]


func _draw() -> void:
	if is_block():
		_draw_block()
		return
	var r := radius() * 1.25
	Sprites.draw_fitted(self, SPRITES[type], Rect2(-Vector2.ONE * r, Vector2.ONE * r * 2.0))


## A square that fills its cell, so touching blocks read as one rock. It
## darkens as it is mined out.
func _draw_block() -> void:
	var half := NavGrid.CELL  # One map tile: 2 x 2 cells.
	var full := float(START_AMOUNT[type])
	var colour := BLOCK_COLOURS[type].darkened(0.35 * (1.0 - clampf(amount / full, 0.0, 1.0)))
	draw_rect(Rect2(-half, -half, half * 2.0, half * 2.0), colour)
	draw_rect(Rect2(-half, -half, half * 2.0, half * 2.0), colour.darkened(0.3), false, 1.0)
	if type == Type.METAL:
		for spot: Vector2 in [Vector2(-5, -4), Vector2(3, -6), Vector2(4, 3), Vector2(-3, 5)]:
			draw_rect(Rect2(spot - Vector2(1.5, 1.5), Vector2(3, 3)), ORE_COLOUR)
