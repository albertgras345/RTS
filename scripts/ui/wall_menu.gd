class_name WallMenu
extends CanvasLayer
## Small panel at the bottom of the screen while one of our stone walls is
## selected: its state and a "Door" button that adds a keep door where the
## wall was clicked.

signal door_requested

## Set by main.gd: returns [wall: StoneWall or null, clicked point: Vector2].
var selection: Callable = func() -> Array: return [null, Vector2.ZERO]
## Set by main.gd: the Keeps node.
var keeps: Keeps

var _panel: PanelContainer
var _info: Label
var _door: Button


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_bottom = -10.0
	add_child(_panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(260, 0)
	_panel.add_child(box)
	_info = Label.new()
	box.add_child(_info)
	_door = Button.new()
	_door.text = "Door"
	_door.icon = Sprites.texture("icons/door")
	_door.add_theme_constant_override("icon_max_width", 20)
	_door.focus_mode = Control.FOCUS_NONE
	_door.tooltip_text = "Turn this stretch of the keep wall into a door your units can use."
	_door.pressed.connect(func() -> void: door_requested.emit())
	box.add_child(_door)
	_panel.hide()


## Refreshed every frame: the wall can be finished, broken or gain a door
## while it is selected.
func _process(_delta: float) -> void:
	var picked: Array = selection.call()
	var wall := picked[0] as StoneWall
	if wall == null or not is_instance_valid(wall) or wall.is_queued_for_deletion() \
			or wall.owner_peer != multiplayer.get_unique_id():
		_panel.hide()
		return
	_panel.show()
	var in_keep := keeps != null and keeps.is_keep_wall(wall)
	var lines: PackedStringArray = ["Stone wall (%d long)" % wall.length()]
	if not wall.is_complete:
		lines.append("Under construction")
	elif in_keep:
		lines.append("Part of a keep")
	else:
		lines.append("Close a ring of walls to make a keep")
	_info.text = "\n".join(lines)
	var free_spot := wall.door_start_at(picked[1]) != -1
	_door.disabled = not (wall.is_complete and in_keep and free_spot)
	if not wall.is_complete or not in_keep:
		_door.text = "Door (keep walls only)"
	elif not free_spot:
		_door.text = "Door (already a door here)"
	else:
		_door.text = "Door"
