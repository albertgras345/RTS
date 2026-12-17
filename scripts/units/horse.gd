class_name Horse
extends Unit
## A riderless horse, bred in a stable. It can't fight and never starts or
## answers a fight; enemies can kill it. A troop mounts it with a right
## click on the horse: the horse is used up and the troop rides from then on
## (Unit.mounted).

const HORSE_HP := 60
const HORSE_RADIUS := 11.0
const HORSE_SPEED := 170.0


func max_hp() -> int:
	return HORSE_HP


func damage() -> int:
	return 0


func speed() -> float:
	return HORSE_SPEED


func radius() -> float:
	return HORSE_RADIUS


func can_equip() -> bool:
	return false


func auto_aggro() -> bool:
	return false


func retaliates() -> bool:
	return false


## Placeholder until sprites: a plain circle with the word on it.
func _draw_extra() -> void:
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-HORSE_RADIUS, 4.0), "horse", HORIZONTAL_ALIGNMENT_CENTER, HORSE_RADIUS * 2.0, 9)
