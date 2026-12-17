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


func _draw() -> void:
	var r := radius()
	match type:
		Type.WOOD:
			draw_circle(Vector2(0, 4), r * 0.35, Color("5b3a1e"))
			draw_circle(Vector2(0, -4), r, Color("2e6b34"))
			draw_circle(Vector2(-4, -8), r * 0.55, Color("3c8a44"))
		Type.STONE:
			var pts := PackedVector2Array()
			for i in 7:
				var a := TAU * i / 7.0
				pts.append(Vector2(cos(a), sin(a)) * r * (0.8 + 0.2 * float(i % 2)))
			draw_colored_polygon(pts, Color("8c8c8c"))
			draw_polyline(pts + PackedVector2Array([pts[0]]), Color("5c5c5c"), 2.0)
		Type.FOOD:
			draw_circle(Vector2.ZERO, r, Color("3d7a3a"))
			for p: Vector2 in [Vector2(-5, -3), Vector2(4, -5), Vector2(0, 4), Vector2(6, 3)]:
				draw_circle(p, 2.5, Color("c0392b"))
		Type.METAL:
			# Dark outcrop with rusty ore streaks.
			var pts := PackedVector2Array()
			for i in 6:
				var a := TAU * i / 6.0 + 0.3
				pts.append(Vector2(cos(a), sin(a)) * r * (0.75 + 0.25 * float(i % 2)))
			draw_colored_polygon(pts, Color("3b3f46"))
			draw_polyline(pts + PackedVector2Array([pts[0]]), Color("23262b"), 2.0)
			for p: Vector2 in [Vector2(-5, -2), Vector2(3, -6), Vector2(4, 4), Vector2(-2, 6)]:
				draw_line(p, p + Vector2(4, 2), Color("b5652e"), 2.0)
