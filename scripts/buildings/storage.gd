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


func _draw_contents(inner: Rect2) -> void:
	if not is_complete:
		return
	# One heap per resource, in its own corner of the floor, growing with
	# the amount stored.
	var half := inner.size / 2.0
	for type in stored.size():
		if stored[type] <= 0:
			continue
		var corner := inner.position + Vector2(type % 2, type / 2) * half
		var size := clampf(6.0 + stored[type] / 8.0, 6.0, minf(half.x, half.y) - 6.0)
		var rect := Rect2(corner + (half - Vector2(size, size)) / 2.0, Vector2(size, size))
		draw_rect(rect, ResourceNode.TYPE_COLOURS[type])
		draw_rect(rect, ResourceNode.TYPE_COLOURS[type].darkened(0.4), false, 1.5)
