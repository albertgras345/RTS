class_name EndScreen
extends CanvasLayer
## Shown when the match is over for this player: "You won" or "You lost",
## the match stats (MatchStats: a column per player, ours first) and
## Return (to the main menu) and View map. View map hides the window
## and leaves a small "Return to menu" button in the top-right corner while
## the player looks round the frozen map with the camera (WASD, wheel).

signal return_requested

var _popup: PanelContainer
var _title: Label
var _time: Label
var _table: GridContainer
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
	_time = UiStyle.label("", 13, 0.7)
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_time)
	_table = GridContainer.new()
	_table.name = "Stats"
	_table.add_theme_constant_override("h_separation", 24)
	_table.add_theme_constant_override("v_separation", 4)
	box.add_child(_table)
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


## Opens the result window. `stats` is a MatchStats.snapshot() (may be
## empty); `me` is our peer id, whose column comes first.
func show_result(won: bool, stats: Dictionary = {}, me := 0) -> void:
	_title.text = "You won" if won else "You lost"
	_fill_stats(stats, me)
	_popup.show()
	_corner.hide()
	show()


func _fill_stats(stats: Dictionary, me: int) -> void:
	for child in _table.get_children():
		child.queue_free()
	var players: Array = stats.get("players", [])
	_time.visible = not players.is_empty()
	_table.visible = not players.is_empty()
	if players.is_empty():
		return
	var seconds := int(stats.get("time", 0.0))
	@warning_ignore("integer_division")
	_time.text = "Match time %d:%02d" % [seconds / 60, seconds % 60]
	players = players.duplicate()
	for i in players.size():
		if players[i].get("peer") == me:
			players.push_front(players.pop_at(i))  # Our column first.
			break
	_table.columns = players.size() + 1
	_table.add_child(UiStyle.label(""))
	for entry: Dictionary in players:
		var head := UiStyle.label("You" if entry.get("peer") == me else str(entry.get("name", "?")), 14)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_table.add_child(head)
	for row: Array in MatchStats.ROWS:
		_table.add_child(UiStyle.label(row[0], 13, 0.8))
		for entry: Dictionary in players:
			var value := UiStyle.label(MatchStats.cell(entry, row[1]))
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_table.add_child(value)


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
