extends CanvasLayer
## Host / Join screen.

signal host_requested
signal ai_requested
signal join_requested(address: String)
signal back_requested

@onready var address_edit: LineEdit = %Address
@onready var status_label: Label = %Status
## Map the host plays: "Random" or one of GameMap.NAMES.
var _map_option := OptionButton.new()
## Map size for hosting (GameMap.Size), medium by default.
var _size_option := OptionButton.new()


func _ready() -> void:
	%HostButton.pressed.connect(func() -> void: host_requested.emit())
	%AIButton.pressed.connect(func() -> void: ai_requested.emit())
	%JoinButton.pressed.connect(
		func() -> void: join_requested.emit(address_edit.text.strip_edges())
	)
	_map_option.add_item("Map: Random", -1)
	for map_id in GameMap.NAMES.size():
		_map_option.add_item("Map: " + GameMap.NAMES[map_id], map_id)
		_map_option.set_item_tooltip(map_id + 1, GameMap.DESCRIPTIONS[map_id])
	_map_option.tooltip_text = "Map for hosting (Host or Play vs AI). Every match varies it a little."
	for size_id in GameMap.SIZE_NAMES.size():
		var cells := GameMap.size_of(size_id)
		_size_option.add_item("Size: %s (%d x %d)" % [GameMap.SIZE_NAMES[size_id], cells.x, cells.y], size_id)
	_size_option.select(GameMap.Size.MEDIUM)
	_size_option.tooltip_text = "Map size for hosting. Medium is 4 times the area of small, large 9 times."
	var row := %HostButton.get_parent() as Control  # Host / Join row.
	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 12)
	for option: OptionButton in [_map_option, _size_option]:
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		map_row.add_child(option)
	row.get_parent().add_child(map_row)
	row.get_parent().move_child(map_row, row.get_index())
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func() -> void: back_requested.emit())
	%Status.get_parent().add_child(back)


## GameMap.Id picked for hosting, or -1 for a random map.
func map_choice() -> int:
	return _map_option.get_selected_id()


## GameMap.Size picked for hosting.
func map_size_choice() -> int:
	return _size_option.get_selected_id()


func set_status(text: String) -> void:
	status_label.text = text
