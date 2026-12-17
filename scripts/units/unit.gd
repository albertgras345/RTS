class_name Unit
extends Node2D
## One unit; on its own (unit.tscn) it is a troop: an individual whose
## fighting stats come from the weapon, armour and shield it carries (see
## Equipment). Worker and Cart extend this and carry no equipment.
## Only the server moves it, fights with it and kills it; position, hp and
## equipment are replicated to clients by the MultiplayerSynchronizer in
## unit.tscn. Placeholder art is drawn in _draw() until real sprites land in
## assets/sprites/.

const SPEED := 145.0
## A troop on horseback moves this much faster.
const MOUNTED_SPEED_FACTOR := 1.5
const RADIUS := 12.0
const MAX_HP := 80
## Only used as a reference distance (e.g. by tests): a sword's reach.
const ATTACK_RANGE := 48.0
const ARRIVE_DISTANCE := 4.0
const REPATH_INTERVAL := 0.5
const HIT_FLASH_TIME := 0.12
const ARROW_FLIGHT_TIME := 0.25
const ARROW_LENGTH := 10.0
const TEAM_COLOURS: Array[Color] = [
	Color("4fa3e0"), Color("e0604f"), Color("6fcf5f"), Color("e0c84f"),
	Color("b06fe0"), Color("4fe0d0"), Color("e08f4f"), Color("d0d0d0"),
]

## Peer id of the player who controls this unit (1 = host).
@export var owner_peer: int = 1:
	set(value):
		owner_peer = value
		queue_redraw()

## Colour slot, assigned by the server when the player joins.
@export var team: int = 0:
	set(value):
		team = value
		queue_redraw()

@export var hp: int = MAX_HP:
	set(value):
		hp = value
		queue_redraw()

## Equipped items. Change them with equip() on the server. Nothing by
## default: troops get theirs from unit.tscn or equip().
@export var weapon: Equipment.Weapon = Equipment.Weapon.NONE:
	set(value):
		weapon = value
		queue_redraw()
@export var armor: Equipment.Armor = Equipment.Armor.NONE:
	set(value):
		armor = value
		queue_redraw()
@export var shield: Equipment.Shield = Equipment.Shield.NONE:
	set(value):
		shield = value
		queue_redraw()

## True once a troop has mounted a horse (see Horse); it rides until it dies.
@export var mounted := false:
	set(value):
		mounted = value
		queue_redraw()

## Local only: whether this player has the unit selected.
var selected := false:
	set(value):
		selected = value
		queue_redraw()

# Server-only state.
var _moving := false
var _attack_target: Unit = null
var _attack_building: Building = null
var _attack_block := -1
## True when the owner chose the target (keep it); false when the troop picked
## it itself (the tactical AI may switch to a better one).
var _target_ordered := false
var _retarget_timer := 0.0
var _cooldown := 0.0
## Damage below a whole hp point, kept for the next hit.
var _damage_carry := 0.0
var _path := PackedVector2Array()
var _path_goal := Vector2.INF
var _repath_timer := 0.0

# Local visual state (every peer).
var _flash_to := Vector2.ZERO
var _flash_time := 0.0


func _ready() -> void:
	add_to_group("units")
	queue_redraw()


func _process(delta: float) -> void:
	if _flash_time > 0.0:
		_flash_time -= delta
		queue_redraw()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	_cooldown = maxf(_cooldown - delta, 0.0)
	_repath_timer = maxf(_repath_timer - delta, 0.0)

	if not is_instance_valid(_attack_target) or _attack_target.is_queued_for_deletion():
		_attack_target = null
	if not is_instance_valid(_attack_building) or not _attack_building.can_be_hit(_attack_block):
		_attack_building = null
		_attack_block = -1
	if _server_tick(delta):
		_separate()
		return
	_pick_target(delta)

	if _attack_target:
		_fight(delta)
	elif _attack_building:
		var block_pos := _attack_building.block_centre(_attack_block)
		_engage(block_pos, delta, func() -> void: _strike_block(_attack_building, _attack_block))
	elif _moving:
		if _walk_to(_path_goal, ARRIVE_DISTANCE, delta):
			_moving = false

	_separate()


## Server only: idle troops find a target; self-picked targets are
## reconsidered now and then. Ordered targets are never changed.
func _pick_target(delta: float) -> void:
	if not auto_aggro() or _moving or _attack_building != null:
		return
	if _attack_target == null:
		_attack_target = TacticalAI.choose_target(self, aggro_range())
		_target_ordered = false
		_retarget_timer = TacticalAI.RETARGET_TIME
	elif not _target_ordered:
		_retarget_timer -= delta
		if _retarget_timer <= 0.0:
			_retarget_timer = TacticalAI.RETARGET_TIME
			_attack_target = TacticalAI.choose_target(self, aggro_range(), _attack_target)


## Server only: one frame of fighting `_attack_target`. The tactical AI says
## where to stand (surround it, keep distance...); hit whenever in reach.
func _fight(delta: float) -> void:
	var spot := TacticalAI.fighting_position(self, _attack_target)
	if position.distance_to(spot) > ARRIVE_DISTANCE:
		_walk_to(spot, ARRIVE_DISTANCE, delta)
	if _cooldown == 0.0 and position.distance_to(_attack_target.position) <= attack_range():
		_strike(_attack_target)


## Server only: walk to a point, ignoring enemies on the way.
func command_move(point: Vector2) -> void:
	_clear_orders()
	_moving = true
	_set_goal(point)


## Server only: chase and attack a unit.
func command_attack(target: Unit) -> void:
	_clear_orders()
	_attack_target = target
	_target_ordered = true


## Server only: hit a wall block or door of an enemy building.
func command_attack_block(building: Building, index: int) -> void:
	_clear_orders()
	_attack_building = building
	_attack_block = index


func _clear_orders() -> void:
	_moving = false
	_attack_target = null
	_attack_building = null
	_attack_block = -1
	_path = PackedVector2Array()
	_path_goal = Vector2.INF


## Server only: change what this troop carries. Returns false (and changes
## nothing) if the loadout isn't allowed, e.g. a bow with a shield.
func equip(new_weapon: Equipment.Weapon, new_armor: Equipment.Armor, new_shield: Equipment.Shield) -> bool:
	if not can_equip() or not Equipment.is_valid(new_weapon, new_armor, new_shield):
		return false
	weapon = new_weapon
	armor = new_armor
	shield = new_shield
	return true


## Server only. `amount` is the attacker's raw damage; armour (against the
## attacker's damage type) and shield take their share off it. A hit with no
## attacker counts as blunt.
func take_damage(amount: int, attacker: Unit) -> void:
	var from_ranged := is_instance_valid(attacker) and attacker.is_ranged()
	var type := attacker.damage_type() if is_instance_valid(attacker) else Equipment.DamageType.BLUNT
	# Whole hp points only; keep the fraction for the next hit.
	_damage_carry += maxf(amount - defence(type, from_ranged), 1.0)
	var lost := int(_damage_carry)
	_damage_carry -= lost
	hp -= lost
	if hp <= 0:
		queue_free()  # MultiplayerSpawner removes it on every client.
		return
	if retaliates() and _attack_target == null and _attack_building == null \
			and not _moving and is_instance_valid(attacker):
		_attack_target = attacker
		_target_ordered = false
		_retarget_timer = TacticalAI.RETARGET_TIME


## Walk towards `point` along the nav grid; returns true once within
## `stop_distance`. Re-plans when the goal moves or every so often, so it
## reacts to doors opening and walls breaking.
func _walk_to(point: Vector2, stop_distance: float, delta: float) -> bool:
	if position.distance_to(point) <= stop_distance:
		return true
	if _path_goal.distance_to(point) > NavGrid.CELL * 0.5 or _repath_timer == 0.0 or _path.is_empty():
		_set_goal(point)
	var step := speed() * delta
	while step > 0.0 and not _path.is_empty():
		var next := _path[0]
		var dist := position.distance_to(next)
		if dist <= step:
			position = next
			step -= dist
			_path.remove_at(0)
		else:
			position = position.move_toward(next, step)
			step = 0.0
	# An empty path means we're as close as the grid lets us get.
	return position.distance_to(point) <= stop_distance or _path.is_empty()


func _set_goal(point: Vector2) -> void:
	_path_goal = point
	_repath_timer = REPATH_INTERVAL
	var nav := _nav()
	_path = nav.find_path(owner_peer, position, point) if nav else PackedVector2Array([point])


## Close in on `point` and call `strike` when in range and off cooldown.
func _engage(point: Vector2, delta: float, strike: Callable) -> void:
	if position.distance_to(point) > attack_range():
		_walk_to(point, attack_range() * 0.9, delta)
	elif _cooldown == 0.0:
		strike.call()


func _nav() -> NavGrid:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("nav_grid") as NavGrid


## Stats, worked out from the equipment. Worker and Cart override them.
func max_hp() -> int:
	return MAX_HP


func damage() -> int:
	return Equipment.damage(weapon)


func speed() -> float:
	var on_foot := SPEED - Equipment.weight(armor, shield)
	return on_foot * MOUNTED_SPEED_FACTOR if mounted else on_foot


## Centre-to-centre distance from which this unit can hit.
func attack_range() -> float:
	return Equipment.reach(weapon)


func damage_type() -> Equipment.DamageType:
	return Equipment.damage_type(weapon)


## Seconds between attacks: the weapon's speed, slowed by stiff armour.
func attack_cooldown() -> float:
	return Equipment.cooldown(weapon, armor)


## Idle units attack enemies that come this close.
func aggro_range() -> float:
	return Equipment.aggro(weapon)


func is_ranged() -> bool:
	return Equipment.is_ranged(weapon)


## Damage taken off a hit of `type`.
func defence(type: Equipment.DamageType, against_ranged: bool) -> float:
	return Equipment.defence(armor, shield, type, against_ranged)


## Only troops carry equipment.
func can_equip() -> bool:
	return true


## How long the attack visual lasts on every peer.
func attack_visual_time() -> float:
	return ARROW_FLIGHT_TIME if is_ranged() else HIT_FLASH_TIME


func auto_aggro() -> bool:
	return true


func retaliates() -> bool:
	return true


func radius() -> float:
	return RADIUS


## Hook for subclasses: run their own server logic for this frame.
## Return true to skip the default move/attack behaviour.
func _server_tick(_delta: float) -> bool:
	return false


## Server only: no order to carry out (may still auto-attack next frame).
func is_idle() -> bool:
	return not _moving and not is_attacking() and _attack_building == null


## Server only.
func is_attacking() -> bool:
	return is_instance_valid(_attack_target) and not _attack_target.is_queued_for_deletion()


## Server only: who this unit is fighting, or null.
func current_target() -> Unit:
	return _attack_target if is_attacking() else null


## Server only: between two attacks.
func is_reloading() -> bool:
	return _cooldown > 0.0


func is_mine() -> bool:
	return owner_peer == multiplayer.get_unique_id()


func is_enemy_of(other: Unit) -> bool:
	return other.owner_peer != owner_peer


func _strike(target: Unit) -> void:
	_cooldown = attack_cooldown()
	_show_attack.rpc(target.position)
	target.take_damage(damage(), self)


func _strike_block(building: Building, index: int) -> void:
	_cooldown = attack_cooldown()
	_show_attack.rpc(building.block_centre(index))
	building.damage_block(index, damage())


## Push apart from overlapping units so groups don't stack on one point.
## Never pushes a unit into a cell it can't walk on (only the push is
## undone, not the unit's own movement this frame).
func _separate() -> void:
	var before := position
	for other: Unit in get_tree().get_nodes_in_group("units"):
		if other == self:
			continue
		var away := position - other.position
		var dist := away.length()
		var min_dist := radius() + other.radius()
		if dist < min_dist and dist > 0.01:
			position += away / dist * (min_dist - dist) * 0.5
	var nav := _nav()
	if nav and not nav.is_walkable(NavGrid.cell_of(position), owner_peer) \
			and nav.is_walkable(NavGrid.cell_of(before), owner_peer):
		position = before


## Visual only, sent by the server to everyone.
@rpc("authority", "call_local", "unreliable")
func _show_attack(target_position: Vector2) -> void:
	_flash_to = target_position
	_flash_time = attack_visual_time()
	queue_redraw()


func _draw() -> void:
	var colour := TEAM_COLOURS[team % TEAM_COLOURS.size()]
	var r := radius()
	if mounted:  # Placeholder until sprites: a ring for the horse.
		draw_arc(Vector2.ZERO, r + 4.0, 0.0, TAU, 24, Color.BLACK, 3.0)
	draw_circle(Vector2.ZERO, r, colour)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, colour.darkened(0.5), 2.0)
	if selected:
		draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 32, Color.WHITE, 2.0)
	_draw_extra()
	if hp < max_hp() or selected:
		_draw_health_bar()
	if _flash_time > 0.0:
		_draw_attack(to_local(_flash_to), 1.0 - _flash_time / attack_visual_time())


## Draws the equipment on top of the body. Worker and Cart override it.
func _draw_extra() -> void:
	var r := radius()
	if armor != Equipment.Armor.NONE:
		# Placeholder: a ring in the armour's colour, thicker each tier.
		var width := 1.5 + Equipment.tier(armor) * 1.5
		draw_arc(Vector2.ZERO, r * 0.6, 0.0, TAU, 20, Equipment.armor_colour(armor), width)
	match weapon:
		Equipment.Weapon.SWORD:
			draw_line(Vector2(r * 0.5, r * 0.3), Vector2(r * 1.3, -r * 0.6), Color("d8dce0"), 2.0)
		Equipment.Weapon.SPEAR:
			draw_line(Vector2(r * 0.4, r * 0.9), Vector2(r * 1.1, -r * 1.4), Color("8a5a2b"), 2.0)
			draw_circle(Vector2(r * 1.1, -r * 1.4), 2.0, Color("d8dce0"))
		Equipment.Weapon.BOW:
			var centre := Vector2(r * 0.15, 0)
			draw_arc(centre, r * 0.75, -PI / 2.6, PI / 2.6, 10, Color("5b3a1e"), 2.0)
			var tip := centre + Vector2.from_angle(PI / 2.6) * r * 0.75
			draw_line(tip, Vector2(tip.x, -tip.y), Color("f2e6c9"), 1.0)
	if shield == Equipment.Shield.ROUND:
		draw_circle(Vector2(-r * 0.75, r * 0.2), r * 0.45, Color("8a5a2b"))
		draw_arc(Vector2(-r * 0.75, r * 0.2), r * 0.45, 0.0, TAU, 12, Color("4f361f"), 1.5)


## Draws the attack towards `to` (local coordinates). `progress` goes from 0
## when the attack starts to 1 when the visual ends.
func _draw_attack(to: Vector2, progress: float) -> void:
	if not is_ranged():
		draw_line(Vector2.ZERO, to, Color(1, 0.95, 0.6), 2.0)
		return
	# The arrow flies to where the target stood (damage already landed).
	var dir := to.normalized()
	var head := to * clampf(progress, 0.0, 1.0)
	draw_line(head - dir * ARROW_LENGTH, head, Color("3b2a1a"), 2.0)
	draw_line(head, head - dir.rotated(0.5) * 4.0, Color("d0d0d0"), 1.5)
	draw_line(head, head - dir.rotated(-0.5) * 4.0, Color("d0d0d0"), 1.5)


func _draw_health_bar() -> void:
	var width := 28.0
	var top_left := Vector2(-width / 2.0, -radius() - 10.0)
	var ratio := clampf(float(hp) / max_hp(), 0.0, 1.0)
	draw_rect(Rect2(top_left, Vector2(width, 4)), Color(0, 0, 0, 0.7))
	var bar_colour := Color("6fcf5f") if ratio > 0.5 else (Color("e0c84f") if ratio > 0.25 else Color("e0604f"))
	draw_rect(Rect2(top_left, Vector2(width * ratio, 4)), bar_colour)
