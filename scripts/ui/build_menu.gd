extends VBoxContainer
## The build buttons. Lives inside the unit panel and is shown only while one
## of our workers is selected. Each button has a hotkey on the bottom row
## (WASD moves the camera).

signal build_requested(type_id: int)

## Hotkeys for the build buttons, in BuildingTypes.LIST order.
const HOTKEYS: Array[Key] = [KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M, KEY_COMMA, KEY_PERIOD, KEY_SLASH]
const COLUMNS := 4

@onready var buttons: GridContainer = %Buttons


func _ready() -> void:
	buttons.columns = COLUMNS
	for id in BuildingTypes.LIST.size():
		buttons.add_child(_make_button(id))


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_pressed() or event.is_echo():
		return
	var id := HOTKEYS.find((event as InputEventKey).keycode)
	if id != -1 and id < BuildingTypes.LIST.size():
		build_requested.emit(id)
		get_viewport().set_input_as_handled()


func _make_button(id: int) -> Button:
	var entry: Dictionary = BuildingTypes.LIST[id]
	var footprint: Vector2i = entry["size"]
	var button := Button.new()
	button.name = "Build%d" % id
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(130, 40)
	button.text = entry["name"]
	var emblem := Sprites.emblem_of(entry["name"])
	button.icon = Sprites.texture(emblem if emblem != "" else "icons/build")
	button.add_theme_constant_override("icon_max_width", 24)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.tooltip_text = "%s (%dx%d)  [%s]\nCost: %s" % [entry["name"], footprint.x, footprint.y,
		hotkey_name(id), Prices.text(Prices.of_building(id))]
	button.add_theme_font_size_override("font_size", 13)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, UiStyle.TEXT_COLOUR)
	button.add_theme_stylebox_override("normal", UiStyle.block_style(UiStyle.BUTTON_COLOUR))
	button.add_theme_stylebox_override("hover", UiStyle.block_style(UiStyle.BUTTON_HOVER))
	button.add_theme_stylebox_override("pressed", UiStyle.block_style(UiStyle.BUTTON_PRESSED))
	button.pressed.connect(func() -> void: build_requested.emit(id))

	var key := UiStyle.label(hotkey_name(id), 11, 0.6)
	# Top-right corner, clear of the icon.
	key.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	key.offset_left = -50.0
	key.offset_right = -4.0
	key.offset_top = 1.0
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	button.add_child(key)
	return button


static func hotkey_name(id: int) -> String:
	return OS.get_keycode_string(HOTKEYS[id]) if id < HOTKEYS.size() else ""
