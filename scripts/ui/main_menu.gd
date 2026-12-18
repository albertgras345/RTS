extends CanvasLayer
## First screen: Play (goes to the host/join lobby), Unit designer and
## Exit game.
## Placeholder look until real art.

signal play_requested
signal designer_requested


func _ready() -> void:
	layer = 20
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.12, 0.11, 0.1)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(260, 0)
	box.add_theme_constant_override("separation", 14)
	centre.add_child(box)
	var title := Label.new()
	title.text = "RTS Game"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	box.add_child(title)
	box.add_child(_button("Play", func() -> void: play_requested.emit()))
	box.add_child(_button("Unit designer", func() -> void: designer_requested.emit()))
	box.add_child(_button("Exit game", func() -> void: get_tree().quit()))


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 44)
	button.pressed.connect(action)
	return button
