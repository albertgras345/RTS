class_name Carcass
extends ResourceNode
## What a hunted animal leaves behind: food that workers gather like
## berries and carry to a food gatherer (quick), or that a cart hauls whole
## to a Tannery (slow and hands-off; a wolf there also gives metal). It
## doesn't rot: it stays until it is gathered.

## Animal.Species it came from (only changes how it looks).
@export var species: int = Animal.Species.DEER:
	set(value):
		species = value
		queue_redraw()


func _ready() -> void:
	type = ResourceNode.Type.FOOD
	super()


## The dead animal lying on its side.
func _draw() -> void:
	Sprites.draw_centred(self, sprite(), Vector2.ZERO)


func sprite() -> String:
	return "resources/%s_carcass" % Animal.NAMES[species].to_lower()
