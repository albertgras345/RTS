class_name CommandCard
extends PanelContainer
## The command card: a 4 x 3 grid of buttons, bottom right next to the
## minimap, with what the selection can do (see Commands). Each slot has a
## fixed key, row by row Q W E R / A S D F / Z X C V. A category opens its
## own page on the same grid; Esc goes back one level. A new selection
## goes back to the top page.
##
## While a slot is filled its key belongs to the card, so W A S D only pan
## the camera when their slot is empty (the arrow keys always pan).
##
## Local only: it reads the selection and sends requests.

const COLUMNS := 4
const KEYS: Array[Key] = [KEY_Q, KEY_W, KEY_E, KEY_R, KEY_A, KEY_S, KEY_D, KEY_F, KEY_Z, KEY_X, KEY_C, KEY_V]
const BUTTON_SIZE := Vector2(74, 58)
const ICON_SIZE := 30
## Seconds between selection reads (it also refreshes on every press).
const REFRESH_INTERVAL := 0.1
## Distance from the bottom-right corner: clear of the minimap.
const MARGIN := Vector2(220, 10)

## The game node (selection, placement, requests). Set by main.gd.
var game: Node = null

## Names of the categories opened from the top page, in order.
var _path: PackedStringArray = []
## What the top page was built for (see Commands.top).
var _context := ""
## The entry in each slot of the shown page ({} when empty).
var _slots: Array[Dictionary] = []
var _buttons: Array[Button] = []
var _title: Label
var _footer: Label
var _timer := 0.0
## Button looks, made once: normal, active (current choice), empty slot,
## hover, pressed.
var _styles: Dictionary[StringName, StyleBoxFlat] = {
	&"normal": UiStyle.block_style(UiStyle.BUTTON_COLOUR),
	&"active": UiStyle.block_style(UiStyle.BUTTON_ACTIVE),
	&"empty": UiStyle.block_style(UiStyle.SLOT_EMPTY),
	&"hover": UiStyle.block_style(UiStyle.BUTTON_HOVER),
	&"pressed": UiStyle.block_style(UiStyle.BUTTON_PRESSED),
}


func _ready() -> void:
	name = "CommandCard"
	add_theme_stylebox_override("panel", UiStyle.panel_style())
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_right = -MARGIN.x
	offset_bottom = -MARGIN.y
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	_title = UiStyle.label("", 14)
	column.add_child(_title)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	column.add_child(grid)
	for slot in KEYS.size():
		var button := _make_button(slot)
		grid.add_child(button)
		_buttons.append(button)
		_slots.append({})
	_footer = UiStyle.label("", 12, 0.7)
	_footer.custom_minimum_size.x = COLUMNS * (BUTTON_SIZE.x + 4)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_footer)
	hide()


func _make_button(slot: int) -> Button:
	var button := Button.new()
	button.name = "Slot%d" % slot
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = BUTTON_SIZE
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("icon_max_width", ICON_SIZE)
	button.add_theme_font_size_override("font_size", 10)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]:
		button.add_theme_color_override(state, UiStyle.TEXT_COLOUR)
	button.pressed.connect(press.bind(slot))
	var key := UiStyle.label(OS.get_keycode_string(KEYS[slot]), 10, 0.6)
	key.position = Vector2(4, 1)
	button.add_child(key)
	return button


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or game == null or game.is_placing():
		return
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return
	refresh()
	if event.is_action_pressed("ui_cancel"):
		if not _path.is_empty():
			back()
			get_viewport().set_input_as_handled()
		return
	var slot := KEYS.find(key.physical_keycode)
	if slot != -1 and not _slots[slot].is_empty():
		press(slot)
		get_viewport().set_input_as_handled()


## True while the card uses `physical_key` (a filled slot), so the camera
## leaves it alone.
func claims_key(physical_key: Key) -> bool:
	var slot := KEYS.find(physical_key)
	return slot != -1 and visible and not _slots[slot].is_empty() \
			and game != null and not game.is_placing()


## Runs the entry in `slot`: opens its category or does its action.
func press(slot: int) -> void:
	var picked := _slots[slot]
	if picked.is_empty() or picked.get("disabled", false):
		return
	if picked.has("page"):
		_path.append(picked["name"])
	else:
		(picked["action"] as Callable).call()
		if picked.get("home", false):
			_path.clear()
	refresh()


## Back to the page above (Esc).
func back() -> void:
	if not _path.is_empty():
		_path.resize(_path.size() - 1)
	refresh()


## Names of the open categories, outermost first.
func path() -> PackedStringArray:
	return _path


## The entry in `slot` of the shown page ({} if empty).
func entry_at(slot: int) -> Dictionary:
	return _slots[slot]


## Reads the selection and shows the open page.
func refresh() -> void:
	_timer = REFRESH_INTERVAL
	if game == null or not is_instance_valid(game):
		hide()
		return
	var top: Dictionary = Commands.top(game, game.selected_units(), game.selected_building())
	if top["context"] != _context:
		_context = top["context"]
		_path.clear()
	var entries: Array = top["entries"]
	var titles := PackedStringArray([top["title"]])
	for depth in _path.size():
		var opened := _find_category(entries, _path[depth])
		if opened.is_empty():  # The category went away: stay one level up.
			_path.resize(depth)
			break
		entries = opened["page"]
		titles.append(opened["name"])
	visible = not (top["entries"] as Array).is_empty()
	if not visible:
		return
	_title.text = " > ".join(titles) + ("   (Esc: back)" if not _path.is_empty() else "")
	_footer.text = top["footer"]
	_footer.visible = top["footer"] != ""
	for slot in _slots.size():
		_slots[slot] = {}
	for shown: Dictionary in entries:
		_slots[shown["slot"]] = shown
	for slot in _buttons.size():
		_show_entry(_buttons[slot], _slots[slot], slot)
	size = get_combined_minimum_size()


static func _find_category(entries: Array, category_name: String) -> Dictionary:
	for candidate: Dictionary in entries:
		if candidate.has("page") and candidate["name"] == category_name:
			return candidate
	return {}


func _show_entry(button: Button, shown: Dictionary, slot: int) -> void:
	var empty := shown.is_empty()
	var look := _styles[&"empty"] if empty else _styles[&"active"] if shown.get("active", false) else _styles[&"normal"]
	button.text = "" if empty else shown["name"]
	var icon_path: String = shown.get("icon", "")
	button.icon = Sprites.texture(icon_path) if icon_path != "" else null
	button.disabled = empty or shown.get("disabled", false)
	button.modulate.a = 0.45 if not empty and button.disabled else 1.0
	button.tooltip_text = "" if empty else "%s  [%s]" % [shown["tip"], OS.get_keycode_string(KEYS[slot])]
	(button.get_child(0) as Label).visible = not empty
	button.add_theme_stylebox_override("normal", look)
	button.add_theme_stylebox_override("disabled", look)
	button.add_theme_stylebox_override("hover", look if empty else _styles[&"hover"])
	button.add_theme_stylebox_override("pressed", _styles[&"pressed"])
