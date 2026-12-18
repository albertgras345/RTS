class_name Storage
extends Building
## The central storage. Only what reaches a storage counts as the player's
## spendable stock. Carts haul goods here from the camps; workers can also
## drop a load here by hand.

signal received(peer_id: int, type: ResourceNode.Type, amount: int)
## Goods left the storage (a cart took them to the forge).
signal taken(peer_id: int, type: ResourceNode.Type, amount: int)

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

## Most carts a storage keeps: its free one plus the ones bought.
const MAX_CARTS := 5

## Carts living here (free and bought). Server writes it, replicated.
@export var cart_count := 0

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
	if not multiplayer.is_server():
		return
	var count := count_carts()
	if count != cart_count:
		cart_count = count
	if _cart_timer == null:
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


## Server only: carts whose home this is.
func count_carts() -> int:
	var count := 0
	for cart: Cart in get_tree().get_nodes_in_group("carts"):
		if cart.home == self and cart.hp > 0 and not cart.is_queued_for_deletion():
			count += 1
	return count


## True if another cart can be bought here.
func can_buy_cart() -> bool:
	return is_working() and cart_count < MAX_CARTS


## Server only.
func store(type: ResourceNode.Type, amount: int) -> void:
	if amount <= 0:
		return
	var s := stored.duplicate()
	s[type] += amount
	stored = s
	received.emit(owner_peer, type, amount)


## Server only: removes up to `amount` of `type`, returns how much. The
## stock goes down with it.
func take(type: ResourceNode.Type, amount: int) -> int:
	var removed := mini(amount, stored[type])
	if removed <= 0:
		return 0
	var s := stored.duplicate()
	s[type] -= removed
	stored = s
	taken.emit(owner_peer, type, removed)
	return removed


func label() -> String:
	var text := "Storage"
	for type in stored.size():
		if stored[type] > 0:
			text += "\n%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]]
	return text
