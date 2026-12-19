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
## A troop on foot stands still this long each time it attacks (the swing or
## the shot), even if ordered to move; it walks on once it ends. Troops on
## horseback attack on the move.
const ATTACK_ROOT_TIME := 0.4
## Share of the overlap each of two still allies moves apart per frame: a
## gentle push, so a group that stops spreads out over a few frames.
const ALLY_PUSH := 0.15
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

## Direction the unit faces (radians, 0 = right): towards what it fights,
## else where it walks. A shield only blocks hits from the front.
@export var facing := 0.0:
	set(value):
		facing = value
		queue_redraw()

## Server only: the shield this troop had when it broke, so it can get the
## same one back paying only for it (restore_shield). NONE if nothing lost.
var lost_shield := Equipment.Shield.NONE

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
## Seconds left of standing still for the attack just made (ATTACK_ROOT_TIME).
var _root_time := 0.0
## Damage below a whole hp point, kept for the next hit.
var _damage_carry := 0.0
## Shield blocks and breaks. Seed it for repeatable fights (tests).
var rng := RandomNumberGenerator.new()
var _path := PackedVector2Array()
var _path_goal := Vector2.INF
var _repath_timer := 0.0
## Server only: this unit walked this frame (or last frame, until its own
## tick runs). Walking units pass through allies and are blocked by enemies.
var _walked := false
## Server only, kept by TacticalAI: this unit's claimed spot round its melee
## target (an angle), and which fight it was worked out for.
var surround_angle := 0.0
var surround_fight := 0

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
	_root_time = maxf(_root_time - delta, 0.0)

	if not is_instance_valid(_attack_target) or _attack_target.is_queued_for_deletion():
		_attack_target = null
	if not is_instance_valid(_attack_building) or not _attack_building.can_be_hit(_attack_block):
		_attack_building = null
		_attack_block = -1
	var before := position
	_walked = false
	if _server_tick(delta):
		_face(before)
		_separate()
		return
	if _root_time > 0.0:
		# Mid-attack on foot: stand still (not even pushed); orders wait
		# until it ends.
		_face(before)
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

	_face(before)
	_separate()


## Server only: face what we fight, else the way we walked this frame.
func _face(before: Vector2) -> void:
	var dir := Vector2.ZERO
	if is_attacking():
		dir = _attack_target.position - position
	elif is_instance_valid(_attack_building):
		dir = _attack_building.block_centre(_attack_block) - position
	else:
		dir = position - before
	# Small changes aren't worth replicating.
	if dir.length() > 0.5 and absf(angle_difference(facing, dir.angle())) > 0.05:
		facing = dir.angle()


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
## nothing) if the loadout isn't allowed, e.g. a bow with a shield, or a
## two-handed weapon on horseback. Clears any lost shield.
func equip(new_weapon: Equipment.Weapon, new_armor: Equipment.Armor, new_shield: Equipment.Shield) -> bool:
	if not can_equip() or not Equipment.is_valid(new_weapon, new_armor, new_shield, mounted):
		return false
	weapon = new_weapon
	armor = new_armor
	shield = new_shield
	lost_shield = Equipment.Shield.NONE
	return true


## Server only: give back the shield that broke (the caller charges for
## it). False if none was lost or it can't be carried with today's weapon.
func restore_shield() -> bool:
	if lost_shield == Equipment.Shield.NONE or not Equipment.is_valid(weapon, armor, lost_shield, mounted):
		return false
	shield = lost_shield
	lost_shield = Equipment.Shield.NONE
	return true


## Server only: a troop with a one-handed weapon (or none) can ride.
func can_mount() -> bool:
	return can_equip() and not mounted and Equipment.hands(weapon) == 1


## Server only: hit by `attacker`'s weapon. Uses the attacker's damage type
## that does most against our armour; a frontal hit may be blocked.
func take_hit(attacker: Unit) -> void:
	_receive(attacker.damage_by_type(), attacker)


## Server only: `amount` of blunt damage, e.g. from a test or a trap. Armour
## takes its share; with an `attacker` in front, the shield may block it.
func take_damage(amount: int, attacker: Unit) -> void:
	_receive([0.0, 0.0, float(amount)], attacker)


func _receive(by_type: Array, attacker: Unit) -> void:
	var hit := Equipment.best_hit(by_type, armor)
	var amount: float = hit[1]
	if _blocks(attacker):
		amount = amount * Equipment.BLUNT_THROUGH_BLOCK if hit[0] == Equipment.DamageType.BLUNT else 0.0
		if rng.randf() < Equipment.BREAK_CHANCE:
			lost_shield = shield
			shield = Equipment.Shield.NONE
	# Whole hp points only; keep the fraction for the next hit.
	_damage_carry += amount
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


## Server only: whether our shield stops this hit: the attacker must be in
## front of us, then it's a roll of BLOCK_CHANCE.
func _blocks(attacker: Unit) -> bool:
	if shield == Equipment.Shield.NONE or not is_instance_valid(attacker):
		return false
	var to_attacker := (attacker.position - position).angle()
	if absf(angle_difference(facing, to_attacker)) > Equipment.FRONT_ARC / 2.0:
		return false
	return rng.randf() < Equipment.BLOCK_CHANCE


## Walk towards `point` along the nav grid; returns true once within
## `stop_distance`. Re-plans when the goal moves or every so often, so it
## reacts to doors opening and walls breaking.
func _walk_to(point: Vector2, stop_distance: float, delta: float) -> bool:
	if position.distance_to(point) <= stop_distance:
		return true
	_walked = true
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


## Highest raw damage of any type; buildings take this.
func damage() -> int:
	return Equipment.damage(weapon)


## Raw damage by type [cutting, piercing, blunt]. Unarmed units (and Worker,
## Cart, Horse, which override damage()) hit with damage() as blunt.
func damage_by_type() -> Array:
	if weapon == Equipment.Weapon.NONE:
		return [0.0, 0.0, float(damage())]
	return Equipment.damage_by_type(weapon)


## Walking speed: everything carried slows the troop down.
func speed() -> float:
	var on_foot := SPEED - Equipment.weight(weapon, armor, shield)
	return on_foot * MOUNTED_SPEED_FACTOR if mounted else on_foot


## Centre-to-centre distance from which this unit can hit.
func attack_range() -> float:
	return Equipment.reach(weapon)


## Seconds between attacks (or shots): the weapon's speed, slowed by stiff
## armour. It keeps running while the troop moves.
func attack_cooldown() -> float:
	return Equipment.cooldown(weapon, armor)


## Idle units attack enemies that come this close.
func aggro_range() -> float:
	return Equipment.aggro(weapon)


func is_ranged() -> bool:
	return Equipment.is_ranged(weapon)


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


## Server only: standing still to finish an attack (on foot only).
func is_rooted() -> bool:
	return _root_time > 0.0


## Server only: between two attacks.
func is_reloading() -> bool:
	return _cooldown > 0.0


func is_mine() -> bool:
	return owner_peer == multiplayer.get_unique_id()


func is_enemy_of(other: Unit) -> bool:
	return other.owner_peer != owner_peer


func _strike(target: Unit) -> void:
	_cooldown = attack_cooldown()
	_root()
	_show_attack.rpc(target.position)
	target.take_hit(self)


func _strike_block(building: Building, index: int) -> void:
	_cooldown = attack_cooldown()
	_root()
	_show_attack.rpc(building.block_centre(index))
	building.damage_block(index, damage())


## Troops on foot stop for the attack; riders keep going. Workers, carts and
## animals aren't troops and keep moving as before.
func _root() -> void:
	if can_equip() and not mounted:
		_root_time = minf(ATTACK_ROOT_TIME, attack_cooldown())


## Server only: walked this frame (see _walked).
func is_walking() -> bool:
	return _walked


## Server only: standing its ground while fighting (melee or shooting). Holding
## units are never pushed by allies, nor by enemies that walk into them.
func is_holding() -> bool:
	return not _walked and (is_attacking() or _attack_building != null)


## Moves this unit out of the units it overlaps. Each unit only moves itself;
## how much of an overlap it takes depends on both units (`_yield_to`):
## - Allies: a walking unit passes through allies, and nobody is shoved by
##   an ally walking past. Still allies push each other gently apart, and a
##   unit holding its ground is not pushed by allies that aren't.
## - Enemies block: a unit walking into a still enemy is pushed all the way
##   out (so it stops or slides along its edge); the still one doesn't move.
## Never pushes a unit into a cell it can't walk on (only the push is
## undone, not the unit's own movement this frame), and keeps it on the map.
func _separate() -> void:
	var before := position
	var tree := get_tree()
	for other: Unit in UnitGrid.near(tree, position, radius() + UnitGrid.max_radius(tree)):
		if other == self:
			continue
		var away := position - other.position
		var dist := away.length()
		var min_dist := radius() + other.radius()
		if dist >= min_dist:
			continue
		var share := _yield_to(other)
		if share <= 0.0:
			continue
		# Exactly on top of each other: split along a fixed, per-unit direction.
		var dir := away / dist if dist > 0.01 else Vector2.from_angle(float(get_instance_id() % 628) / 100.0)
		position += dir * (min_dist - dist) * share
	var nav := _nav()
	if nav and not nav.is_walkable(NavGrid.cell_of(position), owner_peer) \
			and nav.is_walkable(NavGrid.cell_of(before), owner_peer):
		position = before
	# Nothing (a push, a flee, a stray goal) may carry a unit off the map.
	position = NavGrid.clamp_to_map(position)


## Share (0 to 1) of the overlap with `other` that this unit moves out of.
func _yield_to(other: Unit) -> float:
	var walking := is_walking()
	var other_walking := other.is_walking()
	if not is_enemy_of(other):
		if walking or other_walking:
			return 0.0
		if is_holding() != other.is_holding():
			return 0.0 if is_holding() else ALLY_PUSH * 2.0
		return ALLY_PUSH
	if walking != other_walking:
		return 1.0 if walking else 0.0
	if not walking and is_holding() != other.is_holding():
		return 0.0 if is_holding() else 1.0
	return 0.5


## Visual only, sent by the server to everyone.
@rpc("authority", "call_local", "unreliable")
func _show_attack(target_position: Vector2) -> void:
	_flash_to = target_position
	_flash_time = attack_visual_time()
	queue_redraw()


func _draw() -> void:
	var colour := TEAM_COLOURS[team % TEAM_COLOURS.size()]
	var r := radius()
	# A team-coloured spot on the ground, then the sprite (horses turn to
	# `facing`; people stay upright).
	draw_spot(self, Vector2.ZERO, 1.0, r, colour)
	_draw_under()
	var path := Sprites.unit_sprite(self)
	var angle := facing + Sprites.FACING_OFFSET if Sprites.turns_with_facing(path) else 0.0
	Sprites.draw_centred(self, path, Vector2.ZERO, angle, colour)
	if selected:
		draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 32, Color.WHITE, 2.0)
	_draw_extra()
	if hp < max_hp() or selected:
		_draw_health_bar()
	if _flash_time > 0.0:
		_draw_attack(to_local(_flash_to), 1.0 - _flash_time / attack_visual_time())


## Draws under the sprite (above the ground spot). King overrides it (cape).
func _draw_under() -> void:
	pass


## Draws what the sprite doesn't show. Worker and Horse override it. The
## sprite already shows the weapon class; a shield is a small icon on the
## left arm, and armour a ring in its colour (thicker each tier).
func _draw_extra() -> void:
	draw_gear(self, Vector2.ZERO, 1.0, radius(), armor, shield, facing, TEAM_COLOURS[team % TEAM_COLOURS.size()])


## Draws a troop on foot with this loadout exactly as a match shows it,
## centred on `at` and `zoom` times bigger. The unit designer's preview uses
## it, so what you design is what you get.
static func draw_troop(canvas: CanvasItem, at: Vector2, zoom: float, weapon_: Equipment.Weapon,
		armor_: Equipment.Armor, shield_: Equipment.Shield, team_colour: Color, facing_ := 0.0) -> void:
	draw_spot(canvas, at, zoom, RADIUS, team_colour)
	Sprites.draw_centred(canvas, Sprites.troop_sprite(weapon_), at, 0.0, team_colour, zoom)
	draw_gear(canvas, at, zoom, RADIUS, armor_, shield_, facing_, team_colour)


## The team-coloured spot on the ground under a unit of radius `r`.
static func draw_spot(canvas: CanvasItem, at: Vector2, zoom: float, r: float, team_colour: Color) -> void:
	canvas.draw_circle(at, r * zoom, Color(team_colour, 0.35))
	canvas.draw_arc(at, r * zoom, 0.0, TAU, 24, Color(team_colour, 0.8), 1.5 * zoom)


## Armour ring and shield icon (see _draw_extra).
static func draw_gear(canvas: CanvasItem, at: Vector2, zoom: float, r: float, armor_: Equipment.Armor,
		shield_: Equipment.Shield, facing_: float, team_colour: Color) -> void:
	if armor_ != Equipment.Armor.NONE:
		var width := 0.5 + Equipment.tier(armor_) * 0.75
		canvas.draw_arc(at, (r + 1.5) * zoom, 0.0, TAU, 24, Equipment.armor_colour(armor_), width * zoom)
	if shield_ != Equipment.Shield.NONE:
		var offset := Vector2(r * 0.55, -r * 0.65).rotated(facing_) * zoom
		Sprites.draw_centred(canvas, "icons/shield", at + offset, 0.0, team_colour, 0.3 * zoom)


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
