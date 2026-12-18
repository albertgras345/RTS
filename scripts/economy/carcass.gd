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


## The dead animal lying on its side; it darkens as it rots away.
func _draw() -> void:
	var left := clampf(float(amount) / maxi(Animal.FOOD[species], 1), 0.0, 1.0)
	var tint := Color(0.6, 0.55, 0.5).lerp(Color.WHITE, left)
	Sprites.draw_centred(self, sprite(), Vector2.ZERO, 0.0, Color.WHITE, 1.0, tint)


func sprite() -> String:
	return "resources/%s_carcass" % Animal.NAMES[species].to_lower()
