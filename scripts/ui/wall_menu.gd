class_name WallMenu
extends CanvasLayer
## Small panel at the bottom left of the screen, where the building panel
## sits, while one of our stone walls is selected: the selected block's
## state and a "Door" button that turns that block into a keep door.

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
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = 10.0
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
	_door.tooltip_text = "Turn this block of the keep wall into a door your units can use."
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
	var block := wall.selected_block if wall.selected_block != -1 else wall.block_index_at(picked[1])
	var in_keep := keeps != null and keeps.is_keep_wall(wall)
	var door := wall.is_door_block(block)
	var max_hp := StoneWall.KEEP_DOOR_HP if door else StoneWall.STONE_HP
	var lines: PackedStringArray = [
		"%s (block %d of %d)" % ["Keep door" if door else "Stone wall", block + 1, wall.block_count()],
		"HP %d / %d" % [wall.hp_of_block(block), max_hp],
	]
	if not wall.is_complete:
		lines.append("Under construction")
	elif in_keep:
		lines.append("Part of a keep")
	else:
		lines.append("Close a ring of walls to make a keep")
	lines.append("Hold Delete to demolish this block" if wall.is_complete else "C cancels this block")
	_info.text = "\n".join(lines)
	_door.disabled = not (wall.is_complete and in_keep and not door)
	if not wall.is_complete or not in_keep:
		_door.text = "Door (keep walls only)"
	elif door:
		_door.text = "Door (already a door)"
	else:
		_door.text = "Door"
