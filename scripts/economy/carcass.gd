class_name Carcass
extends ResourceNode
## What a hunted deer or boar leaves behind: food that workers gather like
## berries and carry to a food gatherer. It rots: the server takes
## ROT_AMOUNT away every ROT_INTERVAL seconds until nothing is left.

const ROT_INTERVAL := 3.0
const ROT_AMOUNT := 1

## Animal.Species it came from (only changes how it looks).
@export var species: int = Animal.Species.DEER:
	set(value):
		species = value
		queue_redraw()

var _rot_timer := ROT_INTERVAL


func _ready() -> void:
	type = ResourceNode.Type.FOOD
	super()


func _process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or is_depleted():
		return
	_rot_timer -= delta
	if _rot_timer <= 0.0:
		_rot_timer += ROT_INTERVAL
		take(ROT_AMOUNT)


## Placeholder: the animal lying on its side, darker as it rots away.
func _draw() -> void:
	var r := radius()
	var colour: Color = Animal.COLOURS[species % Animal.COLOURS.size()].darkened(0.25)
	draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.2))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, r * 0.95, colour)
	draw_set_transform(Vector2.ZERO)
	draw_line(Vector2(-r * 0.5, 0), Vector2(r * 0.5, 0), Color("8b1e1e"), 2.0)
