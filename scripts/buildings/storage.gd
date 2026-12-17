class_name Storage
extends Building
## The central storage. Only what reaches a storage counts as the player's
## spendable stock. Carts (next PR) haul goods here from the camps.


func _ready() -> void:
	add_to_group("storages")
	super()


func _draw_contents(inner: Rect2) -> void:
	if not is_complete:
		return
	# Crates.
	for i in 3:
		var crate := Rect2(inner.position + Vector2(8 + i * 22, 8), Vector2(16, 16))
		draw_rect(crate, Color("9b6b3a"))
		draw_rect(crate, Color("5b3a1e"), false, 1.5)
