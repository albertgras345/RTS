class_name Barracks
extends Producer
## Trains troops (see BuildingTypes). Drawn with a sandy yard and weapon racks.

const FLOOR_COLOUR := Color("a08a5c")
const RACK_COLOUR := Color("5a4630")
const BLADE_COLOUR := Color("c9ced6")


func _draw_contents(inner: Rect2) -> void:
	if not is_complete:
		return
	draw_rect(inner.grow(-2.0), FLOOR_COLOUR)
	# Two racks along the back wall, each with three weapons.
	for rack in 2:
		var x := inner.position.x + inner.size.x * (0.25 + 0.5 * rack)
		var y := inner.position.y + 8.0
		draw_line(Vector2(x - 14.0, y + 10.0), Vector2(x + 14.0, y + 10.0), RACK_COLOUR, 3.0)
		for i in 3:
			var wx := x - 10.0 + i * 10.0
			draw_line(Vector2(wx, y), Vector2(wx, y + 16.0), BLADE_COLOUR, 2.0)
