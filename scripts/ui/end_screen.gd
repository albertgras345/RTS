class_name EndScreen
extends CanvasLayer
## Shown when the match is over for this player: "You won" or "You lost"
## with Return (to the main menu) and View map. View map hides the window
## and leaves a small "Return to menu" button in the top-right corner while
## the player looks round the frozen map with the camera (WASD, wheel).

signal return_requested

var _popup: PanelContainer
var _title: Label
var _corner: Button


func _ready() -> void:
	layer = 11  # Over the pause menu.
	visible = false
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	_popup = PanelContainer.new()
	_popup.custom_minimum_size = Vector2(320, 0)
	_popup.add_theme_stylebox_override("panel", UiStyle.panel_style())
	centre.add_child(_popup)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	_popup.add_child(box)
	_title = UiStyle.label("", 32)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var back := _button("Return", return_requested.emit)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(back)
	var view := _button("View map", view_map)
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(view)

	_corner = _button("Return to menu", return_requested.emit)
	_corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 8)
	_corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_corner.hide()
	add_child(_corner)


## Opens the result window.
func show_result(won: bool) -> void:
	_title.text = "You won" if won else "You lost"
	_popup.show()
	_corner.hide()
	show()


## Closes the window to look at the map; the corner button stays.
func view_map() -> void:
	_popup.hide()
	_corner.show()


func is_reviewing() -> bool:
	return visible and _corner.visible


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 36)
	button.add_theme_stylebox_override("normal", UiStyle.block_style())
	button.add_theme_stylebox_override("hover", UiStyle.block_style(UiStyle.BUTTON_HOVER))
	button.add_theme_stylebox_override("pressed", UiStyle.block_style(UiStyle.BUTTON_PRESSED))
	button.add_theme_color_override("font_color", UiStyle.TEXT_COLOUR)
	button.pressed.connect(action)
	return button
