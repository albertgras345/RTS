class_name Camp
extends Building
## A gathering camp for one resource type (lumber camp, quarry, mine, food
## gatherer). Workers drop what they collect inside it, and it stays here
## until a cart hauls it to the storage. Whoever gets inside can
## take it: that's how stealing works.

const ANY := -1
## Takes nothing from workers (a Tannery: carts bring it carcasses).
const NONE := -2
const KIND_NAMES: Array[String] = ["Lumber camp", "Quarry", "Food gatherer", "Mine"]

## The ResourceNode.Type this camp takes, ANY or NONE.
@export var accepts: int = ANY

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


func accepts_type(type: ResourceNode.Type) -> bool:
	return accepts == ANY or accepts == type


## Server only.
func store(type: ResourceNode.Type, amount: int) -> void:
	var s := stored.duplicate()
	s[type] += amount
	stored = s


## Server only. Removes up to `amount` of `type`, returns how much.
func take(type: ResourceNode.Type, amount: int) -> int:
	var taken := mini(amount, stored[type])
	if taken > 0:
		var s := stored.duplicate()
		s[type] -= taken
		stored = s
	return taken


const NAMES: Array[String] = ["Lumber camp", "Quarry", "Food gatherer", "Mine"]


func label() -> String:
	var text: String = NAMES[accepts] if accepts >= 0 and accepts < NAMES.size() else "Camp"
	for type in stored.size():
		if stored[type] > 0:
			text += "\n%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]]
	return text


func total() -> int:
	var sum := 0
	for amount in stored:
		sum += amount
	return sum
