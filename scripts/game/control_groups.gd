class_name ControlGroups
extends Node
## Control groups, local to each peer (selection and camera only, no game
## state, so nothing goes to the server).
##   Ctrl+1-9   saves the selected units as that group (empty clears it).
##   1-9        selects the group.
##   Shift+1-9  adds the group to the current selection.
##   1-9 twice  quickly: also centres the camera on the group.

## Emitted after a group replaced or extended the selection.
signal group_selected(group: int)

const GROUP_COUNT := 9
## Seconds between two presses of the same number for a double press.
const DOUBLE_PRESS := 0.35

## Set by the Game before this node enters the tree.
var units: Node
var camera: Camera2D

## Group number (1-9) -> the units saved in it. Dead units are skipped.
var _groups: Dictionary[int, Array] = {}
var _last_group := -1
var _last_press := -INF


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	var group := group_for_key(key.physical_keycode)
	if group == -1:
		return
	if key.is_command_or_control_pressed():
		save(group)
	else:
		recall(group, key.shift_pressed, Time.get_ticks_msec() / 1000.0)
	get_viewport().set_input_as_handled()


## 1-9 on the top row or the keypad -> group number, else -1.
static func group_for_key(keycode: Key) -> int:
	if keycode >= KEY_1 and keycode <= KEY_9:
		return keycode - KEY_0
	if keycode >= KEY_KP_1 and keycode <= KEY_KP_9:
		return keycode - KEY_KP_0
	return -1


## Saves our selected units as `group`.
func save(group: int) -> void:
	var saved: Array[Unit] = []
	for unit: Unit in units.get_children():
		if unit.selected and unit.is_mine():
			saved.append(unit)
	_groups[group] = saved
	_last_group = -1


## Selects `group` (added to the selection when `add`). A second press of
## the same group within DOUBLE_PRESS seconds of `now` centres the camera.
## Returns false, leaving the selection alone, when the group is empty.
func recall(group: int, add: bool, now: float) -> bool:
	var members := group_units(group)
	if members.is_empty():
		_last_group = -1
		return false
	for unit: Unit in units.get_children():
		if unit in members:
			unit.selected = true
		elif not add:
			unit.selected = false
	if group == _last_group and now - _last_press <= DOUBLE_PRESS:
		centre_camera(members)
		_last_group = -1
	else:
		_last_group = group
		_last_press = now
	group_selected.emit(group)
	return true


## The living units of `group`.
func group_units(group: int) -> Array[Unit]:
	var alive: Array[Unit] = []
	for unit: Variant in _groups.get(group, []):
		if is_instance_valid(unit) and not (unit as Unit).is_queued_for_deletion():
			alive.append(unit)
	return alive


func centre_camera(members: Array[Unit]) -> void:
	if camera == null or members.is_empty():
		return
	var sum := Vector2.ZERO
	for unit in members:
		sum += unit.position
	camera.position = sum / members.size()
