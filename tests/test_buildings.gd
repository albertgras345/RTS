extends SceneTree
## Headless test of walled buildings and pathfinding.
## Run: godot --headless --path . -s tests/test_buildings.gd
##  - the owner's path into a camp goes through the door
##  - an enemy can't path inside while the walls stand
##  - after the enemy breaks the door, it can walk in
##  - a soldier ordered to attack the door breaks it

const CAMP_SCENE := preload("res://scenes/buildings/camp.tscn")
const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const MAX_FRAMES := 3000

var _nav: NavGrid
var _camp: Camp
var _soldier: Unit
var _failures: PackedStringArray = []
var _frames := 0
var _inside: Vector2


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)
	_nav = NavGrid.new()
	world.add_child(_nav)

	_camp = CAMP_SCENE.instantiate()
	_camp.owner_peer = 1
	_camp.size_cells = Vector2i(6, 5)
	_camp.position = Vector2(Vector2i(5, 5)) * NavGrid.CELL
	world.add_child(_camp, true)
	_inside = _camp.centre()


## Path checks run on the first frame, once every node has had _ready().
func _check_paths() -> void:
	var outside := NavGrid.centre_of(Vector2i(8, 1))  # above the camp
	var door_cell := _camp.blocks()[_camp.door_index()]

	# Owner: reaches the inside, through the door.
	var own_path := _nav.find_path(1, outside, _inside)
	_check(not own_path.is_empty() and own_path[-1] == _inside, "owner should reach the inside")
	_check(_path_has_cell(own_path, door_cell), "owner's path should use the door")
	for p in own_path:
		var cell := NavGrid.cell_of(p)
		var idx := _camp.blocks().find(cell)
		_check(idx == -1 or idx == _camp.door_index(), "owner's path crosses a wall")

	# Enemy: can't get in while everything stands.
	var enemy_path := _nav.find_path(2, outside, _inside)
	_check(enemy_path.is_empty() or not _camp.interior_rect().has_point(enemy_path[-1]),
			"enemy should not reach the inside through a closed door")

	# Enemy soldier breaks the door.
	_soldier = UNIT_SCENE.instantiate()
	_soldier.owner_peer = 2
	_soldier.position = NavGrid.centre_of(Vector2i(8, 13))  # below the door
	_camp.get_parent().add_child(_soldier, true)
	_soldier.command_attack_block(_camp, _camp.door_index())


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_check_paths()
		return false
	if _camp.is_block_standing(_camp.door_index()) and _frames < MAX_FRAMES:
		return false
	_check(not _camp.is_block_standing(_camp.door_index()), "soldier should break the door")
	_check(_camp.block_hp[0] == Building.WALL_HP, "walls should be untouched")
	var path := _nav.find_path(2, _soldier.position, _inside)
	_check(not path.is_empty() and path[-1] == _inside, "enemy should walk in once the door is broken")
	if _failures.is_empty():
		print("test_buildings: PASS (door broken after %d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_buildings: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


func _path_has_cell(path: PackedVector2Array, cell: Vector2i) -> bool:
	for p in path:
		if NavGrid.cell_of(p) == cell:
			return true
	return false


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
