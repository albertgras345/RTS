class_name MatchStats
extends Node
## What each player did during the match, for the end screen. Server only:
## the game reports events here (see Game) and sends snapshot() to each
## player when their match ends.

## Per player id: counters (see _blank).
var _players: Dictionary = {}
var _clock := 0.0


func _physics_process(delta: float) -> void:
	_clock += delta


## Starts counting for `peer_id` under the name shown in the table.
func add_player(peer_id: int, player_name: String) -> void:
	_players[peer_id] = _blank(player_name)


## Stops the clock (the match is over).
func stop() -> void:
	set_physics_process(false)


func _blank(player_name: String) -> Dictionary:
	var zero := PackedInt32Array()
	zero.resize(ResourceNode.TYPE_NAMES.size())
	return {
		"name": player_name, "gathered": zero, "spent": zero.duplicate(),
		"units_made": 0, "units_lost": 0,
		"buildings_built": 0, "buildings_lost": 0, "research": 0,
	}


## Goods that reached one of `peer_id`'s storages.
func banked(peer_id: int, type: int, amount: int) -> void:
	if _players.has(peer_id):
		_players[peer_id]["gathered"][type] += amount


func spent(peer_id: int, cost: PackedInt32Array) -> void:
	if _players.has(peer_id):
		for type in cost.size():
			_players[peer_id]["spent"][type] += cost[type]


## Adds `amount` to counter `key` ("units_made", "buildings_built"...).
func count(peer_id: int, key: String, amount := 1) -> void:
	if _players.has(peer_id):
		_players[peer_id][key] += amount


## What the end screen shows: {"time": seconds, "players": [{"peer": id,
## "name": ..., counters...}]}. Plain data, sent over the network.
func snapshot() -> Dictionary:
	var players: Array = []
	for peer_id: int in _players:
		var entry: Dictionary = _players[peer_id].duplicate(true)
		entry["peer"] = peer_id
		players.append(entry)
	return {"time": _clock, "players": players}


## Rows of the end screen table: [label, key]; a key with a resource index
## after a colon ("gathered:2") reads one entry of an array.
const ROWS: Array = [
	["Units made", "units_made"], ["Units lost", "units_lost"],
	["Buildings built", "buildings_built"], ["Buildings lost", "buildings_lost"],
	["Research done", "research"],
	["Wood gathered", "gathered:0"], ["Stone gathered", "gathered:1"],
	["Food gathered", "gathered:2"], ["Metal gathered", "gathered:3"],
	["Goods spent", "spent"],
]


## The value of row `key` for one player entry of a snapshot, as text.
static func cell(entry: Dictionary, key: String) -> String:
	var parts := key.split(":")
	var value = entry.get(parts[0], 0)
	if parts.size() > 1 and value is PackedInt32Array:
		return str(value[int(parts[1])])
	if value is PackedInt32Array:
		var total := 0
		for amount: int in value:
			total += amount
		return str(total)
	return str(value)
