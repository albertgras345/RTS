extends Node
## Autoload "Network": opens and closes the ENet connection.
## The server (peer id 1) is authoritative: it owns every unit and decides
## what happens. Clients only send requests (see game.gd).

signal player_joined(peer_id: int)
signal player_left(peer_id: int)
signal joined_server
signal connection_failed
signal server_closed

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 7


func _ready() -> void:
	multiplayer.peer_connected.connect(func(id: int) -> void: player_joined.emit(id))
	multiplayer.peer_disconnected.connect(func(id: int) -> void: player_left.emit(id))
	multiplayer.connected_to_server.connect(func() -> void: joined_server.emit())
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


## Start a server on this PC. The host also plays (as peer 1).
func host(port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


## Connect to a host by IP (LAN, Tailscale or public IP with port forwarding).
func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func is_online() -> bool:
	return not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)


func _on_connection_failed() -> void:
	leave()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	leave()
	server_closed.emit()
