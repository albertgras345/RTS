class_name ResourceNode
extends Node2D
## A tree, rock, berry bush or metal vein that workers harvest. The server owns the
## amount; it is replicated so every peer can show what's left.

enum Type { WOOD, STONE, FOOD, METAL }

const TYPE_NAMES: Array[String] = ["Wood", "Stone", "Food", "Metal"]
const TYPE_COLOURS: Array[Color] = [Color("8a5a2b"), Color("9a9a9a"), Color("c0392b"), Color("4a5563")]
const START_AMOUNT: Array[int] = [150, 250, 100, 200]
const RADIUS: Array[float] = [16.0, 18.0, 12.0, 16.0]

@export var type: Type = Type.WOOD:
	set(value):
		type = value
		queue_redraw()

@export var amount: int = -1:
	set(value):
		amount = value
		queue_redraw()


func _ready() -> void:
	add_to_group("resources")
	if amount < 0:
		amount = START_AMOUNT[type]


func radius() -> float:
	return RADIUS[type]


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
	var r := radius() * 1.25
	Sprites.draw_fitted(self, SPRITES[type], Rect2(-Vector2.ONE * r, Vector2.ONE * r * 2.0))
