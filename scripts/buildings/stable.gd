class_name Stable
extends Building
## Breeds horses: one every BREED_TIME seconds once finished, while fewer
## than MAX_HORSES of its horses are still riderless. The game (server)
## does the spawning.

const BREED_TIME := 8.0
const MAX_HORSES := 5


## For the info panel, server writes, replicated: seconds to the next horse
## (0 when none is coming) and how many of its horses are riderless.
@export var breed_left := 0.0
@export var riderless := 0

## Server only: the breeding timer running now.
var _breed_timer: SceneTreeTimer = null
var _count_cooldown := 0.0


## Server only.
func track_breed(timer: SceneTreeTimer) -> void:
	_breed_timer = timer


## Its horses still waiting for a rider.
func count_riderless() -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group("units"):
		if unit is Horse and unit.get_meta("home", null) == self and not unit.is_queued_for_deletion():
			count += 1
	return count


func _process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	var left := seconds_left(_breed_timer) if is_working() else 0.0
	if left != breed_left:
		breed_left = left
	_count_cooldown -= delta
	if _count_cooldown <= 0.0:
		_count_cooldown = 0.25
		var count := count_riderless()
		if count != riderless:
			riderless = count


func label() -> String:
	return "Stable"


func can_rally() -> bool:
	return true
