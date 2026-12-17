class_name GoodsPile
extends Node2D
## Goods left on the ground when a storage or camp is removed or destroyed.
## Anyone's cart can pick them up (right click it, or an idle cart nearby
## takes it on its own). Gone once empty.

const RADIUS := 14.0
## An idle cart only fetches piles this close to its storage.
const AUTO_PICKUP_RANGE := 600.0

## Amount per ResourceNode.Type. Replicated.
@export var stored := PackedInt32Array():
	set(value):
		stored = value
		queue_redraw()


func _ready() -> void:
	add_to_group("piles")
	if stored.size() != ResourceNode.TYPE_NAMES.size():
		var empty := PackedInt32Array()
		empty.resize(ResourceNode.TYPE_NAMES.size())
		stored = empty


func total() -> int:
	var sum := 0
	for amount in stored:
		sum += amount
	return sum


func centre() -> Vector2:
	return position


## Where a cart has to be to load from it (carts treat it like a camp).
func interior_rect() -> Rect2:
	return Rect2(position - Vector2.ONE * RADIUS * 1.5, Vector2.ONE * RADIUS * 3.0)


## Server only. Removes up to `amount` of `type`, returns how much; the
## pile goes away once empty.
func take(type: ResourceNode.Type, amount: int) -> int:
	var taken := mini(amount, stored[type])
	if taken > 0:
		var s := stored.duplicate()
		s[type] -= taken
		stored = s
	if total() == 0:
		queue_free()
	return taken


## Placeholder art until sprites: a plain box with what it holds written.
func _draw() -> void:
	draw_rect(Rect2(-Vector2.ONE * RADIUS, Vector2.ONE * RADIUS * 2.0), Color(0.3, 0.25, 0.2), true)
	draw_rect(Rect2(-Vector2.ONE * RADIUS, Vector2.ONE * RADIUS * 2.0), Color.WHITE, false, 1.0)
	var font := ThemeDB.fallback_font
	var y := -RADIUS - 4.0
	for type in stored.size():
		if stored[type] > 0:
			draw_string(font, Vector2(-40.0, y), "%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]],
					HORIZONTAL_ALIGNMENT_CENTER, 80.0, 10)
			y -= 11.0
