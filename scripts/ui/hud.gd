extends CanvasLayer
## Top bar with this player's spendable resources (what is in storage), and
## the build menu at the bottom, shown only while one of our workers is
## selected.

signal build_requested(type_id: int)

## Hotkeys for the build buttons, in BuildingTypes.LIST order (WASD moves
## the camera, so the bottom row is used).
const HOTKEYS: Array[Key] = [KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M, KEY_COMMA, KEY_PERIOD, KEY_SLASH]
const PANEL_COLOUR := Color("2b2118e6")
const PANEL_BORDER := Color("6b5232")
const BUTTON_COLOUR := Color("4a3a28")
const BUTTON_HOVER := Color("5e4a33")
const BUTTON_PRESSED := Color("3a2d1f")
const TEXT_COLOUR := Color("f0e6d2")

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


var _pop_text := ""
var _stock_text := "Storage:   Wood 0   Stone 0   Food 0   Metal 0"


func show_pop(workers: int, worker_cap: int, troops: int, troop_cap: int) -> void:
	_pop_text = "Workers %d/%d   Troops %d/%d" % [workers, worker_cap, troops, troop_cap]
	stock_label.text = _stock_text + "      " + _pop_text


func show_stock(stock: PackedInt32Array) -> void:
	var parts: PackedStringArray = []
	for type in ResourceNode.TYPE_NAMES.size():
		parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stock[type] if type < stock.size() else 0])
	_stock_text = "Storage:   " + "   ".join(parts)
	stock_label.text = _stock_text + ("      " + _pop_text if _pop_text else "")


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
	button.custom_minimum_size = Vector2(100, 44)
	button.text = entry["name"]
	button.tooltip_text = "%s (%dx%d)  [%s]\nCost: %s" % [entry["name"], size.x, size.y,
		_hotkey_name(id), Prices.text(Prices.of_building(id))]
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
