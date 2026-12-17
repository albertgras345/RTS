extends SceneTree
## Headless pathfinding test, no network (offline peer = server).
## Run: godot --headless --path . -s tests/test_pathfinding.gd
## A soldier is sent to the far side of a wall of trees. It must walk round
## the wall (never through a tree) and arrive.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const RESOURCE_SCENE := preload("res://scenes/economy/resource_node.tscn")
const MAX_FRAMES := 3000
const GOAL := Vector2(400, 0)
const WALL_X := 200.0
## Allowed overlap with a tree for a frame (separation fixes it next frame).
const TOLERANCE := 2.0

var _frames := 0
var _soldier: Unit
var _trees: Array[ResourceNode] = []
var _worst_overlap := 0.0


func _initialize() -> void:
	var world := Node2D.new()
	root.add_child(world)
	for y in range(-168, 169, 28):
		var tree: ResourceNode = RESOURCE_SCENE.instantiate()
		tree.type = ResourceNode.Type.WOOD
		tree.position = Vector2(WALL_X, y)
		world.add_child(tree, true)
		_trees.append(tree)

	_soldier = UNIT_SCENE.instantiate()
	_soldier.owner_peer = 1
	_soldier.position = Vector2.ZERO
	world.add_child(_soldier, true)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		# Not in _initialize: the unit's _ready() would reset its move target.
		_soldier.command_move(GOAL)
	for tree in _trees:
		var overlap := tree.radius() + _soldier.radius() - _soldier.position.distance_to(tree.position)
		_worst_overlap = maxf(_worst_overlap, overlap)
	var arrived := _soldier.position.distance_to(GOAL) <= Unit.ARRIVE_DISTANCE
	if not arrived and _frames < MAX_FRAMES:
		return false

	var failures: PackedStringArray = []
	if not arrived:
		failures.append("soldier did not arrive (stopped at %s)" % _soldier.position)
	if _worst_overlap > TOLERANCE:
		failures.append("soldier walked into a tree (overlap %.1f px)" % _worst_overlap)
	if failures.is_empty():
		print("test_pathfinding: PASS (%d frames)" % _frames)
	else:
		for f in failures:
			printerr("test_pathfinding: FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
	return true
