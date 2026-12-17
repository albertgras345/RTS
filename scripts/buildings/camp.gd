class_name Camp
extends Building
## A gathering camp. Workers drop what they collect inside it, and it stays
## here until a cart hauls it to the storage (next PR). Whoever gets inside
## can take it: that's how stealing works.

## Amount held per ResourceNode.Type. Replicated.
@export var stored := PackedInt32Array():
	set(value):
		stored = value
		queue_redraw()


func _ready() -> void:
	add_to_group("camps")
	if stored.size() != ResourceNode.TYPE_NAMES.size():
		var empty := PackedInt32Array()
		empty.resize(ResourceNode.TYPE_NAMES.size())
		stored = empty
	super()


## Server only.
func store(type: ResourceNode.Type, amount: int) -> void:
	var s := stored.duplicate()
	s[type] += amount
	stored = s


func total() -> int:
	var sum := 0
	for amount in stored:
		sum += amount
	return sum


func _draw_contents(inner: Rect2) -> void:
	# A small heap per resource type, growing with the amount.
	var slot := inner.size.x / ResourceNode.TYPE_NAMES.size()
	for type in stored.size():
		if stored[type] <= 0:
			continue
		var size := clampf(4.0 + stored[type] / 10.0, 4.0, minf(slot, inner.size.y) - 4.0)
		var centre := inner.position + Vector2(slot * (type + 0.5), inner.size.y - size / 2.0 - 2.0)
		draw_rect(Rect2(centre - Vector2(size, size) / 2.0, Vector2(size, size)), ResourceNode.TYPE_COLOURS[type])
