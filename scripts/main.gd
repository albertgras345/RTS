extends Node
## Entry point: main menu -> lobby (host / join / vs AI) -> match. Esc in a
## match opens the pause menu (surrender, exit); F1 the debug menu. When the
## match ends (a king dies or a player surrenders) the EndScreen shows the
## result and lets the player look round the frozen map.
##
## Quick testing: pass "--host", "--join" or "--ai" (host vs computer) as user arguments
## (Debug > Customize Run Instances, after the "--" separator) to skip the lobby.
## The host can also pick the map with "--map=riverlands" / "--map=highlands"
## and its size with "--size=small" / "medium" / "large", and replay one
## exactly with "--seed=<number>" (printed when a match starts).

const MINIMAP_SCENE := preload("res://scenes/ui/minimap.tscn")
const BUILDING_PANEL_SCENE := preload("res://scenes/ui/building_panel.tscn")

@onready var game: Node2D = $Game
@onready var lobby: CanvasLayer = $Lobby
@onready var hud: CanvasLayer = $HUD
@onready var main_menu: CanvasLayer = $MainMenu
@onready var pause_menu: CanvasLayer = $PauseMenu
var debug_menu: CanvasLayer = preload("res://scenes/ui/debug_menu.tscn").instantiate()
var unit_designer := UnitDesigner.new()
var end_screen := EndScreen.new()


func _ready() -> void:
	# Added from code, not in main.tscn, to keep that file small. Same path
	# on every peer, so its RPCs reach the server.
	debug_menu.game = game
	add_child(debug_menu, true)
	main_menu.play_requested.connect(func() -> void:
		main_menu.hide()
		lobby.show())
	# Also added from code. Local only: designs are saved on this computer.
	unit_designer.name = "UnitDesigner"
	unit_designer.hide()
	add_child(unit_designer)
	main_menu.designer_requested.connect(func() -> void:
		main_menu.hide()
		unit_designer.reopen()
		unit_designer.show())
	unit_designer.closed.connect(func() -> void:
		unit_designer.hide()
		main_menu.show())
	lobby.back_requested.connect(func() -> void:
		lobby.hide()
		main_menu.show())
	pause_menu.is_placing = func() -> bool: return game.is_placing()
	pause_menu.surrender_requested.connect(_surrender)
	lobby.host_requested.connect(_host)
	lobby.ai_requested.connect(_host_vs_ai)
	lobby.join_requested.connect(_join)
	game.stock_changed.connect(hud.show_stock)
	game.pop_changed.connect(hud.show_pop)
	hud.build_requested.connect(game.start_placing)
	hud.set_units_root(game.units)
	# Lives on the HUD layer so it shows and hides with the HUD.
	var minimap: Minimap = MINIMAP_SCENE.instantiate()
	minimap.game = game
	hud.add_child(minimap)
	game.worker_selected_changed.connect(hud.set_build_menu_visible)
	var building_panel: BuildingPanel = BUILDING_PANEL_SCENE.instantiate()
	add_child(building_panel)
	move_child(building_panel, hud.get_index() + 1)  # Under the pause menu.
	game.building_selected_changed.connect(building_panel.show_building)
	var wall_menu := WallMenu.new()
	wall_menu.name = "WallMenu"
	wall_menu.selection = game.selected_building
	wall_menu.keeps = game.keeps
	wall_menu.door_requested.connect(game.add_keep_door)
	add_child(wall_menu)
	end_screen.name = "EndScreen"
	add_child(end_screen)
	end_screen.return_requested.connect(_return_to_menu)
	game.match_ended.connect(_on_match_ended)
	Network.joined_server.connect(_on_joined)
	Network.connection_failed.connect(func() -> void: lobby.set_status("Could not connect."))
	Network.server_closed.connect(_back_to_lobby)

	# Command-line shortcuts only apply at start-up, not after a surrender
	# or a lost connection brings us back to the menu.
	var args := OS.get_cmdline_user_args() if not Engine.has_meta("started") else PackedStringArray()
	Engine.set_meta("started", true)
	if "--ai" in args or "--host" in args or "--join" in args:
		main_menu.hide()
	if "--ai" in args:
		_host_vs_ai.call_deferred()
	elif "--host" in args:
		_host.call_deferred()
	elif "--join" in args:
		_join.call_deferred("127.0.0.1")


func _host() -> void:
	game.map_choice = lobby.map_choice()
	game.map_size_choice = lobby.map_size_choice()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			game.map_choice = GameMap.NAMES.find(arg.trim_prefix("--map=").capitalize())
		elif arg.begins_with("--size="):
			game.map_size_choice = maxi(0, GameMap.SIZE_NAMES.find(arg.trim_prefix("--size=").capitalize()))
		elif arg.begins_with("--seed="):
			game.map_seed = arg.trim_prefix("--seed=").to_int()
	var err := Network.host()
	if err != OK:
		lobby.set_status("Could not host (error %d). Is port %d in use?" % [err, Network.DEFAULT_PORT])
		return
	_enter_match()
	game.start_server()


## Hosts as usual (others can still join) and adds a computer opponent.
func _host_vs_ai() -> void:
	_host()
	if multiplayer.is_server() and Network.is_online():
		game.add_ai_player()


func _join(address: String) -> void:
	if address.is_empty():
		address = "127.0.0.1"
	var err := Network.join(address)
	if err != OK:
		lobby.set_status("Could not start client (error %d)." % err)
		return
	lobby.set_status("Connecting to %s..." % address)


func _on_joined() -> void:
	_enter_match()


func _enter_match() -> void:
	main_menu.hide()
	lobby.hide()
	hud.show()
	pause_menu.in_match = true


## You lose (the server answers with the result window). Nothing of yours
## is removed.
func _surrender() -> void:
	game.request_surrender.rpc_id(1)


func _on_match_ended(won: bool) -> void:
	pause_menu.hide()
	pause_menu.in_match = false
	end_screen.show_result(won, game.last_stats, multiplayer.get_unique_id())


## Return / Return to menu: leave the match and go back to the main menu.
## If the host leaves, the match ends for everyone still in it.
func _return_to_menu() -> void:
	Network.leave()
	get_tree().reload_current_scene()


## The host left. Once the match is over, players keep looking at the frozen
## map until they press Return to menu themselves.
func _back_to_lobby() -> void:
	if game.match_over:
		return
	get_tree().reload_current_scene()
