extends CanvasLayer
## F1 debug menu, for testing without code changes: free buildings and
## upgrades, build/production timer and game speed sliders, give resources,
## finish buildings, spawn units and animals. Plain default controls, top right.
##
## The panel is local; every change is a request to the server, which only
## accepts it in a debug build (the editor) and then sends the settings to
## every peer. Settings are shared by the whole match (see DebugSettings).

const GIVE_SMALL := 100
const GIVE_BIG := 1000
const SPAWN_COUNT := 5
## What a spawned troop carries: [weapon, armour, shield].
const TROOP_LOADOUT := [Equipment.Weapon.SWORD, Equipment.Armor.MAIL, Equipment.Shield.ROUND]

## Set by main.gd.
var game: Node2D

var _panel: PanelContainer
var _checks: Dictionary[String, CheckBox] = {}
var _sliders: Dictionary[String, HSlider] = {}
var _slider_labels: Dictionary[String, Label] = {}


func _ready() -> void:
	layer = 5
	DebugSettings.reset()
	_build()
	_panel.hide()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_F1:
		return
	get_viewport().set_input_as_handled()
	if not Network.is_online():
		return
	_panel.visible = not _panel.visible
	if _panel.visible:
		request_sync.rpc_id(1)


# --- Server side ---

## True if the server accepts debug requests from `sender`.
func _allowed(sender: int) -> bool:
	return multiplayer.is_server() and OS.is_debug_build() and sender > 0


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return 1 if sender == 0 else sender


@rpc("any_peer", "call_local", "reliable")
func request_sync() -> void:
	if multiplayer.is_server():
		_receive_settings.rpc_id(_sender(), DebugSettings.to_dict())


@rpc("any_peer", "call_local", "reliable")
func request_settings(values: Dictionary) -> void:
	if not _allowed(_sender()):
		return
	DebugSettings.apply(values)
	_receive_settings.rpc(DebugSettings.to_dict())


## Gives the sender `amount` of every resource.
@rpc("any_peer", "call_local", "reliable")
func request_give(amount: int) -> void:
	var sender := _sender()
	if not _allowed(sender):
		return
	for type in ResourceNode.TYPE_NAMES.size():
		game.add_stock(sender, type, clampi(amount, 0, 100000))


## Finishes (or fully repairs) every building of the sender.
@rpc("any_peer", "call_local", "reliable")
func request_finish_buildings() -> void:
	var sender := _sender()
	if not _allowed(sender):
		return
	for building: Building in game.buildings.get_children():
		if building.owner_peer != sender or building.is_queued_for_deletion():
			continue
		var guard := building.blocks().size() + 1
		while building.needs_work() and guard > 0:
			guard -= 1
			var block := building.next_block_to_work(building.centre())
			if block == -1:
				break
			building.work_block(block, building.max_hp_of(block))


## Spawns SPAWN_COUNT workers (troops=false) or armed troops for the sender
## around `point`.
@rpc("any_peer", "call_local", "reliable")
func request_spawn(troops: bool, point: Vector2) -> void:
	var sender := _sender()
	if not _allowed(sender):
		return
	for i in SPAWN_COUNT:
		var pos := point + Vector2((i - SPAWN_COUNT / 2.0) * NavGrid.CELL, 0.0)
		if troops:
			game.spawn_for(sender, BuildingTypes.TROOP_SCENE, pos, TROOP_LOADOUT)
		else:
			game.spawn_for(sender, BuildingTypes.WORKER_SCENE, pos)


## Spawns a group of wild animals of `species` (Animal.Species) around
## `point`: a herd of 4 deer, 2 boars or a pack of 3 wolves.
@rpc("any_peer", "call_local", "reliable")
func request_spawn_animals(species: int, point: Vector2) -> void:
	var sender := _sender()
	if not _allowed(sender) or species < 0 or species >= Animal.NAMES.size():
		return
	var count: int = [4, 2, 3][species]
	var herd := 1000 + randi() % 100000  # Its own herd, apart from the map's.
	for i in count:
		var pos := point + Vector2.from_angle(TAU * i / count) * NavGrid.CELL * 1.5
		game.spawn_animal(species as Animal.Species, pos, herd)


# --- Every peer ---

@rpc("authority", "call_local", "reliable")
func _receive_settings(values: Dictionary) -> void:
	if not multiplayer.is_server():
		DebugSettings.apply(values)
	for key in _checks:
		_checks[key].set_pressed_no_signal(DebugSettings.to_dict()[key])
	for key in _sliders:
		_sliders[key].set_value_no_signal(DebugSettings.to_dict()[key])
		_update_slider_label(key)


# --- Panel ---

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.position += Vector2(-8, 48)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(240, 0)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "Debug (F1)"
	box.add_child(title)
	if not OS.is_debug_build():
		var note := Label.new()
		note.text = "Only works in debug builds."
		box.add_child(note)
	_add_check(box, "free_buildings", "Free buildings")
	_add_check(box, "free_upgrades", "Free upgrades (research)")
	_add_check(box, "no_pop_cap", "No population cap")
	_add_slider(box, "timer_scale", "Build/production times", 0.05, 2.0, 0.05)
	_add_slider(box, "game_speed", "Game speed", 0.25, 4.0, 0.25)
	box.add_child(HSeparator.new())
	_add_button(box, "+%d of each resource" % GIVE_SMALL, func() -> void: request_give.rpc_id(1, GIVE_SMALL))
	_add_button(box, "+%d of each resource" % GIVE_BIG, func() -> void: request_give.rpc_id(1, GIVE_BIG))
	_add_button(box, "Finish my buildings", func() -> void: request_finish_buildings.rpc_id(1))
	_add_button(box, "Spawn %d workers" % SPAWN_COUNT,
		func() -> void: request_spawn.rpc_id(1, false, game.camera.get_screen_center_position()))
	_add_button(box, "Spawn %d troops" % SPAWN_COUNT,
		func() -> void: request_spawn.rpc_id(1, true, game.camera.get_screen_center_position()))
	var animals := HBoxContainer.new()
	box.add_child(animals)
	for species in Animal.NAMES.size():
		var button := Button.new()
		button.text = "Spawn %s" % Animal.NAMES[species].to_lower()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void:
			request_spawn_animals.rpc_id(1, species, game.camera.get_screen_center_position()))
		animals.add_child(button)
	_add_button(box, "Reset settings", func() -> void:
		request_settings.rpc_id(1, {"free_buildings": true, "free_upgrades": true,
			"no_pop_cap": false, "timer_scale": 1.0, "game_speed": 1.0}))


func _add_check(box: VBoxContainer, key: String, text: String) -> void:
	var check := CheckBox.new()
	check.text = text
	check.focus_mode = Control.FOCUS_NONE
	check.button_pressed = DebugSettings.to_dict()[key]
	check.toggled.connect(func(on: bool) -> void: request_settings.rpc_id(1, {key: on}))
	_checks[key] = check
	box.add_child(check)


func _add_slider(box: VBoxContainer, key: String, text: String, low: float, high: float, step: float) -> void:
	var label := Label.new()
	label.set_meta("text", text)
	box.add_child(label)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = DebugSettings.to_dict()[key]
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value: float) -> void:
		_update_slider_label(key)
		request_settings.rpc_id(1, {key: value}))
	box.add_child(slider)
	_sliders[key] = slider
	_slider_labels[key] = label
	_update_slider_label(key)


func _update_slider_label(key: String) -> void:
	var label := _slider_labels[key]
	label.text = "%s x%.2f" % [label.get_meta("text"), _sliders[key].value]


func _add_button(box: VBoxContainer, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	box.add_child(button)
