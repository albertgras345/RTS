extends Node2D
## The match: spawns units on the server, handles selection and move orders.
##
## Networking model (server-authoritative):
##   client input -> rpc request_move() to the server -> server validates and
##   moves its units -> MultiplayerSynchronizer sends positions to everyone.

signal stock_changed(stock: PackedInt32Array)

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const CAMP_SCENE := preload("res://scenes/buildings/camp.tscn")
const CAMP_SIZE := Vector2i(6, 5)
const SOLDIERS_PER_PLAYER := 3
const WORKERS_PER_PLAYER := 4
## Resource layout around each base: [type, offset from the base].
const BASE_RESOURCES := [
	[ResourceNode.Type.WOOD, Vector2(-110, -70)], [ResourceNode.Type.WOOD, Vector2(-80, -100)],
	[ResourceNode.Type.WOOD, Vector2(-130, -30)], [ResourceNode.Type.WOOD, Vector2(-50, -120)],
	[ResourceNode.Type.STONE, Vector2(120, -80)], [ResourceNode.Type.STONE, Vector2(150, -40)],
	[ResourceNode.Type.FOOD, Vector2(-100, 90)], [ResourceNode.Type.FOOD, Vector2(-60, 115)],
	[ResourceNode.Type.METAL, Vector2(130, 70)], [ResourceNode.Type.METAL, Vector2(160, 105)],
]
const SPAWN_POINTS: Array[Vector2] = [
	Vector2(200, 200), Vector2(1080, 520), Vector2(1080, 200), Vector2(200, 520),
	Vector2(640, 120), Vector2(640, 600), Vector2(120, 360), Vector2(1160, 360),
]
const CLICK_RADIUS := 16.0
const DRAG_THRESHOLD := 6.0

@onready var units: Node2D = $Units
@onready var resources: Node2D = $Resources
@onready var buildings: Node2D = $Buildings
@onready var overlay: SelectionOverlay = $SelectionOverlay

## Server only: peer id -> team slot.
var _teams: Dictionary[int, int] = {}
## Server only: peer id -> amount per ResourceNode.Type.
var _stock: Dictionary[int, PackedInt32Array] = {}
var _drag_start := Vector2.ZERO
var _dragging := false


## Called by main.gd on the host once the server is up.
func start_server() -> void:
	Network.player_joined.connect(_add_player)
	Network.player_left.connect(_remove_player)
	_add_player(1)


func _add_player(peer_id: int) -> void:
	var team := _free_team()
	_teams[peer_id] = team
	var empty := PackedInt32Array()
	empty.resize(ResourceNode.TYPE_NAMES.size())
	_stock[peer_id] = empty
	var base := SPAWN_POINTS[team % SPAWN_POINTS.size()]

	# Camp centred on the base, snapped to the grid. Door faces down.
	var origin := NavGrid.cell_of(base) - Vector2i(CAMP_SIZE.x / 2, CAMP_SIZE.y / 2)
	var camp: Camp = CAMP_SCENE.instantiate()
	camp.owner_peer = peer_id
	camp.team = team
	camp.size_cells = CAMP_SIZE
	camp.position = Vector2(origin) * NavGrid.CELL
	buildings.add_child(camp, true)

	for entry: Array in BASE_RESOURCES:
		var node: ResourceNode = RESOURCE_SCENE.instantiate()
		node.type = entry[0]
		node.position = base + entry[1]
		resources.add_child(node, true)

	# Soldiers wait outside the door, workers start inside the camp.
	for i in SOLDIERS_PER_PLAYER:
		var cell := origin + Vector2i(CAMP_SIZE.x / 2 - 1 + i, CAMP_SIZE.y + 1)
		_spawn_unit(UNIT_SCENE, peer_id, team, NavGrid.centre_of(cell))
	for i in WORKERS_PER_PLAYER:
		var cell := origin + Vector2i(1 + i % (CAMP_SIZE.x - 2), 1 + i / (CAMP_SIZE.x - 2))
		var worker: Worker = _spawn_unit(WORKER_SCENE, peer_id, team, NavGrid.centre_of(cell))
		worker.deposited.connect(_on_deposited)
	_send_stock(peer_id)


func _spawn_unit(scene: PackedScene, peer_id: int, team: int, pos: Vector2) -> Unit:
	var unit: Unit = scene.instantiate()
	unit.owner_peer = peer_id
	unit.team = team
	unit.hp = unit.max_hp()
	unit.position = pos
	units.add_child(unit, true)
	return unit


## Server only.
func _on_deposited(peer_id: int, type: ResourceNode.Type, amount: int) -> void:
	if not _stock.has(peer_id):
		return
	_stock[peer_id][type] += amount
	_send_stock(peer_id)


func _send_stock(peer_id: int) -> void:
	_receive_stock.rpc_id(peer_id, _stock[peer_id])


## Runs on the player whose stock changed (the host included).
@rpc("authority", "call_local", "reliable")
func _receive_stock(stock: PackedInt32Array) -> void:
	stock_changed.emit(stock)


func _remove_player(peer_id: int) -> void:
	_teams.erase(peer_id)
	_stock.erase(peer_id)
	for unit: Unit in units.get_children():
		if unit.owner_peer == peer_id:
			unit.queue_free()
	for building: Building in buildings.get_children():
		if building.owner_peer == peer_id:
			building.queue_free()


func _free_team() -> int:
	var used := _teams.values()
	for slot in SPAWN_POINTS.size():
		if slot not in used:
			return slot
	return _teams.size()


# --- Input (runs on every peer, for that peer's own units) ---

func _unhandled_input(event: InputEvent) -> void:
	if not Network.is_online():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_start = get_global_mouse_position()
				_dragging = true
			elif _dragging:
				_dragging = false
				overlay.clear()
				_select(_drag_start, get_global_mouse_position(), mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_order(get_global_mouse_position())
	elif event is InputEventMouseMotion and _dragging:
		overlay.show_rect(_drag_start, get_global_mouse_position())


func _select(from: Vector2, to: Vector2, add: bool) -> void:
	var rect := Rect2(from, Vector2.ZERO).expand(to)
	var is_click := rect.size.length() < DRAG_THRESHOLD
	for unit: Unit in units.get_children():
		if not unit.is_mine():
			continue
		var hit := unit.position.distance_to(to) <= CLICK_RADIUS if is_click \
				else rect.has_point(unit.position)
		if hit:
			unit.selected = true
		elif not add:
			unit.selected = false


## Right click: attack the enemy unit or enemy wall/door under the cursor,
## gather the resource under it, bring cargo into our camp, or just move.
func _order(point: Vector2) -> void:
	var names := _selected_names()
	if names.is_empty():
		return
	var enemy := _enemy_at(point)
	if enemy:
		request_attack.rpc_id(1, names, enemy.name)
		return
	var building := _building_at(point)
	if building and building.owner_peer != multiplayer.get_unique_id():
		var block := building.block_at(point)
		if building.is_block_standing(block):
			request_attack_block.rpc_id(1, names, building.name, block)
			return
	var resource := _resource_at(point)
	if resource:
		request_gather.rpc_id(1, names, resource.name)
	elif building is Camp and building.owner_peer == multiplayer.get_unique_id():
		request_return_cargo.rpc_id(1, names)
	else:
		request_move.rpc_id(1, names, point)


func _selected_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for unit: Unit in units.get_children():
		if unit.selected and unit.is_mine():
			names.append(unit.name)
	return names


func _resource_at(point: Vector2) -> ResourceNode:
	for node: ResourceNode in resources.get_children():
		if node.position.distance_to(point) <= node.radius():
			return node
	return null


func _building_at(point: Vector2) -> Building:
	for building: Building in buildings.get_children():
		var rect := Rect2(building.position, Vector2(building.size_cells) * NavGrid.CELL)
		if rect.has_point(point):
			return building
	return null


func _enemy_at(point: Vector2) -> Unit:
	for unit: Unit in units.get_children():
		if not unit.is_mine() and unit.position.distance_to(point) <= CLICK_RADIUS:
			return unit
	return null


## Runs on the server. Never trust the client: only move units it owns.
@rpc("any_peer", "call_local", "reliable")
func request_move(unit_names: PackedStringArray, point: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var ordered := _owned_units(unit_names)
	# Simple grid formation around the clicked point.
	var columns := ceili(sqrt(ordered.size()))
	for i in ordered.size():
		var offset := Vector2(i % columns, i / columns) * 30.0
		offset -= Vector2(columns - 1, (ordered.size() - 1) / columns) * 15.0
		ordered[i].command_move(point + offset)


## Runs on the server. Only the sender's own units, only against an enemy.
@rpc("any_peer", "call_local", "reliable")
func request_attack(unit_names: PackedStringArray, target_name: String) -> void:
	if not multiplayer.is_server():
		return
	var target := units.get_node_or_null(NodePath(target_name)) as Unit
	if target == null:
		return
	for unit in _owned_units(unit_names):
		if unit.is_enemy_of(target):
			unit.command_attack(target)


## Server only: the named units that belong to whoever sent the current RPC.
func _owned_units(unit_names: PackedStringArray) -> Array[Unit]:
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var owned: Array[Unit] = []
	for unit_name in unit_names:
		var unit := units.get_node_or_null(NodePath(unit_name)) as Unit
		if unit and unit.owner_peer == sender and not unit.is_queued_for_deletion():
			owned.append(unit)
	return owned


## Runs on the server. Workers harvest; other units just walk there.
@rpc("any_peer", "call_local", "reliable")
func request_gather(unit_names: PackedStringArray, resource_name: String) -> void:
	if not multiplayer.is_server():
		return
	var node := resources.get_node_or_null(NodePath(resource_name)) as ResourceNode
	if node == null or node.is_depleted():
		return
	for unit in _owned_units(unit_names):
		if unit is Worker:
			(unit as Worker).command_gather(node)
		else:
			unit.command_move(node.position)


## Runs on the server. Only the sender's units, only against an enemy
## building's standing block.
@rpc("any_peer", "call_local", "reliable")
func request_attack_block(unit_names: PackedStringArray, building_name: String, index: int) -> void:
	if not multiplayer.is_server():
		return
	var building := buildings.get_node_or_null(NodePath(building_name)) as Building
	if building == null or not building.is_block_standing(index):
		return
	for unit in _owned_units(unit_names):
		if unit.owner_peer != building.owner_peer:
			unit.command_attack_block(building, index)


## Runs on the server. Selected workers carry their load into the camp.
@rpc("any_peer", "call_local", "reliable")
func request_return_cargo(unit_names: PackedStringArray) -> void:
	if not multiplayer.is_server():
		return
	for unit in _owned_units(unit_names):
		if unit is Worker:
			(unit as Worker).command_return_cargo()
