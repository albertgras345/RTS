extends SceneTree
## Headless test of stone and metal blocks (ResourceNode), no network.
## Run: godot --headless --path . -s tests/test_resource_blocks.gd
## Exits with code 0 if every check passes, 1 otherwise.
## A 3 x 3 rock of stone blocks (map tiles of 2 x 2 cells) on a NavGrid:
## - every block is solid for pathfinding, a tree is not,
## - the middle block is not exposed; a worker sent to it mines an outer one,
## - a mined-out block breaks and opens its cell, which exposes the middle.

const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const CENTRE := Vector2i(10, 10)

var _failures := 0
var _frames := 0
var _nav: NavGrid
var _blocks: Dictionary[Vector2i, ResourceNode] = {}
var _tree: ResourceNode


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + what)


## `cell` is a map tile here.
func _make(type: ResourceNode.Type, cell: Vector2i) -> ResourceNode:
	var node: ResourceNode = RESOURCE_SCENE.instantiate()
	node.type = type
	node.position = GameMap.tile_centre(cell)
	root.add_child(node)
	return node


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_nav = NavGrid.new()
		root.add_child(_nav)
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				_blocks[CENTRE + Vector2i(dx, dy)] = _make(ResourceNode.Type.STONE, CENTRE + Vector2i(dx, dy))
		_tree = _make(ResourceNode.Type.WOOD, Vector2i(20, 10))
	elif _frames == 2:
		for tile: Vector2i in _blocks:
			for offset: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				_check(not _nav.is_walkable(tile * 2 + offset, 1), "block %s covers its 4 cells" % tile)
		_check(_nav.is_walkable(Vector2i(40, 20), 1), "a tree is not solid")
		var middle := _blocks[CENTRE]
		_check(not middle.is_exposed(), "the middle block is inside the rock")
		_check(_blocks[CENTRE + Vector2i.LEFT].is_exposed(), "an outer block is exposed")
		var target := middle.harvest_target()
		_check(target != middle and target.is_exposed(), "a worker sent to the middle mines an outer block")
		var left := _blocks[CENTRE + Vector2i.LEFT]
		_check(left.take(1000) == ResourceNode.START_AMOUNT[ResourceNode.Type.STONE], "a block holds its start amount")
	elif _frames == 4:
		_check(not is_instance_valid(_blocks[CENTRE + Vector2i.LEFT]), "a mined-out block breaks")
		_check(_nav.is_walkable((CENTRE + Vector2i.LEFT) * 2, 1), "its cells open")
		_check(_blocks[CENTRE].is_exposed(), "the middle block is now exposed")
		print("test_resource_blocks: %s" % ("FAIL (%d)" % _failures if _failures else "OK"))
		quit(1 if _failures else 0)
	return false
