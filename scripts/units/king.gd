class_name King
extends Unit
## The player's king: a troop who must survive. When he dies his player has
## lost (Game.defeat). Tougher than a troop, drawn with a crown, and he
## doesn't count towards the troop cap. Each player starts with one.

const KING_HP := 200
const CROWN_COLOUR := Color("f2c94c")
const CROWN_OUTLINE := Color("6b4e12")


func max_hp() -> int:
	return KING_HP


## Armour ring and shield as any troop, plus a small crown on top.
func _draw_extra() -> void:
	super()
	var top := -radius()
	var crown := PackedVector2Array([
		Vector2(-6, top + 2), Vector2(-6, top - 3), Vector2(-3, top), Vector2(0, top - 5),
		Vector2(3, top), Vector2(6, top - 3), Vector2(6, top + 2),
	])
	draw_colored_polygon(crown, CROWN_COLOUR)
	crown.append(crown[0])
	draw_polyline(crown, CROWN_OUTLINE, 1.0)
