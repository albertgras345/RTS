class_name Tannery
extends Camp
## Takes whole carcasses that carts bring in and slowly turns them into
## goods: a wolf gives food and metal (hide, teeth and bone for the smiths),
## a deer or boar only food. Carcasses wait in a queue of QUEUE_SIZE and the
## front one is drained a little every DRAIN_EVERY seconds. What comes out
## sits here like in a camp until a cart takes it to the storage.
## Workers can still butcher a carcass on the spot (quick food); hauling it
## here is the slow, hands-off way, and the only way to get metal from wolves.

## Carcasses held at once, counting the one being worked.
const QUEUE_SIZE := 5
## Seconds per drain step (times DebugSettings.timer_scale).
const DRAIN_EVERY := 1.0
## Carcass amount used up per step.
const DRAIN_AMOUNT := 2
## What one step gives, per Animal.Species, in ResourceNode.Type order
## [wood, stone, food, metal].
const YIELD: Array = [[0, 0, 2, 0], [0, 0, 2, 0], [0, 0, 1, 1]]

## Carcasses waiting, front first, flattened as [species, amount, species,
## amount, ...]. Replicated.
@export var queue := PackedInt32Array():
	set(value):
		queue = value
		queue_redraw()

var _drain_timer := 0.0


func _ready() -> void:
	accepts = NONE
	super()


## Carcasses in the queue.
func queued() -> int:
	@warning_ignore("integer_division")
	return queue.size() / 2


func has_room() -> bool:
	return queued() < QUEUE_SIZE


## Server only. Puts a carcass at the back of the queue; false if full.
func add_carcass(species: int, amount: int) -> bool:
	if not has_room() or amount <= 0:
		return false
	var q := queue.duplicate()
	q.append(species)
	q.append(amount)
	queue = q
	return true


func _process(delta: float) -> void:
	if not multiplayer.is_server() or queue.is_empty() or not is_working():
		return
	_drain_timer += delta
	var step := DRAIN_EVERY * DebugSettings.timer_scale
	while _drain_timer >= step and not queue.is_empty():
		_drain_timer -= step
		_drain()
	if queue.is_empty():
		_drain_timer = 0.0


## One step on the front carcass.
func _drain() -> void:
	var q := queue.duplicate()
	var species := q[0]
	var used := mini(DRAIN_AMOUNT, q[1])
	q[1] -= used
	if q[1] <= 0:
		q = q.slice(2)
	queue = q
	var gives: Array = YIELD[clampi(species, 0, YIELD.size() - 1)]
	var s := stored.duplicate()
	for type in mini(gives.size(), s.size()):
		# Scaled down when the last bit of a carcass is less than a full step.
		s[type] += gives[type] * used / DRAIN_AMOUNT
	stored = s


## "Wolf 40, Deer 100", front first, or "none".
func queue_text() -> String:
	var parts: PackedStringArray = []
	for i in queued():
		parts.append("%s %d" % [Animal.NAMES[queue[i * 2]], queue[i * 2 + 1]])
	return ", ".join(parts) if not parts.is_empty() else "none"


func label() -> String:
	var text := "Tannery\nCarcasses %d / %d" % [queued(), QUEUE_SIZE]
	for type in stored.size():
		if stored[type] > 0:
			text += "\n%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]]
	return text
