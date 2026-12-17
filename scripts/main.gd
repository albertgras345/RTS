extends Node
## Entry point: shows the lobby, then starts the match.
##
## Quick testing: pass "--host" or "--join" as user arguments
## (Debug > Customize Run Instances, after the "--" separator) to skip the lobby.

@onready var game: Node2D = $Game
@onready var lobby: CanvasLayer = $Lobby
@onready var hud: CanvasLayer = $HUD


func _ready() -> void:
	lobby.host_requested.connect(_host)
	lobby.join_requested.connect(_join)
	game.stock_changed.connect(hud.show_stock)
	hud.build_requested.connect(game.start_placing)
	game.worker_selected_changed.connect(hud.set_build_menu_visible)
	Network.joined_server.connect(_on_joined)
	Network.connection_failed.connect(func() -> void: lobby.set_status("Could not connect."))
	Network.server_closed.connect(_back_to_lobby)

	var args := OS.get_cmdline_user_args()
	if "--host" in args:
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
