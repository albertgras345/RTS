class_name Storage
extends Building
## The central storage. Only what reaches a storage counts as the player's
## spendable stock. Carts haul goods here from the camps; workers can also
## drop a load here by hand.

signal received(peer_id: int, type: ResourceNode.Type, amount: int)

## Amount held per ResourceNode.Type. Replicated.
@export var stored := PackedInt32Array():
	set(value):
		stored = value
		queue_redraw()


## Cart states in cart_left, besides seconds left (0 or more).
const CART_OUT := -1.0   # Its cart is alive.
const CART_NONE := -2.0  # Not finished yet, no cart coming.

## For the info panel: seconds until a cart comes, or a CART_ state.
## Server writes it, replicated.
@export var cart_left := CART_NONE

## Server only: the timer for the next cart.
var _cart_timer: SceneTreeTimer = null


## Server only: a cart comes when `timer` ends.
func track_cart(timer: SceneTreeTimer) -> void:
	_cart_timer = timer


## Server only: no timer running; `state` is CART_OUT or CART_NONE.
func set_cart_state(state: float) -> void:
	_cart_timer = null
	cart_left = state


func _process(_delta: float) -> void:
	if _cart_timer == null or not multiplayer.is_server():
		return
	var left := seconds_left(_cart_timer)
	if left != cart_left:
		cart_left = left


func _ready() -> void:
	add_to_group("storages")
	if stored.size() != ResourceNode.TYPE_NAMES.size():
		var empty := PackedInt32Array()
		empty.resize(ResourceNode.TYPE_NAMES.size())
		stored = empty
	super()


## Server only.
func store(type: ResourceNode.Type, amount: int) -> void:
	if amount <= 0:
		return
	var s := stored.duplicate()
	s[type] += amount
	stored = s
	received.emit(owner_peer, type, amount)


func label() -> String:
	var text := "Storage"
	for type in stored.size():
		if stored[type] > 0:
			text += "\n%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]]
	return text
