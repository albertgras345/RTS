extends Node2D
## The match: spawns units on the server, handles selection and move orders.
##
## Networking model (server-authoritative):
##   client input -> rpc request_move() to the server -> server validates and
##   moves its units -> MultiplayerSynchronizer sends positions to everyone.

signal stock_changed(stock: PackedInt32Array)
## Local: this player's population and cap changed.
signal pop_changed(workers: int, worker_cap: int, troops: int, troop_cap: int)
## Local: the building this player selected, or null (for the info panel).
signal building_selected_changed(building: Building)
## Local: what this player is looking at that isn't theirs (a resource, a
## goods pile, an animal, an enemy unit or building), or null.
signal inspected_changed(target: Node2D)
## Local: the match is over for this player (won or lost). See defeat().
signal match_ended(won: bool)

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const CART_SCENE := preload("res://scenes/units/cart.tscn")
const HORSE_SCENE := preload("res://scenes/units/horse.tscn")
const KING_SCENE := preload("res://scenes/units/king.tscn")
const ANIMAL_SCENE := preload("res://scenes/units/animal.tscn")
const CARCASS_SCENE := preload("res://scenes/economy/carcass.tscn")
## Each player's king: [weapon, armour, shield, cell from the base centre].
## If he dies his player loses.
const KING_LOADOUT := [King.WEAPON, King.ARMOR, King.SHIELD, Vector2i(0, -2)]
## A troop mounts its horse once this close (centre to centre, px).
const MOUNT_REACH := 28.0
## A finished storage gets its cart after this many seconds.
const CART_DELAY := 2.0
## A storage replaces its dead cart after this many seconds.
const CART_RESPAWN := 5.0
const PILE_SCENE := preload("res://scenes/economy/goods_pile.tscn")
## Population caps before any house or barracks: the starting units.
const BASE_WORKER_CAP := 8
const BASE_TROOP_CAP := 5
## How often the server sends each player their population.
const POP_SEND_INTERVAL := 0.5
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
## Each player's starting troops: [weapon, armour, shield, cell from the
## base centre]. A troop is defined by what it carries (see Equipment).
## Provisional (the final game may start without troops): one of each kind
## to try the weapons out.
const STARTING_TROOPS := [
	[Equipment.Weapon.SWORD, Equipment.Armor.MAIL, Equipment.Shield.ROUND, Vector2i(-1, -1)],
	[Equipment.Weapon.MACE, Equipment.Armor.GAMBESON, Equipment.Shield.ROUND, Vector2i(0, -1)],
	[Equipment.Weapon.SPEAR, Equipment.Armor.HARDENED_LEATHER, Equipment.Shield.NONE, Vector2i(1, -1)],
	[Equipment.Weapon.AXE, Equipment.Armor.GAMBESON, Equipment.Shield.NONE, Vector2i(-1, -2)],
	[Equipment.Weapon.BOW, Equipment.Armor.HARDENED_LEATHER, Equipment.Shield.NONE, Vector2i(1, -2)],
]
const WORKERS_PER_PLAYER := 8
## Owner id for the computer opponent. Real peer ids are always positive.
const AI_PEER_ID := -1
const CLICK_RADIUS := 16.0
## Seconds Delete must be held to demolish a finished building.
const DEMOLISH_HOLD := 1.0
const DRAG_THRESHOLD := 6.0

@onready var units: Node2D = $Units
@onready var resources: Node2D = $Resources
@onready var piles: Node2D = $Piles
@onready var buildings: Node2D = $Buildings
@onready var overlay: SelectionOverlay = $SelectionOverlay
@onready var camera: Camera2D = $Camera

## Server only: peer id -> team slot.
var _teams: Dictionary[int, int] = {}
## Server only: troop -> the horse it is walking to, to mount it.
var _mounting: Dictionary = {}
## Server only: peer id -> amount per ResourceNode.Type.
var _stock: Dictionary[int, PackedInt32Array] = {}
var _drag_start := Vector2.ZERO
var _dragging := false
var _camera_placed := false
## Local: BuildingTypes id being placed, or -1.
var _placing := -1
## Local: the building this player has selected (one at a time), or null.
var _selected_building: Building = null
## Local: what was clicked that isn't ours (see inspected_changed), or null.
var _inspected: Node2D = null
## Local: which wall the door of the building being placed goes in.
var _placing_side := Building.Side.BOTTOM
## Server only: last population [pop, cap] sent per peer.
var _pop_sent: Dictionary = {}
var _pop_timer := 0.0
var _delete_held := 0.0
## Shift + right click queues orders (see OrderQueue).
var order_queue := OrderQueue.new()
## Server only: while OrderQueue replays an order, the owner of the unit
## (stands in for the RPC sender). 0 otherwise.
var _queued_peer := 0
## Finds and labels keeps (rings of stone walls), on every peer.
var keeps: Keeps
## Server: troops fetching their loadout from an armoury.
var outfitter: Outfitter
## The map of this match (bases, terrain, resources). Every peer generates
## it from the id and seed the server picked (see GameMap). Null before.
var map: GameMap = null
## Server: map to play (GameMap.Id, -1 = random), its size (GameMap.Size)
## and seed (0 = random). main.gd sets them from the lobby before
## start_server(); the defaults, a small plain open map, are for the
## headless tests.
var map_choice: int = GameMap.Id.OPEN
var map_size_choice: int = GameMap.Size.SMALL
var map_seed := 0
## Local: cell where the stone wall drag started, or NO_CELL.
var _wall_from := NO_CELL
## Local: where the selected building was clicked (a keep door goes there).
var _selected_point := Vector2.ZERO
## Local: the left press that started this click was a double click.
var _double_click := false
const NO_CELL := Vector2i(-1, -1)
## Every peer: true once the match is over. Everything stays where it was,
## frozen, so players can look round the map (see _freeze).
var match_over := false
## Local: this player lost but the match goes on for the others.
var is_out := false
## Server only: per player, the gear tier unlocked per Gear.Track.
var _tiers: Dictionary[int, PackedInt32Array] = {}
## Local: this player's unlocked gear tiers per Gear.Track.
var _my_tiers := PackedInt32Array([Gear.BASE_TIER, Gear.BASE_TIER])
## Server only: players who lost (king killed, surrendered or left).
var _defeated: Array[int] = []
## Where this player's king look is read from (tests point it elsewhere).
var king_look_path := KingLook.SAVE_PATH
## Server only: what each player did, for the end screen.
var stats := MatchStats.new()
## Local: the stats the server sent with our result (MatchStats.snapshot).
var last_stats := {}


func _ready() -> void:
	add_to_group("game")
	units.child_entered_tree.connect(_on_unit_added)
	stats.name = "MatchStats"
	add_child(stats)
	order_queue.name = "OrderQueue"
	order_queue.game = self
	add_child(order_queue)
	var groups := ControlGroups.new()
	groups.name = "ControlGroups"
	groups.units = units
	groups.camera = camera
	groups.group_selected.connect(func(_group: int) -> void: _set_selected_building(null))
	add_child(groups)
	outfitter = Outfitter.new()
	outfitter.name = "Outfitter"
	outfitter.game = self
	add_child(outfitter)
	keeps = Keeps.new()
	keeps.name = "Keeps"
	keeps.buildings = buildings
	add_child(keeps)
	var floors := keeps.floor_layer()
	add_child(floors)
	move_child(floors, get_node("Ground").get_index() + 1)  # Above the grass, below everything else.


func _process(delta: float) -> void:
	_demolish_tick(delta)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_pop_timer -= delta
		if _pop_timer <= 0.0:
			_pop_timer = POP_SEND_INTERVAL
			_send_pop()
	# Placing needs a builder: stop when the selected workers die or go.
	if _placing != -1 and not selected_units().any(func(unit: Unit) -> bool: return unit is Worker):
		cancel_placing()
	if _inspected != null and (not is_instance_valid(_inspected) or _inspected.is_queued_for_deletion()):
		_set_inspected(null)


## Centre the camera on our base the first time one of our units appears.
func _on_unit_added(node: Node) -> void:
	if _camera_placed:
		return
	await get_tree().process_frame
	if not is_instance_valid(node):
		return  # Gone already (died or removed in its first frame).
	var unit := node as Unit
	if unit and unit.is_mine() and not _camera_placed:
		_camera_placed = true
		camera.position = unit.position


## Server only: a player's unit died (not one removed when its player left).
func _on_unit_exiting(unit: Unit) -> void:
	if unit.hp <= 0 and not match_over:
		stats.count(unit.owner_peer, "units_lost")


## Called by main.gd on the host once the server is up.
func start_server() -> void:
	var map_id := map_choice if map_choice >= 0 else randi() % GameMap.NAMES.size()
	var seed_value := map_seed if map_seed != 0 else randi_range(1, 0x7fffffff)
	_load_map(map_id, map_size_choice, seed_value)
	for entry: Array in map.resources:
		var node: ResourceNode = RESOURCE_SCENE.instantiate()
		node.type = entry[0]
		node.position = GameMap.tile_centre(entry[1])
		resources.add_child(node, true)
	for entry: Array in Fauna.plan(map, seed_value):
		var animal := spawn_animal(entry[0], GameMap.tile_centre(entry[1]), entry[2])
		animal.home = GameMap.tile_centre(entry[3])  # The herd grazes round its centre.
	Network.player_joined.connect(_add_player)
	Network.player_left.connect(defeat)
	_add_player(1)


## Server only: adds a computer opponent (StrategicAI) with its own base and units.
func add_ai_player() -> void:
	if not multiplayer.is_server() or _teams.has(AI_PEER_ID):
		return
	_add_player(AI_PEER_ID)
	var ai := StrategicAI.new()
	ai.name = "AI"
	ai.peer_id = AI_PEER_ID
	ai.base_cell = _spawn_cell(_teams[AI_PEER_ID])
	ai.game = self
	add_child(ai)


func _add_player(peer_id: int) -> void:
	var team := _free_team()
	_teams[peer_id] = team
	_stock[peer_id] = Prices.starting_stock()
	stats.add_player(peer_id, "AI" if peer_id == AI_PEER_ID else "Host" if peer_id == 1 else "Player %d" % _teams.size())
	var base := _spawn_cell(team)
	if peer_id > 1:
		_receive_map.rpc_id(peer_id, map.id, map.size_id, map.map_seed)

	# Troops and workers start in the middle of the base. Their offsets are
	# in map tiles (2 x 2 cells), so they don't stand on each other.
	for loadout: Array in STARTING_TROOPS:
		_spawn_unit(UNIT_SCENE, peer_id, team, _base_spot(base, loadout[3]), loadout)
	for i in WORKERS_PER_PLAYER:
		@warning_ignore("integer_division")
		_spawn_unit(WORKER_SCENE, peer_id, team, _base_spot(base, Vector2i(i - WORKERS_PER_PLAYER / 2, 1)))
	var king := _spawn_unit(KING_SCENE, peer_id, team, _base_spot(base, KING_LOADOUT[3]), KING_LOADOUT)
	king.tree_exiting.connect(_on_king_exiting.bind(king))
	if peer_id == 1:
		(king as King).apply_look(KingLook.load_saved(king_look_path))  # The host's own; clients send theirs.
	_send_stock(peer_id)


## Server only (debug menu): a unit for an existing player, or null.
func spawn_for(peer_id: int, scene: PackedScene, pos: Vector2, loadout: Array = []) -> Unit:
	if not is_active(peer_id):
		return null
	return _spawn_unit(scene, peer_id, _teams[peer_id], pos, loadout)


## `loadout` ([weapon, armour, shield, ...]) equips a troop before it spawns,
## so clients get it with the spawn.
func _spawn_unit(scene: PackedScene, peer_id: int, team: int, pos: Vector2, loadout: Array = []) -> Unit:
	var unit: Unit = scene.instantiate()
	if not loadout.is_empty():
		unit.equip(loadout[0], loadout[1], loadout[2])
	unit.owner_peer = peer_id
	unit.team = team
	unit.hp = unit.max_hp()
	unit.position = pos
	unit.tree_exiting.connect(_on_unit_exiting.bind(unit))  # Before any other handler (a king's defeat).
	units.add_child(unit, true)
	return unit


## Server only: a wild animal (see Animal, Fauna). Animals of the same
## species and `herd` graze and fight together.
func spawn_animal(species: Animal.Species, pos: Vector2, herd: int) -> Animal:
	var animal := Animal.create(ANIMAL_SCENE, species, pos, herd)
	animal.tree_exiting.connect(_on_animal_exiting.bind(animal))
	units.add_child(animal, true)
	return animal


## Server only: a hunted animal leaves its carcass (food) behind.
func _on_animal_exiting(animal: Animal) -> void:
	if animal.hp > 0 or animal.food() <= 0 or not is_inside_tree():
		return
	var carcass: Carcass = CARCASS_SCENE.instantiate()
	carcass.species = animal.species
	carcass.amount = animal.food()
	carcass.position = animal.position
	resources.add_child.call_deferred(carcass, true)


## Server only. Spendable stock: only what has reached a storage counts,
## not what sits in camps. Called when a cart unloads (storage PR).
func add_stock(peer_id: int, type: ResourceNode.Type, amount: int) -> void:
	if not _stock.has(peer_id):
		return
	_stock[peer_id][type] += amount
	_send_stock(peer_id)


## Server only: the part of `peer_id`'s stock of `type` that sits in none
## of their storages (the starting stock, mostly). Carts can still take it
## from a storage for the forge (see Storage.take).
func unbanked(peer_id: int, type: int) -> int:
	if not _stock.has(peer_id):
		return 0
	var left: int = _stock[peer_id][type]
	for storage: Storage in get_tree().get_nodes_in_group("storages"):
		if storage.owner_peer == peer_id:
			left -= storage.stored[type]
	return maxi(left, 0)


## Server only: the player's spendable stock (a copy).
func stock_of(peer_id: int) -> PackedInt32Array:
	return _stock[peer_id].duplicate() if _stock.has(peer_id) else PackedInt32Array()


## Server only: takes `cost` out of the player's stock and out of their
## storages (so a storage lost later doesn't take spent goods off again).
## Returns false, taking nothing, if they can't afford it.
func spend(peer_id: int, cost: PackedInt32Array) -> bool:
	if not _stock.has(peer_id) or not Prices.can_afford(_stock[peer_id], cost):
		return false
	stats.spent(peer_id, cost)
	for type in cost.size():
		_stock[peer_id][type] -= cost[type]
		var left := cost[type]
		for storage: Storage in get_tree().get_nodes_in_group("storages"):
			if left <= 0:
				break
			if storage.owner_peer != peer_id or storage.stored[type] <= 0:
				continue
			var taken := mini(left, storage.stored[type])
			var s := storage.stored.duplicate()
			s[type] -= taken
			storage.stored = s
			left -= taken
	_send_stock(peer_id)
	return true


## Server only: whether `peer_id` can pay `cost` now. Always true while the
## debug menu's matching switch is on (free_upgrades for research, else
## free_buildings).
func can_pay(peer_id: int, cost: PackedInt32Array, upgrade := false) -> bool:
	if DebugSettings.free_upgrades if upgrade else DebugSettings.free_buildings:
		return true
	return _stock.has(peer_id) and Prices.can_afford(_stock[peer_id], cost)


## Server only: charges `cost` (see can_pay and spend). Returns false,
## taking nothing, if they can't pay.
func charge(peer_id: int, cost: PackedInt32Array, upgrade := false) -> bool:
	if DebugSettings.free_upgrades if upgrade else DebugSettings.free_buildings:
		return true
	return spend(peer_id, cost)


## Server only: a cart took goods out of a storage (for the forge).
func _on_storage_taken(peer_id: int, type: ResourceNode.Type, amount: int) -> void:
	if not _stock.has(peer_id):
		return
	_stock[peer_id][type] = maxi(_stock[peer_id][type] - amount, 0)
	_send_stock(peer_id)


## Server only: the highest gear tier `peer_id` may forge on `track`
## (Gear.Track). Research raises it.
func gear_tier(peer_id: int, track: int) -> int:
	return tiers_of(peer_id)[track]


## Server only: unlocked tier per Gear.Track (a copy).
func tiers_of(peer_id: int) -> PackedInt32Array:
	if _tiers.has(peer_id):
		return _tiers[peer_id].duplicate()
	return PackedInt32Array([Gear.BASE_TIER, Gear.BASE_TIER])


## Local: the highest gear tier this player may forge on `track`.
func my_gear_tier(track: int) -> int:
	return _my_tiers[track]


## Local: unlocked tier per Gear.Track (a copy).
func my_tiers() -> PackedInt32Array:
	return _my_tiers.duplicate()


## Runs on the server. One of the sender's working churches starts
## researching `topic`: the next tier of its track, not already being
## researched in another church. Charged (see charge).
@rpc("any_peer", "call_local", "reliable")
func request_research(building_name: String, topic: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	start_research(sender, buildings.get_node_or_null(NodePath(building_name)) as Church, topic)


## Server only: `peer_id`'s working, idle `church` starts `topic` if it is
## the next tier of its track, no other church of theirs is on it and they
## can pay. Players (request_research) and the StrategicAI use it.
func start_research(peer_id: int, church: Church, topic: int) -> bool:
	if not is_active(peer_id) or church == null or church.owner_peer != peer_id or church.is_queued_for_deletion() \
			or not church.is_working() or church.researching != Research.NONE \
			or not Research.is_next(topic, tiers_of(peer_id)) or is_researching(peer_id, topic):
		return false
	if not charge(peer_id, Research.cost(topic), true):
		return false
	church.start(topic)
	return true


## Server only: whether one of `peer_id`'s churches is on `topic` now.
func is_researching(peer_id: int, topic: int) -> bool:
	for other: Building in buildings.get_children():
		if other is Church and other.owner_peer == peer_id and (other as Church).researching == topic:
			return true
	return false


## Server only: a church finished `topic`.
func _on_researched(topic: int, church: Church) -> void:
	var peer_id := church.owner_peer
	var tiers := tiers_of(peer_id)
	tiers[Research.track(topic)] = maxi(tiers[Research.track(topic)], Research.tier(topic))
	_tiers[peer_id] = tiers
	stats.count(peer_id, "research")
	if peer_id > 0 and _is_connected(peer_id):
		_receive_tiers.rpc_id(peer_id, tiers)


@rpc("authority", "call_local", "reliable")
func _receive_tiers(tiers: PackedInt32Array) -> void:
	if tiers.size() == _my_tiers.size():
		_my_tiers = tiers


## Runs on the server. The loadout [weapon, armour, shield] (Equipment
## values) the troops of one of the sender's barracks fetch from an
## armoury. Troops it already made that no one has ordered go for it too.
@rpc("any_peer", "call_local", "reliable")
func request_loadout(building_name: String, weapon_value: int, armor_value: int, shield_value: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var barracks := buildings.get_node_or_null(NodePath(building_name)) as Barracks
	if not is_active(sender) or barracks == null or barracks.owner_peer != sender or barracks.is_queued_for_deletion():
		return
	if weapon_value < 0 or weapon_value >= Equipment.WEAPON_STATS.size() \
			or armor_value < 0 or armor_value >= Equipment.ARMOR_STATS.size() \
			or shield_value < 0 or shield_value >= Equipment.SHIELD_STATS.size() \
			or not Equipment.is_valid(weapon_value, armor_value, shield_value):
		return
	barracks.gear_loadout = PackedInt32Array([weapon_value, armor_value, shield_value])


## Runs on the server. What one of the sender's forges makes: a Gear item
## or Forge.AUTO. Items of a tier not unlocked are refused.
@rpc("any_peer", "call_local", "reliable")
func request_forge_order(building_name: String, item: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var forge := buildings.get_node_or_null(NodePath(building_name)) as Forge
	if not is_active(sender) or forge == null or forge.owner_peer != sender or forge.is_queued_for_deletion():
		return
	if item != Forge.AUTO and not forge.can_make(item):
		return
	forge.order = item


func _send_stock(peer_id: int) -> void:
	if peer_id < 0 or not _is_connected(peer_id):
		return  # The AI has no screen to show it on.
	_receive_stock.rpc_id(peer_id, _stock[peer_id])


## Runs on the player whose stock changed (the host included).
@rpc("authority", "call_local", "reliable")
func _receive_stock(stock: PackedInt32Array) -> void:
	stock_changed.emit(stock)


## Local: whether this player is placing a building (Esc cancels that).
func is_placing() -> bool:
	return _placing != -1


## Runs on the server. The sender gives up: they lose, but nothing of
## theirs is removed (see defeat).
@rpc("any_peer", "call_local", "reliable")
func request_surrender() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	defeat(sender if sender != 0 else 1)


## Server only: a king died. Only a death counts, not the scene closing.
func _on_king_exiting(king: King) -> void:
	if king.hp <= 0 and is_inside_tree():
		defeat(king.owner_peer)


## Server only: `peer_id` has lost (king killed, surrendered or left). Their
## units and buildings stay where they are, but they can't give orders and
## nothing more is produced for them. Once one player (or none) is left,
## that player wins and the match freezes for everyone.
func defeat(peer_id: int) -> void:
	if not multiplayer.is_server() or match_over or not _teams.has(peer_id) or peer_id in _defeated:
		return
	_defeated.append(peer_id)
	if peer_id == AI_PEER_ID and has_node("AI"):
		get_node("AI").queue_free()
	for unit: Unit in units.get_children():
		if unit.owner_peer == peer_id:
			order_queue.clear(unit)
			_mounting.erase(unit)
			unit.command_move(unit.position)  # Stop where they stand.
	_send_result(peer_id, false)
	var left: Array[int] = []
	for player: int in _teams:
		if player not in _defeated:
			left.append(player)
	if left.size() <= 1:
		for player in left:
			_send_result(player, true)
		stats.stop()
		if has_node("AI"):
			get_node("AI").queue_free()
		_freeze.rpc()


## Server only: whether `peer_id` still plays (in the match, not defeated,
## match not over). Requests and production check it.
func is_active(peer_id: int) -> bool:
	return _teams.has(peer_id) and not match_over and peer_id not in _defeated


func _is_connected(peer_id: int) -> bool:
	return peer_id == 1 or peer_id in multiplayer.get_peers()


func _send_result(peer_id: int, won: bool) -> void:
	if peer_id > 0 and _is_connected(peer_id):
		_show_result.rpc_id(peer_id, won, stats.snapshot())


## Runs on the player whose match is over (the host included).
@rpc("authority", "call_local", "reliable")
func _show_result(won: bool, match_stats: Dictionary = {}) -> void:
	last_stats = match_stats
	if not won:
		is_out = true
		_clear_local_selection()
	match_ended.emit(won)


## Every peer: the match is over. Units, buildings, piles and resources stop
## where they are (nothing is removed) and input only moves the camera.
@rpc("authority", "call_local", "reliable")
func _freeze() -> void:
	match_over = true
	for node: Node in [units, buildings, piles, resources, order_queue]:
		node.process_mode = Node.PROCESS_MODE_DISABLED
	_clear_local_selection()


func _clear_local_selection() -> void:
	cancel_placing()
	_dragging = false
	overlay.clear()
	for unit: Unit in units.get_children():
		unit.selected = false
	_set_selected_building(null)


## Every peer: builds the map and blocks its water and rock for pathfinding.
func _load_map(map_id: int, size_id: int, seed_value: int) -> void:
	map = GameMap.generate(map_id, seed_value, size_id)
	var nav := $NavGrid as NavGrid
	nav.set_map_size(map.cells())
	for cell in map.blocked_cells():
		nav.set_block(cell, NavGrid.Block.WALL, 0)
	$Ground.set("map", map)
	print("Map: %s, %s, seed %d" % [GameMap.display_name(map.id), GameMap.SIZE_NAMES[map.size_id], map.map_seed])


## Sent by the server to each client as it joins.
@rpc("authority", "call_remote", "reliable")
func _receive_map(map_id: int, size_id: int, seed_value: int) -> void:
	_load_map(map_id, size_id, seed_value)
	request_king_look.rpc_id(1, KingLook.load_saved(king_look_path).to_dict())


## Runs on the server: a player sends how their king looks (KingLook, chosen
## in the unit designer). Cosmetic only; anything odd falls back to the
## default look (KingLook.from_dict). Only ever dresses the sender's king.
@rpc("any_peer", "call_remote", "reliable")
func request_king_look(data: Variant) -> void:
	if not multiplayer.is_server():
		return
	set_king_look(multiplayer.get_remote_sender_id(), data)


## Server only: dresses `peer_id`'s king (and nobody else's) as `data` says.
func set_king_look(peer_id: int, data: Variant) -> void:
	if not multiplayer.is_server():
		return
	for unit in units.get_children():
		if unit is King and unit.owner_peer == peer_id:
			(unit as King).apply_look(KingLook.from_dict(data))


## Base centre cell of a team slot (more players than bases share them).
func _spawn_cell(team: int) -> Vector2i:
	return map.spawn_cell(team % map.spawns.size())


## World position `tiles` map tiles away from base cell `base`.
func _base_spot(base: Vector2i, tiles: Vector2i) -> Vector2:
	return NavGrid.centre_of(base + tiles * GameMap.TILE_CELLS)


func _free_team() -> int:
	var used := _teams.values()
	for slot in map.spawns.size():
		if slot not in used:
			return slot
	return _teams.size()


# --- Input (runs on every peer, for that peer's own units) ---

func _unhandled_input(event: InputEvent) -> void:
	if not Network.is_online() or match_over or is_out:
		return
	# A press on a menu or panel is never a click on the map. Some controls
	# (option buttons opening their list, the minimap) let it through.
	if event is InputEventMouseButton and event.pressed and _mouse_over_ui():
		return
	if _placing != -1 and _placement_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_start = get_global_mouse_position()
				_dragging = true
				_double_click = mb.double_click
			elif _dragging:
				_dragging = false
				overlay.clear()
				var point := get_global_mouse_position()
				var same_kind := (_double_click or mb.ctrl_pressed) \
						and _drag_start.distance_to(point) < DRAG_THRESHOLD
				_double_click = false
				if not same_kind or not _select_kind_on_screen(point, mb.shift_pressed):
					_select(_drag_start, point, mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_order(get_global_mouse_position(), mb.shift_pressed, mb.ctrl_pressed)
	elif event is InputEventMouseMotion and _dragging:
		overlay.show_rect(_drag_start, get_global_mouse_position())


## True while the mouse is over a HUD control that takes clicks.
func _mouse_over_ui() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return hovered != null and hovered.is_visible_in_tree()


# --- Construction (local placement, then a request to the server) ---

## Called by the HUD's build menu.
func start_placing(type_id: int) -> void:
	_placing = type_id
	_dragging = false
	overlay.clear()
	_update_ghost()


func cancel_placing() -> void:
	_placing = -1
	_wall_from = NO_CELL
	overlay.clear_ghost()


## Handles input while placing. Returns true if it used the event.
func _placement_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		_update_ghost()
		return false
	if event.is_action_pressed("ui_cancel"):
		cancel_placing()
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		if key == KEY_Q or key == KEY_E:
			# Q turns the door anticlockwise, E clockwise.
			_placing_side = wrapi(_placing_side + (1 if key == KEY_E else -1), 0, 4) as Building.Side
			_update_ghost()
			return true
	# Stone walls: press where the wall starts, drag, release to place.
	if event is InputEventMouseButton and BuildingTypes.is_wall(_placing):
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_wall_from = NavGrid.cell_of(get_global_mouse_position())
			_update_ghost()
			return true
		if mb.button_index == MOUSE_BUTTON_LEFT and _wall_from != NO_CELL:
			var wall := _ghost_rect()
			_wall_from = NO_CELL
			if wall.size != Vector2i.ZERO and can_place(_placing, wall.position, 0, wall.size):
				request_place.rpc_id(1, _placing, wall.position, _selected_names(), 0, wall.size, mb.shift_pressed)
				if not mb.shift_pressed:
					cancel_placing()
			_update_ghost()
			return true
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			cancel_placing()
			return true
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var origin := _ghost_origin()
			if can_place(_placing, origin):
				request_place.rpc_id(1, _placing, origin, _selected_names(), _placing_side, Vector2i.ZERO, mb.shift_pressed)
				if not mb.shift_pressed:  # Shift keeps placing more.
					cancel_placing()
			return true
	return false


func _ghost_origin() -> Vector2i:
	var size := BuildingTypes.size_of(_placing)
	@warning_ignore("integer_division")
	return NavGrid.cell_of(get_global_mouse_position()) - size / 2


## Footprint the ghost shows. A stone wall runs from where the drag started
## (or the mouse, before it starts), trimmed where it meets our walls.
func _ghost_rect() -> Rect2i:
	if not BuildingTypes.is_wall(_placing):
		return Rect2i(_ghost_origin(), BuildingTypes.size_of(_placing))
	var mouse := NavGrid.cell_of(get_global_mouse_position())
	if _wall_from == NO_CELL:
		return StoneWall.drag_rect(mouse, mouse + Vector2i((StoneWall.DEFAULT_BLOCKS - 1) * StoneWall.BLOCK, 0))
	return StoneWall.trim(StoneWall.drag_rect(_wall_from, mouse), _own_wall_rects(multiplayer.get_unique_id()))


func _own_wall_rects(peer_id: int) -> Array[Rect2i]:
	var rects: Array[Rect2i] = []
	for building: Building in buildings.get_children():
		if building is StoneWall and building.owner_peer == peer_id:
			rects.append(building.footprint())
	return rects


func _update_ghost() -> void:
	if _placing == -1:
		return
	var rect := _ghost_rect()
	var world := Rect2(Vector2(rect.position) * NavGrid.CELL, Vector2(rect.size) * NavGrid.CELL)
	var ok := rect.size != Vector2i.ZERO and can_place(_placing, rect.position, 0, rect.size)
	overlay.show_ghost(world, ok, -1 if BuildingTypes.is_wall(_placing) else _placing_side)


## True if building `type_id` fits with its top-left at `origin`: inside the
## map, not on water or rock, not overlapping another building, and no
## resource inside. Buildings and walls may touch each other; `gap` asks for
## that many free cells around other buildings instead (the AI keeps 1 so
## it never walls in its own doors). `size` is a stone wall's dragged footprint.
## Runs on every peer (for the green/red ghost) and on the server to check.
func can_place(type_id: int, origin: Vector2i, peer_id := 0, size := Vector2i.ZERO, gap := 0) -> bool:
	if peer_id == 0:
		peer_id = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1
	if type_id < 0 or type_id >= BuildingTypes.LIST.size():
		return false
	var wall := BuildingTypes.is_wall(type_id)
	if wall and size == Vector2i.ZERO:
		size = BuildingTypes.size_of(type_id)
	if wall and not StoneWall.is_valid_rect(Rect2i(origin, size)):
		return false
	var rect := Rect2i(origin, size if wall else BuildingTypes.size_of(type_id))
	if not Rect2i(Vector2i.ZERO, NavGrid.map_size).encloses(rect):
		return false
	if map and map.is_area_blocked(rect):
		return false
	for building: Building in buildings.get_children():
		if building.footprint().grow(gap).intersects(rect):
			return false
	var world_rect := Rect2(Vector2(rect.position) * NavGrid.CELL, Vector2(rect.size) * NavGrid.CELL)
	for node: ResourceNode in resources.get_children():
		if world_rect.grow(node.radius()).has_point(node.position):
			return false
	for pile: GoodsPile in piles.get_children():
		if world_rect.grow(GoodsPile.RADIUS).has_point(pile.position):
			return false
	# Other players' units block it; our own (and animals) step aside once it is placed.
	for unit: Unit in units.get_children():
		if unit.owner_peer != peer_id and not unit is Animal and world_rect.grow(unit.radius()).has_point(unit.position):
			return false
	return true


func _select(from: Vector2, to: Vector2, add: bool) -> void:
	var rect := Rect2(from, Vector2.ZERO).expand(to)
	var is_click := rect.size.length() < DRAG_THRESHOLD
	var any_unit := false
	for unit: Unit in units.get_children():
		if not unit.is_mine():
			continue
		var hit := unit.position.distance_to(to) <= CLICK_RADIUS if is_click \
				else rect.has_point(unit.position)
		if hit:
			unit.selected = true
			any_unit = true
		elif not add:
			unit.selected = false
	# A click on one of our buildings, with no unit under it, selects the
	# building instead (for its commands). A click on anything else only
	# shows what it is.
	var building := _building_at(to) if is_click and not any_unit and not add else null
	var inspected: Node2D = null
	if building and building.owner_peer != multiplayer.get_unique_id():
		inspected = building
		building = null
	elif is_click and not any_unit and not add and building == null:
		inspected = _thing_at(to)
	_selected_point = to
	if building is StoneWall:  # Walls are selected block by block.
		(building as StoneWall).selected_block = (building as StoneWall).block_index_at(to)
	_set_selected_building(building)
	if inspected != null or not add:
		_set_inspected(inspected)


## What isn't ours under `point`: a unit or animal, a goods pile, then a
## resource. Null if none.
func _thing_at(point: Vector2) -> Node2D:
	var enemy := _enemy_at(point)
	if enemy:
		return enemy
	var pile := _pile_at(point)
	if pile:
		return pile
	return _resource_at(point)


func _set_inspected(target: Node2D) -> void:
	if target == _inspected:
		return
	_inspected = target
	overlay.inspected = target
	inspected_changed.emit(target)


## Double click (or Ctrl + click) on one of our units: select every unit of
## that kind on screen (added to the selection with Shift). False if no unit
## of ours is under the cursor.
func _select_kind_on_screen(point: Vector2, add: bool) -> bool:
	var clicked: Unit = null
	var best := CLICK_RADIUS
	for unit: Unit in units.get_children():
		var distance := unit.position.distance_to(point)
		if unit.is_mine() and distance <= best:
			clicked = unit
			best = distance
	if clicked == null:
		return false
	var view := get_canvas_transform().affine_inverse() * get_viewport_rect()
	var same := UnitKinds.same_kind_in(units.get_children(), clicked, view)
	for unit: Unit in units.get_children():
		if unit in same:
			unit.selected = true
		elif not add and unit.is_mine():
			unit.selected = false
	_set_selected_building(null)
	_set_inspected(null)
	return true


## Local: the building this player has selected, or null.
func selected_building() -> Building:
	return _selected_building if is_instance_valid(_selected_building) and not _selected_building.is_queued_for_deletion() else null


## Local: our selected units, in tree order.
func selected_units() -> Array[Unit]:
	var result: Array[Unit] = []
	for unit: Unit in units.get_children():
		if unit.selected and unit.is_mine() and not unit.is_queued_for_deletion():
			result.append(unit)
	return result


## Local: asks the server for a keep door in the selected stone wall, where
## it was clicked (the command card's "Door" button).
func add_keep_door() -> void:
	var wall := _selected_building as StoneWall if is_instance_valid(_selected_building) else null
	if wall:
		request_keep_door.rpc_id(1, wall.name, _selected_point)


## Runs on the server. Any finished stone wall of the sender's gets a door,
## whether it closes a keep or stands alone.
@rpc("any_peer", "call_local", "reliable")
func request_keep_door(wall_name: String, point: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var wall := buildings.get_node_or_null(NodePath(wall_name)) as StoneWall
	if not is_active(sender) or wall == null or wall.owner_peer != sender or not wall.is_complete or wall.is_queued_for_deletion():
		return
	wall.add_door_at(point)


## Server only: removes block `block` of `wall`. What is left on either
## side becomes a wall of its own, with the same state block by block.
func _remove_wall_block(wall: StoneWall, block: int) -> void:
	var pieces := wall.pieces_without(clampi(block, 0, wall.block_count() - 1))
	var peer := wall.owner_peer
	var team := wall.team
	buildings.remove_child(wall)  # Frees its cells now, before the pieces claim them.
	wall.queue_free()
	for piece in pieces:
		var rect: Rect2i = piece["rect"]
		var part := BuildingTypes.instantiate(BuildingTypes.wall_id(), rect.position, peer, team, rect.size) as StoneWall
		part.block_hp = piece["block_hp"]
		part.standing = piece["standing"]
		part.door_cells = piece["door_cells"]
		part.is_complete = piece["is_complete"]
		part.destroyed.connect(_release_building.bind(part))
		buildings.add_child(part, true)


func _set_selected_building(building: Building) -> void:
	if is_instance_valid(_selected_building):
		_selected_building.selected = false
		_selected_building.demolish_progress = 0.0
	_selected_building = building
	_delete_held = 0.0
	if building:
		building.selected = true
	building_selected_changed.emit(building)


# --- Cancelling and demolishing (local input, then a request) ---

## C cancels the selected building while it is unfinished, even half built.
## Delete held for DEMOLISH_HOLD seconds demolishes it once finished. Both
## take only the selected block of a stone wall.
func _demolish_tick(delta: float) -> void:
	if not is_instance_valid(_selected_building) or _selected_building.is_queued_for_deletion():
		_selected_building = null
		return
	if not _selected_building.is_complete or not Input.is_physical_key_pressed(KEY_DELETE):
		if _delete_held > 0.0:
			_delete_held = 0.0
			_selected_building.demolish_progress = 0.0
		return
	_delete_held += delta
	_selected_building.demolish_progress = clampf(_delete_held / DEMOLISH_HOLD, 0.0, 1.0)
	if _delete_held >= DEMOLISH_HOLD:
		_request_remove_selected()
		_set_selected_building(null)


## The command card's Cancel (C): drops the selected unfinished building.
func cancel_selected_building() -> void:
	if not is_instance_valid(_selected_building) or _selected_building.is_complete:
		return
	_request_remove_selected()
	_set_selected_building(null)


## A stone wall loses only its selected block; any other building goes.
func _request_remove_selected() -> void:
	var wall := _selected_building as StoneWall
	request_remove.rpc_id(1, _selected_building.name, wall.selected_block if wall else -1)


## Runs on the server. Removes one of the sender's buildings: an unfinished
## one at any stage (cancel), or a finished one (demolish). Goods held in
## it drop to the ground; units it made stay. Its blocks free their cells
## on exit. For a stone wall, `wall_block` removes only that block.
@rpc("any_peer", "call_local", "reliable")
func request_remove(building_name: String, wall_block := -1) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var building := buildings.get_node_or_null(NodePath(building_name)) as Building
	if not is_active(sender) or building == null or building.owner_peer != sender \
			or building.is_queued_for_deletion():
		return
	if building is StoneWall and wall_block != -1:
		_remove_wall_block(building as StoneWall, wall_block)
		return
	_release_building(building)
	building.queue_free()


## Right click: attack the enemy unit or enemy wall/door under the cursor,
## gather the resource under it, bring cargo into our camp, or just move.
## With Shift the order waits until the units finish their current ones.
func _order(point: Vector2, queued := false, route := false) -> void:
	var names := _selected_names()
	if names.is_empty():
		if is_instance_valid(_selected_building) and _selected_building.can_rally():
			request_rally.rpc_id(1, _selected_building.name, point)
		return
	if route:
		# Ctrl+right-click: an own camp or forge joins (or leaves) the carts' route.
		var stop := _building_at(point)
		if stop and stop.owner_peer == multiplayer.get_unique_id() and (stop is Camp or stop is Forge):
			request_cart_route.rpc_id(1, names, stop.name)
			return
	var enemy := _enemy_at(point)
	if enemy:
		_send_order(&"request_attack", names, [enemy.name], queued)
		return
	var horse := _own_horse_at(point)
	if horse:
		_send_order(&"request_mount", names, [horse.name], queued)
		return
	var pile := _pile_at(point)
	if pile:
		_send_order(&"request_pickup", names, [pile.name], queued)
		return
	var building := _building_at(point)
	if building:
		_send_order(&"request_building_order", names, [building.name, point], queued)
		return
	var resource := _resource_at(point)
	if resource:
		_send_order(&"request_gather", names, [resource.name], queued)
	else:
		_send_order(&"request_move", names, [point], queued)


## Sends an order request to the server, now or into the units' queues.
func _send_order(method: StringName, names: PackedStringArray, args: Array, queued: bool) -> void:
	if queued:
		order_queue.request_enqueue.rpc_id(1, method, names, args)
	else:
		callv(&"rpc_id", [1, method, names] + args)


## Server only: OrderQueue replays a queued order for one unit through the
## same request function a client would call.
func run_queued_order(unit: Unit, method: StringName, args: Array) -> void:
	_queued_peer = unit.owner_peer
	callv(method, [PackedStringArray([unit.name])] + args)
	_queued_peer = 0


## Server only: the troop is on its way to mount a horse.
func is_mounting(unit: Unit) -> bool:
	return _mounting.has(unit)


func _selected_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for unit in selected_units():
		names.append(unit.name)
	return names


func _resource_at(point: Vector2) -> ResourceNode:
	for node: ResourceNode in resources.get_children():
		if node.position.distance_to(point) <= node.radius():
			return node
	return null


func _pile_at(point: Vector2) -> GoodsPile:
	for pile: GoodsPile in piles.get_children():
		if pile.position.distance_to(point) <= GoodsPile.RADIUS + 4.0:
			return pile
	return null


## Runs on the server. Right click on a goods pile: carts load it (whoever
## dropped it); everyone else walks there.
@rpc("any_peer", "call_local", "reliable")
func request_pickup(unit_names: PackedStringArray, pile_name: String) -> void:
	if not multiplayer.is_server():
		return
	var pile := piles.get_node_or_null(NodePath(pile_name)) as GoodsPile
	if pile == null:
		return
	for unit in _owned_units(unit_names):
		if unit is Cart:
			(unit as Cart).command_pickup(pile)
		else:
			unit.command_move(pile.position)


func _building_at(point: Vector2) -> Building:
	for building: Building in buildings.get_children():
		var rect := Rect2(building.position, Vector2(building.size_cells) * NavGrid.CELL)
		if rect.has_point(point):
			return building
	return null


func _own_horse_at(point: Vector2) -> Horse:
	for unit: Unit in units.get_children():
		if unit is Horse and unit.is_mine() and unit.position.distance_to(point) <= CLICK_RADIUS:
			return unit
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
	# A slot on a wall just ends the unit's path at the closest cell it can reach.
	var slots := Formation.plan(ordered, point)
	for unit in ordered:
		unit.command_move(slots[unit])


## Runs on the server. The sender's units drop every order and stand still
## (their queues are cleared too, see _owned_units).
@rpc("any_peer", "call_local", "reliable")
func request_stop(unit_names: PackedStringArray) -> void:
	if not multiplayer.is_server():
		return
	for unit in _owned_units(unit_names):
		unit.command_move(unit.position)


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
	var sender := _queued_peer if _queued_peer != 0 else multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var owned: Array[Unit] = []
	if not is_active(sender):
		return owned  # Lost, or the match is over.
	for unit_name in unit_names:
		var unit := units.get_node_or_null(NodePath(unit_name)) as Unit
		if unit and unit.owner_peer == sender and not unit.is_queued_for_deletion():
			owned.append(unit)
			_mounting.erase(unit)  # Any new order cancels a pending mount.
			outfitter.cancel(unit)  # And a trip to the armoury.
			if _queued_peer == 0:
				order_queue.clear(unit)  # An order without Shift drops the queue.
	return owned


## Runs on the server. Right click on one of our horses: the first selected
## troop on foot that can ride (one-handed weapon) walks to it and mounts it;
## the rest just walk there.
@rpc("any_peer", "call_local", "reliable")
func request_mount(unit_names: PackedStringArray, horse_name: String) -> void:
	if not multiplayer.is_server():
		return
	var horse := units.get_node_or_null(NodePath(horse_name)) as Horse
	var owned := _owned_units(unit_names)
	if horse == null or owned.is_empty() or horse.owner_peer != owned[0].owner_peer:
		return
	var rider: Unit = null
	for unit in owned:
		if rider == null and unit.can_mount() and horse not in _mounting.values():
			rider = unit
			_mounting[unit] = horse
		unit.command_move(horse.position)


## Server only: mount the troops that reached their horse.
func _physics_process(_delta: float) -> void:
	if _mounting.is_empty() or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	for troop in _mounting.keys():  # Untyped: entries may have been freed.
		var horse = _mounting[troop]
		if not is_instance_valid(troop) or not is_instance_valid(horse) \
				or troop.is_queued_for_deletion() or horse.is_queued_for_deletion():
			_mounting.erase(troop)
		elif not troop.can_mount():
			_mounting.erase(troop)  # Re-equipped with a two-handed weapon on the way.
		elif troop.position.distance_to(horse.position) <= MOUNT_REACH:
			_mounting.erase(troop)
			troop.position = horse.position
			troop.mounted = true
			horse.queue_free()


## Server only: a finished stable breeds a horse every BREED_TIME seconds
## while fewer than MAX_HORSES of its horses are riderless.
func _run_stable(stable: Stable) -> void:
	while is_inside_tree():
		var timer := get_tree().create_timer(Stable.BREED_TIME * DebugSettings.timer_scale)
		stable.track_breed(timer)
		await timer.timeout
		if not is_instance_valid(stable) or not is_active(stable.owner_peer):
			return
		if not stable.is_working():
			continue  # Broken: no breeding until repaired.
		if stable.count_riderless() < Stable.MAX_HORSES and charge(stable.owner_peer, Prices.of_unit("Horse")):
			var spot := stable.centre() + Vector2(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
			var horse := _spawn_unit(HORSE_SCENE, stable.owner_peer, stable.team, spot)
			stats.count(stable.owner_peer, "units_made")
			horse.set_meta("home", stable)
			_send_to_rally(horse, stable)


## Runs on the server. Right click with one of the sender's houses, barracks
## or stables selected (and no units): new units from it walk there. A
## click on the building itself clears the rally point.
@rpc("any_peer", "call_local", "reliable")
func request_rally(building_name: String, point: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var building := buildings.get_node_or_null(NodePath(building_name)) as Building
	if not is_active(sender) or building == null or building.owner_peer != sender or not building.can_rally() \
			or building.is_queued_for_deletion():
		return
	var on_itself := building.footprint().has_point(NavGrid.cell_of(point))
	building.rally_point = Vector2.INF if on_itself else point


## Server only: see _send_to_rally.
func send_to_rally(unit: Unit, building: Building) -> void:
	_send_to_rally(unit, building)


## Server only: a unit that just came out of `building` heads to its rally
## point, if it has one. Workers sent onto a resource start gathering it.
func _send_to_rally(unit: Unit, building: Building) -> void:
	if building.rally_point == Vector2.INF:
		return
	var resource := _resource_at(building.rally_point)
	if unit is Worker and resource and not resource.is_depleted():
		(unit as Worker).command_gather(resource)
	else:
		unit.command_move(building.rally_point)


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
		elif unit is Cart and node is Carcass:
			(unit as Cart).command_haul(node as Carcass)  # To our tannery.
		else:
			unit.command_move(node.position)


## Server only: a storage was finished; its cart arrives 2 s later, in
## its centre.
func _on_storage_completed(storage: Storage) -> void:
	var timer := get_tree().create_timer(CART_DELAY * DebugSettings.timer_scale)
	storage.track_cart(timer)
	await timer.timeout
	if not is_instance_valid(storage) or not is_active(storage.owner_peer):
		return
	_spawn_cart(storage)


## Server only: a cart for `storage`, replaced CART_RESPAWN seconds after it
## dies if the storage still has no cart.
func _spawn_cart(storage: Storage) -> void:
	var cart: Cart = _spawn_unit(CART_SCENE, storage.owner_peer, storage.team, storage.centre())
	stats.count(storage.owner_peer, "units_made")
	cart.home = storage
	cart.tree_exiting.connect(_on_cart_exiting.bind(cart))
	storage.set_cart_state(Storage.CART_OUT)


## The cart's storage when it died (it may have moved to another one) gets
## a new cart.
func _on_cart_exiting(cart: Cart) -> void:
	var storage = cart.home
	if cart.hp > 0 or not is_inside_tree() or not is_instance_valid(storage):
		return  # Removed for another reason (its player left), or homeless.
	for unit in units.get_children():
		if unit is Cart and unit != cart and unit.home == storage and unit.hp > 0 \
				and not unit.is_queued_for_deletion():
			return  # A bought cart still lives here: no free replacement.
	var timer := get_tree().create_timer(CART_RESPAWN * DebugSettings.timer_scale)
	storage.track_cart(timer)
	await timer.timeout
	if not is_instance_valid(storage) or storage.is_queued_for_deletion() or not is_active(storage.owner_peer):
		return
	for unit in units.get_children():
		if unit is Cart and unit.home == storage and not unit.is_queued_for_deletion():
			storage.set_cart_state(Storage.CART_OUT)
			return  # Another cart moved in meanwhile.
	_spawn_cart(storage)


## Runs on the server. One of the sender's working storages buys another
## cart (up to Storage.MAX_CARTS). Charged (see charge).
@rpc("any_peer", "call_local", "reliable")
func request_buy_cart(building_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	buy_cart(sender, buildings.get_node_or_null(NodePath(building_name)) as Storage)


## Server only: one of `peer_id`'s working storages gets another cart, if
## it has room and they can pay. Players (request_buy_cart) and the
## StrategicAI use it.
func buy_cart(peer_id: int, storage: Storage) -> bool:
	if not is_active(peer_id) or storage == null or storage.owner_peer != peer_id or storage.is_queued_for_deletion() \
			or not storage.is_working() or storage.count_carts() >= Storage.MAX_CARTS:
		return false
	if not charge(peer_id, Prices.of_cart()):
		return false
	_spawn_cart(storage)
	return true


## Runs on the server. Orders for the sender's selected carts: which jobs
## (Cart.Job) and which goods (a ResourceNode.Type or Cart.ALL_GOODS).
@rpc("any_peer", "call_local", "reliable")
func request_cart_orders(unit_names: PackedStringArray, job: int, goods: int) -> void:
	if not multiplayer.is_server():
		return
	for unit in _owned_units(unit_names):
		if unit is Cart:
			(unit as Cart).set_orders(job, goods)


## Runs on the server. Adds one of the sender's camps or forges to the
## selected carts' route, or takes it off if every one of them has it
## already. An empty name clears the route.
@rpc("any_peer", "call_local", "reliable")
func request_cart_route(unit_names: PackedStringArray, building_name: String) -> void:
	if not multiplayer.is_server():
		return
	var carts: Array[Cart] = []
	for unit in _owned_units(unit_names):
		if unit is Cart:
			carts.append(unit as Cart)
	if carts.is_empty():
		return
	if building_name == "":
		for cart in carts:
			cart.route = PackedStringArray()
		return
	var building := buildings.get_node_or_null(NodePath(building_name)) as Building
	if building == null or building.owner_peer != carts[0].owner_peer or building.is_queued_for_deletion() \
			or not (building is Camp or building is Forge):
		return
	var everyone_has := true
	for cart in carts:
		everyone_has = everyone_has and cart.route.has(building_name)
	for cart in carts:
		if cart.route.has(building_name) == everyone_has:
			cart.toggle_route(building)


## Server only: a house, barracks or other producer was finished; fill its
## slots.
func _on_producer_completed(producer: Producer) -> void:
	for slot in producer.slots:
		_fill_slot(producer, slot, producer.first_delay)


## Server only: after `delay`, spawn one unit in the producer; when that
## unit dies, the slot is filled again after the producer's respawn delay.
func _fill_slot(producer: Producer, slot: int, delay: float) -> void:
	if not is_inside_tree():
		return
	var timer := get_tree().create_timer(delay * DebugSettings.timer_scale)
	producer.track_slot(slot, timer)
	await timer.timeout
	# Wait while the building is broken, its owner is at the population cap
	# or can't pay for the unit.
	var cost := Prices.of_unit(producer.unit_label()) if is_instance_valid(producer) else PackedInt32Array()
	while is_instance_valid(producer) and is_active(producer.owner_peer) and not _can_fill(producer, cost):
		producer.set_slot_state(slot, Producer.SLOT_WAITING)
		await get_tree().create_timer(1.0).timeout
		if not is_inside_tree():
			return
	if not is_instance_valid(producer) or not is_active(producer.owner_peer) \
			or not charge(producer.owner_peer, cost):
		return
	var spot := producer.centre() + Vector2(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0))
	var unit := _spawn_unit(producer.unit_scene, producer.owner_peer, producer.team, spot, producer.loadout_of(slot))
	stats.count(producer.owner_peer, "units_made")
	unit.set_meta("home", producer)
	var barracks := producer as Barracks
	if barracks:
		outfitter.add_fresh(unit)
	if barracks == null or not barracks.has_loadout() or not outfitter.send(unit, barracks.wanted(), barracks):
		_send_to_rally(unit, producer)
	unit.tree_exiting.connect(_on_produced_unit_exiting.bind(unit, producer, slot))
	producer.set_slot_state(slot, Producer.SLOT_ALIVE)


func _can_fill(producer: Producer, cost: PackedInt32Array) -> bool:
	var troops := producer.makes_troops()
	return producer.is_working() and pop_of(producer.owner_peer, troops) < pop_cap_of(producer.owner_peer, troops) \
		and can_pay(producer.owner_peer, cost)


## Units leave the tree when they die (hp <= 0) and also when their player
## leaves; only a death frees the slot for a new one.
func _on_produced_unit_exiting(unit: Unit, producer: Producer, slot: int) -> void:
	if unit.hp <= 0 and is_instance_valid(producer) and not producer.is_queued_for_deletion():
		_fill_slot(producer, slot, producer.respawn_delay)


## Runs on the server. Right click on a building: each unit does what fits
## it and where the click landed.
##  - Enemy building: soldiers and workers hit the block clicked (or walk in
##    through a breach); carts make a priority pickup from a camp.
##  - Own building: workers build/repair when a block was clicked or it is
##    unfinished, or drop their load when the inside was clicked; carts pick
##    up from a camp or go home to the storage; soldiers walk there.
@rpc("any_peer", "call_local", "reliable")
func request_building_order(unit_names: PackedStringArray, building_name: String, point: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var building := buildings.get_node_or_null(NodePath(building_name)) as Building
	if building == null:
		return
	var block := building.block_at(point)
	var inside := building.interior_rect().has_point(point)
	for unit in _owned_units(unit_names):
		var own := unit.owner_peer == building.owner_peer
		if unit.has_method("command_pickup"):
			if building is Camp or building is Forge or (building is Armoury and not own):
				unit.command_pickup(building)
			elif own and building is Storage:
				unit.command_go_home()
			else:
				unit.command_move(point)
		elif not own:
			if block == -1 and not building.is_complete:
				block = building.next_block_to_work(unit.position)  # Any part of a blueprint.
			if building.can_be_hit(block):
				unit.command_attack_block(building, block)
			else:
				unit.command_move(point)
		elif building is Armoury and _is_troop(unit) and building.is_working():
			# Own armoury: troops from a barracks fetch its loadout.
			var from = unit.get_meta("home") if unit.has_meta("home") else null
			if not (is_instance_valid(from) and from is Barracks and outfitter.send(unit, from.wanted(), null)):
				unit.command_move(point)
		elif unit is Worker:
			var worker := unit as Worker
			if inside and worker.can_drop_in(building):
				worker.command_drop_off(building)
			elif building.needs_work() and (block != -1 or not building.is_complete):
				worker.command_build(building)
			else:
				worker.command_move(point)
		else:
			unit.command_move(point)


## Runs on the server. Places a blueprint; the sender's selected workers
## start building it (with `queued`, after their current orders: Shift
## places several buildings in a row). See buy_building.
@rpc("any_peer", "call_local", "reliable")
func request_place(type_id: int, origin: Vector2i, unit_names: PackedStringArray, door_side := 0,
		size := Vector2i.ZERO, queued := false) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var building := buy_building(sender, type_id, origin, door_side, size)
	if building == null:
		return
	if queued:
		_queued_peer = sender  # Keeps their queues.
	var owned := _owned_units(unit_names)
	_queued_peer = 0
	for unit in owned:
		if unit is Worker and queued:
			order_queue.add(unit, &"request_building_order", [building.name, building.centre()])
		elif unit is Worker:
			(unit as Worker).command_build(building)


## Server only: places a blueprint like place_building and charges its
## Prices (see charge). Returns null, charging nothing, if it doesn't fit
## or the player can't pay. Players (request_place) and the StrategicAI
## buy their buildings this way.
func buy_building(peer_id: int, type_id: int, origin: Vector2i, door_side := 0, size := Vector2i.ZERO) -> Building:
	var cost := Prices.of_building(type_id, size)
	if not can_pay(peer_id, cost):
		return null
	var building := place_building(peer_id, type_id, origin, door_side, size)
	if building:
		charge(peer_id, cost)
	return building


## Server only: places a blueprint of `type_id` for `peer_id` with its
## top-left at `origin`, or returns null if it doesn't fit. Free: tests and
## buy_building use it. `size` is a stone wall's footprint.
func place_building(peer_id: int, type_id: int, origin: Vector2i, door_side := 0, size := Vector2i.ZERO) -> Building:
	if not is_active(peer_id) or not can_place(type_id, origin, peer_id, size):
		return null
	var building := BuildingTypes.instantiate(type_id, origin, peer_id, _teams[peer_id], size)
	building.door_side = clampi(door_side, 0, 3)
	building.destroyed.connect(_release_building.bind(building))
	building.destroyed.connect(stats.count.bind(peer_id, "buildings_lost"))
	building.completed.connect(stats.count.bind(peer_id, "buildings_built"))
	if building is Storage:
		(building as Storage).received.connect(add_stock)
		(building as Storage).received.connect(stats.banked)
		(building as Storage).taken.connect(_on_storage_taken)
		building.completed.connect(_on_storage_completed.bind(building))
	elif building is Producer:
		building.completed.connect(_on_producer_completed.bind(building))
	elif building is Stable:
		building.completed.connect(_run_stable.bind(building))
	elif building is Church:
		(building as Church).researched.connect(_on_researched.bind(building))
	buildings.add_child(building, true)
	_clear_footprint(building)
	return building


## Server only: our units (and animals) standing where a building was just
## placed walk out of its footprint so it can be built.
func _clear_footprint(building: Building) -> void:
	var area := Rect2(building.position, Vector2(building.size_cells) * NavGrid.CELL)
	for unit: Unit in units.get_children():
		if (unit.owner_peer != building.owner_peer and not unit is Animal) or not area.grow(unit.radius()).has_point(unit.position):
			continue
		var exit := _nearest_outside(area.grow(NavGrid.CELL), unit.position)
		unit.command_move(exit)


func _nearest_outside(area: Rect2, point: Vector2) -> Vector2:
	var options: Array[Vector2] = [
		Vector2(area.position.x - 4.0, point.y), Vector2(area.end.x + 4.0, point.y),
		Vector2(point.x, area.position.y - 4.0), Vector2(point.x, area.end.y + 4.0),
	]
	var best := options[0]
	for option in options:
		if point.distance_to(option) < point.distance_to(best):
			best = option
	return best


## Server only: a building was removed (cancel / demolish) or destroyed.
## Goods it held drop to the ground for anyone's cart; a storage's goods
## also leave its owner's stock.
func _release_building(building: Building) -> void:
	var held := PackedInt32Array()
	if building is Storage:
		held = (building as Storage).stored
		if _stock.has(building.owner_peer):
			for type in held.size():
				_stock[building.owner_peer][type] = maxi(_stock[building.owner_peer][type] - held[type], 0)
			_send_stock(building.owner_peer)
	elif building is Camp:
		held = (building as Camp).stored
	elif building is Forge:
		held = (building as Forge).inputs
	var gear := Gear.empty()
	if building is Forge:
		gear = (building as Forge).output
	elif building is Armoury:
		gear = (building as Armoury).gear
	if building is Tannery:
		_drop_carcasses(building as Tannery)
	var total := Gear.total(gear)
	for amount in held:
		total += amount
	if total > 0:
		var pile: GoodsPile = PILE_SCENE.instantiate()
		pile.position = building.centre()
		if not held.is_empty():
			pile.stored = held.duplicate()
		pile.gear = gear.duplicate()
		piles.add_child(pile, true)


## Server only: a removed or destroyed tannery's queued carcasses fall to
## the ground round its centre, for workers or another cart.
func _drop_carcasses(tannery: Tannery) -> void:
	for i in tannery.queued():
		var carcass: Carcass = CARCASS_SCENE.instantiate()
		carcass.species = tannery.queue[i * 2]
		carcass.amount = tannery.queue[i * 2 + 1]
		carcass.position = tannery.centre() + Vector2.RIGHT.rotated(TAU * i / Tannery.QUEUE_SIZE) * NavGrid.CELL * 2.0
		resources.add_child.call_deferred(carcass, true)


## Server only: how many workers (troops=false) or troops (troops=true) the
## player has. Carts and horses don't count.
func pop_of(peer_id: int, troops: bool) -> int:
	var count := 0
	for unit: Unit in units.get_children():
		if unit.owner_peer != peer_id or unit.is_queued_for_deletion():
			continue
		if (troops and _is_troop(unit)) or (not troops and unit is Worker):
			count += 1
	return count


## The king doesn't count: he is not made, and nobody should lose a slot to him.
func _is_troop(unit: Unit) -> bool:
	return unit.can_equip() and not unit is Worker and not unit is King


## Server only: workers and troops have separate caps. Each starts at what
## the player begins with; every finished house adds its slots to the worker
## cap, every barracks to the troop cap. Removing or losing one lowers it.
func pop_cap_of(peer_id: int, troops: bool) -> int:
	if DebugSettings.no_pop_cap:
		return 9999
	var cap := BASE_TROOP_CAP if troops else BASE_WORKER_CAP
	for building: Building in buildings.get_children():
		if building is Producer and building.owner_peer == peer_id and building.is_complete \
				and not building.is_queued_for_deletion() and (building as Producer).makes_troops() == troops:
			cap += (building as Producer).slots
	return cap


func _send_pop() -> void:
	for peer_id: int in _teams:
		if peer_id < 0 or not _is_connected(peer_id):
			continue  # The AI has no screen; a player who left has none either.
		var now := [pop_of(peer_id, false), pop_cap_of(peer_id, false), pop_of(peer_id, true), pop_cap_of(peer_id, true)]
		if _pop_sent.get(peer_id) != now:
			_pop_sent[peer_id] = now
			_receive_pop.rpc_id(peer_id, now[0], now[1], now[2], now[3])


@rpc("authority", "call_local", "reliable")
func _receive_pop(workers: int, worker_cap: int, troops: int, troop_cap: int) -> void:
	pop_changed.emit(workers, worker_cap, troops, troop_cap)
