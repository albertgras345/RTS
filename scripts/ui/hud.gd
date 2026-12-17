extends CanvasLayer
## Top bar with this player's spendable resources (what is in storage), and
## the build menu at the bottom, shown only while one of our workers is
## selected.

signal build_requested(type_id: int)

## Hotkeys for the build buttons, in BuildingTypes.LIST order (WASD moves
## the camera, so the bottom row is used).
const HOTKEYS: Array[Key] = [KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M]
const PANEL_COLOUR := Color("2b2118e6")
const PANEL_BORDER := Color("6b5232")
const BUTTON_COLOUR := Color("4a3a28")
const BUTTON_HOVER := Color("5e4a33")
const BUTTON_PRESSED := Color("3a2d1f")
const TEXT_COLOUR := Color("f0e6d2")
const ICON_SIZE := 40

@onready var stock_label: Label = %Stock
@onready var bar: PanelContainer = $Bar
@onready var build_menu: PanelContainer = $BuildMenu
@onready var build_buttons: HBoxContainer = %BuildButtons


func _ready() -> void:
	bar.add_theme_stylebox_override("panel", _panel_style())
	build_menu.add_theme_stylebox_override("panel", _panel_style())
	stock_label.add_theme_color_override("font_color", TEXT_COLOUR)
	for id in BuildingTypes.LIST.size():
		build_buttons.add_child(_make_button(id))
	build_menu.hide()


## Called by the game whenever the selection changes.
func set_build_menu_visible(show_menu: bool) -> void:
	build_menu.visible = show_menu


func show_stock(stock: PackedInt32Array) -> void:
	var parts: PackedStringArray = []
	for type in ResourceNode.TYPE_NAMES.size():
		parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stock[type] if type < stock.size() else 0])
	stock_label.text = "Storage:   " + "   ".join(parts)


func _unhandled_key_input(event: InputEvent) -> void:
	if not build_menu.visible or not event.is_pressed() or event.is_echo():
		return
	var key := (event as InputEventKey).keycode
	var id := HOTKEYS.find(key)
	if id != -1 and id < BuildingTypes.LIST.size():
		build_requested.emit(id)
		get_viewport().set_input_as_handled()


func _make_button(id: int) -> Button:
	var entry: Dictionary = BuildingTypes.LIST[id]
	var size: Vector2i = entry["size"]
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(112, 84)
	button.icon = _make_icon(entry)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.text = entry["name"]
	button.tooltip_text = "%s (%dx%d)  [%s]" % [entry["name"], size.x, size.y, _hotkey_name(id)]
	button.add_theme_font_size_override("font_size", 13)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, TEXT_COLOUR)
	button.add_theme_stylebox_override("normal", _button_style(BUTTON_COLOUR))
	button.add_theme_stylebox_override("hover", _button_style(BUTTON_HOVER))
	button.add_theme_stylebox_override("pressed", _button_style(BUTTON_PRESSED))
	button.pressed.connect(func() -> void: build_requested.emit(id))

	var key := Label.new()
	key.text = _hotkey_name(id)
	key.add_theme_font_size_override("font_size", 11)
	key.add_theme_color_override("font_color", Color(TEXT_COLOUR, 0.6))
	key.position = Vector2(6, 3)
	button.add_child(key)
	return button


func _hotkey_name(id: int) -> String:
	return OS.get_keycode_string(HOTKEYS[id]) if id < HOTKEYS.size() else ""


## A small top-down picture of the building: wall ring, door gap at the
## bottom, and the floor tinted by what it holds.
func _make_icon(entry: Dictionary) -> ImageTexture:
	var image := Image.create_empty(ICON_SIZE, ICON_SIZE, false, Image.FORMAT_RGBA8)
	var floor_colour := Color("6e6253")
	var accepts: int = entry.get("accepts", -1)
	if accepts >= 0:
		floor_colour = ResourceNode.TYPE_COLOURS[accepts].lerp(Color.BLACK, 0.2)
	elif entry.has("icon_colour"):
		floor_colour = entry["icon_colour"]
	var wall := 6
	var door := 10
	image.fill_rect(Rect2i(0, 0, ICON_SIZE, ICON_SIZE), Building.WALL_COLOUR)
	image.fill_rect(Rect2i(wall, wall, ICON_SIZE - wall * 2, ICON_SIZE - wall * 2), floor_colour)
	image.fill_rect(Rect2i((ICON_SIZE - door) / 2, ICON_SIZE - wall, door, wall), Building.DOOR_COLOUR)
	return ImageTexture.create_from_image(image)


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOUR
	style.border_color = PANEL_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	return style


func _button_style(colour: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.border_color = PANEL_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(6)
	return style
