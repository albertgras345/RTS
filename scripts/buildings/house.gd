class_name House
extends Producer
## Home of a few villagers (see BuildingTypes). Drawn with a pitched roof.

const ROOF_COLOUR := Color("8c4a2f")


func _draw_contents(inner: Rect2) -> void:
	if not is_complete:
		return
	var roof := inner.grow(-4.0)
	draw_rect(roof, ROOF_COLOUR)
	draw_line(Vector2(roof.position.x, roof.get_center().y), Vector2(roof.end.x, roof.get_center().y), ROOF_COLOUR.darkened(0.35), 2.0)
	draw_rect(roof, ROOF_COLOUR.darkened(0.35), false, 1.5)
