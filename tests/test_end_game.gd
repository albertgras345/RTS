extends SceneTree
## Kings, defeat and the frozen end of the match.
## Run: godot --headless --path . -s tests/test_end_game.gd
## Exits with code 0 if every check passes, 1 otherwise.
##  1. Host vs AI: each player has one king, who doesn't count as a troop.
##  2. The AI's king dies: the host gets "won", the match is over, nothing
##     else is removed, everything is frozen and orders are refused.
##  3. A new match: the host surrenders and gets "lost"; again nothing is
##     removed and the match freezes.
##  4. The result carries the match stats (a column per player in the end
##     screen): the AI's dead king counts as a unit lost, our spending too.

const PORT := 17790

var _main: Node
var _game: Node
var _phase := 0
var _frames := 0
var _results: Array[bool] = []
var _units_before := 0
var _failures: PackedStringArray = []


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			_start_match()
			_phase = 1
		1:
			# 1. One king each, outside the troop count.
			var kings := _kings()
			_check(kings.size() == 2, "each player should have one king, got %d" % kings.size())
			var ai_king: King = null
			for king in kings:
				_check(king.hp == King.KING_HP, "a king starts at full hp")
				if king.owner_peer == _game.AI_PEER_ID:
					ai_king = king
			_check(_game.pop_of(1, true) == _game.STARTING_TROOPS.size(), "the king shouldn't count as a troop")
			_check(load("res://scripts/ui/unit_panel.gd").unit_name(kings[0]) == "King", "the panel should call him King")
			if ai_king == null:
				return _finish()
			_game.spend(1, Prices.of_building(0))  # Spend something.
			# 2. Kill the AI's king.
			_units_before = _game.units.get_child_count()
			ai_king.take_damage(10000, null)
			_frames = 0
			_phase = 2
		2:
			if _frames < 3:
				return false
			_check(_results == [true], "the host should get 'won', got %s" % [_results])
			_check(_game.match_over, "the match should be over")
			_check(_game.units.get_child_count() == _units_before - 1, "only the dead king should be gone")
			_check(_game.units.process_mode == Node.PROCESS_MODE_DISABLED, "units should be frozen")
			_check(_game.buildings.process_mode == Node.PROCESS_MODE_DISABLED, "buildings should be frozen")
			_check(not _game.has_node("AI"), "the AI should stop playing")
			var troop := _own_troop()
			var before: Vector2 = troop.position
			_game.request_move(PackedStringArray([troop.name]), before + Vector2(200, 0))
			_check(not _game.is_active(1), "nobody plays once the match is over")
			_check(troop.position == before, "orders should be refused after the match")
			_check(_main.get_node("EndScreen").visible, "the result window should show")
			# 4. Stats.
			var players: Array = _game.last_stats.get("players", [])
			_check(players.size() == 2, "stats should have both players, got %s" % [_game.last_stats])
			for entry: Dictionary in players:
				if entry["peer"] == _game.AI_PEER_ID:
					_check(entry["units_lost"] == 1, "the AI lost one unit (its king), got %d" % entry["units_lost"])
				else:
					_check(MatchStats.cell(entry, "spent") == str(Gear.total(Prices.of_building(0))), "our spending counted, got %s" % MatchStats.cell(entry, "spent"))
			var table: GridContainer = _main.get_node("EndScreen").find_child("Stats", true, false)
			_check(table != null and table.columns == 3 and table.get_child_count() == 3 * (MatchStats.ROWS.size() + 1),
				"the end screen should show a stats table with a column per player")
			_main.get_node("EndScreen").view_map()
			_check(_main.get_node("EndScreen").is_reviewing(), "View map leaves the corner button")
			# 3. A fresh match, then surrender.
			_main.queue_free()
			root.get_node("Network").leave()
			_frames = 0
			_phase = 3
		3:
			if _frames < 2:
				return false
			_results.clear()
			_start_match()
			_frames = 0
			_phase = 4
		4:
			if _frames < 2:
				return false
			_units_before = _game.units.get_child_count()
			_game.request_surrender()
			_frames = 0
			_phase = 5
		5:
			if _frames < 3:
				return false
			_check(_results == [false], "the host should get 'lost', got %s" % [_results])
			_check(_game.match_over, "a 1 v 1 ends when one player surrenders")
			_check(_game.units.get_child_count() == _units_before, "surrender should remove nothing")
			_check(_kings().size() == 2, "both kings stay on the map")
			return _finish()
	return false


func _start_match() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	_game = _main.get_node("Game")
	_game.match_ended.connect(func(won: bool) -> void: _results.append(won))
	_game.king_look_path = "user://test_end_game_no_king_look.json"  # Not this computer's own king.
	if root.get_node("Network").host(PORT) != OK:
		_check(false, "could not host")
	_main.get_node("Lobby").hide()
	_game.start_server()
	_game.add_ai_player()


func _kings() -> Array[King]:
	var kings: Array[King] = []
	for unit in _game.units.get_children():
		if unit is King and not unit.is_queued_for_deletion():
			kings.append(unit)
	return kings


func _own_troop() -> Unit:
	for unit: Unit in _game.units.get_children():
		if unit.owner_peer == 1 and not unit is Worker and not unit is King:
			return unit
	return null


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
		printerr("FAIL: " + message)


func _finish() -> bool:
	if _failures.is_empty():
		print("test_end_game: all checks passed")
		quit(0)
	else:
		quit(1)
	return true
