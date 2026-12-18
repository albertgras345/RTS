extends SceneTree
## The king's look (KingLook): cleaning what players send, saving it, and
## putting it on the king in a match.
## Run: godot --headless --path . -s tests/test_king_look.gd
## Exits with code 0 if every check passes, 1 otherwise.
##  1. KingLook rules: defaults, unknown values and bad names are cleaned,
##     a saved look comes back the same.
##  2. Host vs AI: the host's king wears the host's saved look; a look sent
##     for the AI only dresses the AI's king, cleaned; the unit panel uses
##     the king's name.

const PORT := 17791
const PATH := "user://test_king_look.json"

var _main: Node
var _game: Node
var _phase := 0
var _failures: PackedStringArray = []


func _initialize() -> void:
	_remove_file()
	_check_rules()


func _check_rules() -> void:
	var plain := KingLook.new()
	_check(plain.crown == KingLook.Crown.SPIKED and plain.metal == KingLook.Metal.GOLD and plain.cape == KingLook.Cape.NONE
			and plain.king_name.is_empty(), "the default look is the old king: spiked gold crown, no cape")

	var odd := KingLook.from_dict({"crown": "LASER", "metal": 3, "cape": "PURPLE",
			"name": "  Alfonso\nthe\tBold  " + "x".repeat(40)})
	_check(odd.crown == KingLook.Crown.SPIKED and odd.metal == KingLook.Metal.GOLD, "unknown values keep the default")
	_check(odd.cape == KingLook.Cape.PURPLE, "known values are taken")
	_check(odd.king_name.begins_with("AlfonsotheBold") and odd.king_name.length() <= KingLook.MAX_NAME_LENGTH
			and not odd.king_name.contains("\n") and not odd.king_name.contains("\t"),
			"the name is one clean line, cut at the limit: '%s'" % odd.king_name)
	_check(KingLook.from_dict("nonsense").equals(KingLook.new()), "rubbish gives the default look")
	_check(KingLook.from_dict({"name": 42}).king_name.is_empty(), "a name that isn't text is dropped")

	var look := KingLook.from_dict({"crown": "HELM", "metal": "SILVER", "cape": "BLUE", "name": "Alfonso"})
	_check(look.save(PATH) == OK, "saving should work")
	_check(KingLook.load_saved(PATH).equals(look), "a saved look comes back the same")
	_check(FileAccess.get_file_as_string(PATH).contains("\"HELM\""), "looks are saved by name, not number")
	_check(KingLook.load_saved("user://no_such_king.json").equals(KingLook.new()), "no file gives the default")


func _process(_delta: float) -> bool:
	match _phase:
		0:
			_main = load("res://scenes/main.tscn").instantiate()
			root.add_child(_main)
			_game = _main.get_node("Game")
			_game.king_look_path = PATH  # Saved in _check_rules: helm, silver, blue, Alfonso.
			if root.get_node("Network").host(PORT) != OK:
				_check(false, "could not host")
			_main.get_node("Lobby").hide()
			_game.start_server()
			_game.add_ai_player()
			_phase = 1
			return false
		1:
			var host_king := _king_of(1)
			var ai_king := _king_of(_game.AI_PEER_ID)
			if host_king == null or ai_king == null:
				_check(false, "both players should have a king")
				return _finish()
			_check(host_king.crown == KingLook.Crown.HELM and host_king.crown_metal == KingLook.Metal.SILVER
					and host_king.cape == KingLook.Cape.BLUE and host_king.king_name == "Alfonso",
					"the host's king wears the host's saved look")
			_check(ai_king.look().equals(KingLook.new()), "the AI's king keeps the default look")
			_check(load("res://scripts/ui/unit_panel.gd").unit_name(host_king) == "Alfonso",
					"the unit panel calls him by his name")

			_game.set_king_look(_game.AI_PEER_ID, {"crown": "CIRCLET", "metal": "BRONZE", "cape": "RED",
					"name": "Evil\nKing"})
			_check(ai_king.crown == KingLook.Crown.CIRCLET and ai_king.crown_metal == KingLook.Metal.BRONZE
					and ai_king.cape == KingLook.Cape.RED and ai_king.king_name == "EvilKing",
					"a sent look dresses that player's king, cleaned (got '%s')" % ai_king.king_name)
			_check(host_king.crown == KingLook.Crown.HELM and host_king.king_name == "Alfonso",
					"a look sent by one player never touches another's king")
			_game.set_king_look(_game.AI_PEER_ID, [1, 2, 3])
			_check(ai_king.look().equals(KingLook.new()), "rubbish sent gives the default look, no error")
			return _finish()
	return false


func _king_of(peer: int) -> King:
	for unit in _game.units.get_children():
		if unit is King and unit.owner_peer == peer:
			return unit
	return null


func _finish() -> bool:
	_remove_file()
	root.get_node("Network").leave()
	if _failures.is_empty():
		print("test_king_look: PASS")
	else:
		for f in _failures:
			printerr("test_king_look: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


func _remove_file() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
