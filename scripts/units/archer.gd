class_name Archer
extends Unit
## Ranged soldier: fragile and a little slower, but hits from far away.
## Damage lands when the arrow is loosed (no projectile simulation); the
## arrow flying to the target is only a visual.

const ARCHER_HP := 60
const ARCHER_DAMAGE := 7
const ARCHER_SPEED := 125.0
const ARCHER_RADIUS := 11.0
const ARCHER_RANGE := 170.0
const ARCHER_COOLDOWN := 1.2
const ARCHER_AGGRO := 210.0
const ARROW_FLIGHT_TIME := 0.25
const ARROW_LENGTH := 10.0


func max_hp() -> int:
	return ARCHER_HP


func damage() -> int:
	return ARCHER_DAMAGE


func speed() -> float:
	return ARCHER_SPEED


func radius() -> float:
	return ARCHER_RADIUS


func attack_range() -> float:
	return ARCHER_RANGE


func attack_cooldown() -> float:
	return ARCHER_COOLDOWN


func aggro_range() -> float:
	return ARCHER_AGGRO


func attack_visual_time() -> float:
	return ARROW_FLIGHT_TIME


func _draw_extra() -> void:
	# A bow on the right side marks an archer.
	var r := radius()
	draw_arc(Vector2(r * 0.15, 0), r * 0.75, -PI / 2.6, PI / 2.6, 10, Color("5b3a1e"), 2.0)
	var tip := Vector2(r * 0.15, 0) + Vector2.from_angle(PI / 2.6) * r * 0.75
	draw_line(tip, Vector2(tip.x, -tip.y), Color("f2e6c9"), 1.0)


func _draw_attack(to: Vector2, progress: float) -> void:
	# The arrow travels from the archer to where the target stood.
	var dir := to.normalized()
	var head := to * clampf(progress, 0.0, 1.0)
	draw_line(head - dir * ARROW_LENGTH, head, Color("3b2a1a"), 2.0)
	draw_line(head, head - dir.rotated(0.5) * 4.0, Color("d0d0d0"), 1.5)
	draw_line(head, head - dir.rotated(-0.5) * 4.0, Color("d0d0d0"), 1.5)
