class_name Unit
extends Node2D
## One unit. Only the server moves it; position is replicated to clients by
## the MultiplayerSynchronizer in unit.tscn. Placeholder art is drawn in
## _draw() until real sprites land in assets/sprites/.

const SPEED := 140.0
const RADIUS := 12.0
const TEAM_COLOURS: Array[Color] = [
	Color("4fa3e0"), Color("e0604f"), Color("6fcf5f"), Color("e0c84f"),
	Color("b06fe0"), Color("4fe0d0"), Color("e08f4f"), Color("d0d0d0"),
]

## Peer id of the player who controls this unit (1 = host).
@export var owner_peer: int = 1:
	set(value):
		owner_peer = value
		queue_redraw()

## Colour slot, assigned by the server when the player joins.
@export var team: int = 0:
	set(value):
		team = value
		queue_redraw()

## Local only: whether this player has the unit selected.
var selected := false:
	set(value):
		selected = value
		queue_redraw()

var _target := Vector2.ZERO
var _moving := false


func _ready() -> void:
	_target = position
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	if _moving:
		position = position.move_toward(_target, SPEED * delta)
		if position.is_equal_approx(_target):
			_moving = false


## Server only: order the unit to walk to a point.
func command_move(point: Vector2) -> void:
	_target = point
	_moving = true


func is_mine() -> bool:
	return owner_peer == multiplayer.get_unique_id()


func _draw() -> void:
	var colour := TEAM_COLOURS[team % TEAM_COLOURS.size()]
	draw_circle(Vector2.ZERO, RADIUS, colour)
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 24, colour.darkened(0.5), 2.0)
	if selected:
		draw_arc(Vector2.ZERO, RADIUS + 5.0, 0.0, TAU, 32, Color.WHITE, 2.0)
