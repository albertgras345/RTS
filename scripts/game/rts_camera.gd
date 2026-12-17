extends Camera2D
## Pans with WASD / arrow keys, zooms with the mouse wheel.

const PAN_SPEED := 600.0
const ZOOM_STEP := 0.1
const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.0


func _process(delta: float) -> void:
	var dir := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	position += dir * PAN_SPEED * delta / zoom.x


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var z := zoom.x
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			z += ZOOM_STEP
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			z -= ZOOM_STEP
		z = clampf(z, ZOOM_MIN, ZOOM_MAX)
		zoom = Vector2(z, z)
