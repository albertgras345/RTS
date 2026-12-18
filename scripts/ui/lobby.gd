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
	var row := %HostButton.get_parent() as Control  # Host / Join row.
	row.get_parent().add_child(_map_option)
	row.get_parent().move_child(_map_option, row.get_index())
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func() -> void: back_requested.emit())
	%Status.get_parent().add_child(back)


## GameMap.Id picked for hosting, or -1 for a random map.
func map_choice() -> int:
	return _map_option.get_selected_id()


func set_status(text: String) -> void:
	status_label.text = text
