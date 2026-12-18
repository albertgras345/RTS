extends SceneTree
## Headless test: a troop on foot stands still while it attacks, even when
## ordered to move; a mounted troop keeps moving.
## Run: godot --headless --path . -s tests/test_attack_root.gd
## Exits with code 0 if every check passes, 1 otherwise.

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")

var _world: Node2D
var _failures: PackedStringArray = []
var _foot: Unit
var _rider: Unit
var _enemy: Unit
var _frames := 0
## Well inside the map: NavGrid.clamp_to_map keeps units off the edges.
const ORIGIN := Vector2(800, 800)
var _foot_start := Vector2.ZERO
var _rider_start := Vector2.ZERO
var _foot_moved_while_rooted := false
var _foot_left := false


func _initialize() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	_enemy = _spawn(2, 1, ORIGIN + Vector2(30, 0), false)
	_enemy.hp = 10000
	_foot = _spawn(1, 0, ORIGIN, false)
	_rider = _spawn(1, 0, ORIGIN + Vector2(0, 20), true)
	_enemy.set_physics_process(false)


func _spawn(peer: int, team: int, pos: Vector2, mounted: bool) -> Unit:
	var unit: Unit = UNIT_SCENE.instantiate()
	unit.owner_peer = peer
	unit.team = team
	unit.position = pos
	_world.add_child(unit, true)
	if mounted:
		unit.equip(Equipment.Weapon.AXE, Equipment.Armor.NONE, Equipment.Shield.NONE)
		unit.mounted = true
	return unit


func _physics_process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_foot.command_attack(_enemy)
		_rider.command_attack(_enemy)
		return false
	if _frames == 2:
		# Both struck last frame; now order them away.
		_check(_foot.is_rooted(), "troop on foot should be rooted right after attacking")
		_check(not _rider.is_rooted(), "mounted troop should never be rooted")
		_foot_start = _foot.position
		_rider_start = _rider.position
		_foot.command_move(ORIGIN + Vector2(-400, 0))
		_rider.command_move(ORIGIN + Vector2(-400, 20))
		return false
	if _foot.is_rooted() and _foot.position.distance_to(_foot_start) > 0.5:
		_foot_moved_while_rooted = true
	if not _foot.is_rooted() and _foot.position.distance_to(_foot_start) > 5.0:
		_foot_left = true
	if _frames == 3:
		_check(_rider.position.distance_to(_rider_start) > 0.5, "mounted troop should move right after attacking")
	if _frames < 90:
		return false
	_check(not _foot_moved_while_rooted, "troop on foot must not walk while attacking")
	_check(_foot_left, "troop on foot should carry out the move order after the attack")
	_finish()
	return true


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("test_attack_root: PASS (%d frames)" % _frames)
	else:
		for f in _failures:
			printerr("test_attack_root: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
