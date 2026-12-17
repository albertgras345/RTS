extends Node
## Entry point: shows the lobby, then starts the match.
##
## Quick testing: pass "--host", "--join" or "--ai" (host vs computer) as user arguments
## (Debug > Customize Run Instances, after the "--" separator) to skip the lobby.

@onready var game: Node2D = $Game
@onready var lobby: CanvasLayer = $Lobby
@onready var hud: CanvasLayer = $HUD


func _ready() -> void:
	lobby.host_requested.connect(_host)
	lobby.ai_requested.connect(_host_vs_ai)
	lobby.join_requested.connect(_join)
	game.stock_changed.connect(hud.show_stock)
	game.pop_changed.connect(hud.show_pop)
	hud.build_requested.connect(game.start_placing)
	game.worker_selected_changed.connect(hud.set_build_menu_visible)
	Network.joined_server.connect(_on_joined)
	Network.connection_failed.connect(func() -> void: lobby.set_status("Could not connect."))
	Network.server_closed.connect(_back_to_lobby)

	var args := OS.get_cmdline_user_args()
	if "--ai" in args:
		_host_vs_ai.call_deferred()
	elif "--host" in args:
		_host.call_deferred()
	elif "--join" in args:
		_join.call_deferred("127.0.0.1")


func _host() -> void:
	var err := Network.host()
	if err != OK:
		lobby.set_status("Could not host (error %d). Is port %d in use?" % [err, Network.DEFAULT_PORT])
		return
	lobby.hide()
	hud.show()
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
	lobby.hide()
	hud.show()


func _back_to_lobby() -> void:
	get_tree().reload_current_scene()
