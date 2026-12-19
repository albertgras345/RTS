extends Camera2D
## Pans with WASD / arrow keys (the camera_* input actions), zooms with the
## mouse wheel. A key the command card is using doesn't pan.

const PAN_SPEED := 600.0
const ZOOM_STEP := 0.1
const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.0

## Set by main.gd: true for a physical key something else is using now.
var is_key_claimed: Callable = func(_key: Key) -> bool: return false


func _process(delta: float) -> void:
	var dir := Vector2(_held(&"camera_right") - _held(&"camera_left"), _held(&"camera_down") - _held(&"camera_up"))
	position += dir.normalized() * PAN_SPEED * delta / zoom.x


## 1 while a key bound to `action` is held and not claimed, else 0.
func _held(action: StringName) -> float:
	for event in InputMap.action_get_events(action):
		var key := event as InputEventKey
		if key and Input.is_physical_key_pressed(key.physical_keycode) and not is_key_claimed.call(key.physical_keycode):
			return 1.0
	return 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var z := zoom.x
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			z += ZOOM_STEP
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			z -= ZOOM_STEP
		z = clampf(z, ZOOM_MIN, ZOOM_MAX)
		zoom = Vector2(z, z)
