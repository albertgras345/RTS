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


func label() -> String:
	var text := "Storage"
	for type in stored.size():
		if stored[type] > 0:
			text += "\n%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]]
	return text
