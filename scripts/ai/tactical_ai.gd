class_name TacticalAI
extends RefCounted
## Tactical AI: how one troop fights. Used by every Unit on the server,
## whoever owns it (a human or the StrategicAI); it never decides *what* the
## side does, only how a troop carries out its fight.
##
## - Choosing a target: when a troop picks its own target (not one its owner
##   ordered), it prefers close, wounded, dangerous enemies that few allies are
##   already hitting, and only switches when another is clearly better.
## - Melee troops surround their target: allies on the same target spread
##   round it instead of piling up on one side.
## - Ranged troops keep their distance: while reloading they step back from
##   melee enemies that come close, then shoot again.

## Seconds between a self-picked target being reconsidered.
const RETARGET_TIME := 0.5
## A new target must score this much better (in px) to replace the current one.
const SWITCH_MARGIN := 40.0
## Score penalty (px) per ally already attacking that target.
const CROWD_PENALTY := 25.0
## Score bonus (px) for a target with no hp left; scales with damage taken.
const WOUNDED_BONUS := 60.0
## Melee troops go after enemy archers first.
const RANGED_TARGET_BONUS := 30.0
## Workers come last: troops are the real threat.
const WORKER_PENALTY := 40.0
## Widest gap (radians) between neighbours surrounding one target.
const SURROUND_STEP := deg_to_rad(70.0)
## A ranged troop backs off from melee enemies closer than this.
const KITE_DISTANCE := 90.0
const KITE_STEP := 40.0


## Best enemy within `radius` for `unit` to attack, or null. With `current`,
## returns `current` unless another enemy is clearly better.
static func choose_target(unit: Unit, radius: float, current: Unit = null) -> Unit:
	var best: Unit = null
	var best_score := INF
	var candidates := UnitGrid.near(unit.get_tree(), unit.position, radius)
	if current and is_instance_valid(current) and current not in candidates:
		candidates.append(current)
	for other: Unit in candidates:
		if other == unit or not unit.is_enemy_of(other) or other.is_queued_for_deletion():
			continue
		if other is Animal and not (other as Animal).is_hostile():
			continue  # Game is hunted on orders; only dangerous animals are fought on sight.
		if other != current and unit.position.distance_to(other.position) > radius:
			continue
		var score := target_score(unit, other)
		if score < best_score:
			best = other
			best_score = score
	if current and is_instance_valid(current) and best != current \
			and best_score > target_score(unit, current) - SWITCH_MARGIN:
		return current
	return best


## Lower is better. Roughly "how far away it feels", in px.
static func target_score(unit: Unit, target: Unit) -> float:
	var score := unit.position.distance_to(target.position)
	score += CROWD_PENALTY * _attackers_of(target, unit).size()
	score -= WOUNDED_BONUS * (1.0 - clampf(float(target.hp) / target.max_hp(), 0.0, 1.0))
	if target is Worker:
		score += WORKER_PENALTY
	elif target.is_ranged() and not unit.is_ranged():
		score -= RANGED_TARGET_BONUS
	return score


## Where `unit` should stand this frame while fighting `target`.
static func fighting_position(unit: Unit, target: Unit) -> Vector2:
	if unit.is_ranged():
		return _ranged_position(unit, target)
	return _surround_position(unit, target)


static func _ranged_position(unit: Unit, target: Unit) -> Vector2:
	if unit.is_reloading():
		var threat := _nearest_melee_threat(unit)
		if threat:
			return unit.position + (unit.position - threat.position).normalized() * KITE_STEP
	var reach := unit.attack_range()
	if unit.position.distance_to(target.position) <= reach * 0.95:
		return unit.position  # In range: shoot from here.
	return target.position + (unit.position - target.position).normalized() * reach * 0.85


## A spot on a ring round the target, spread out from the other melee allies
## on the same target and keeping their order round it so nobody crosses.
## Never further out than the unit already is: melee troops don't back off.
## Each attacker keeps its spot (an angle round the target) until the fight
## changes: another target, or an attacker joins or leaves. Working it out
## again every frame from where everyone stands made big fights jitter.
static func _surround_position(unit: Unit, target: Unit) -> Vector2:
	var attackers := _attackers_of(target, null).filter(func(u: Unit) -> bool: return not u.is_ranged())
	if unit not in attackers:
		attackers.append(unit)
	var touching := target.radius() + unit.radius() + 2.0
	var ring := maxf(unit.attack_range() * 0.7, touching)
	# Already closer than the ring: hold that distance instead of stepping
	# back, so a troop holding a gap doesn't give way when the enemy reaches it.
	ring = maxf(minf(ring, unit.position.distance_to(target.position)), touching)
	if attackers.size() == 1:
		return target.position + (unit.position - target.position).normalized() * ring
	var fight := _fight_id(target, attackers)
	if unit.surround_fight == fight:
		return target.position + Vector2.from_angle(unit.surround_angle) * ring

	var mean_dir := Vector2.ZERO
	for attacker: Unit in attackers:
		mean_dir += (attacker.position - target.position).normalized()
	var mean_angle := mean_dir.angle()
	var relative := func(u: Unit) -> float:
		return wrapf((u.position - target.position).angle() - mean_angle, -PI, PI)
	attackers.sort_custom(func(a: Unit, b: Unit) -> bool: return relative.call(a) < relative.call(b))
	var step := minf(TAU / attackers.size(), SURROUND_STEP)
	var index := attackers.find(unit)
	var angle := mean_angle + (index - (attackers.size() - 1) / 2.0) * step
	unit.surround_fight = fight
	unit.surround_angle = angle
	return target.position + Vector2.from_angle(angle) * ring


## Same number for the same target and the same set of attackers.
static func _fight_id(target: Unit, attackers: Array) -> int:
	var ids: Array[int] = []
	for attacker: Unit in attackers:
		ids.append(attacker.get_instance_id())
	ids.sort()
	ids.push_front(target.get_instance_id())
	return hash(ids)


## Allies of `target`'s enemies (other than `except`) currently attacking it.
static func _attackers_of(target: Unit, except: Unit) -> Array[Unit]:
	var out := UnitGrid.attackers_of(target)
	out.erase(except)
	return out


static func _nearest_melee_threat(unit: Unit) -> Unit:
	var best: Unit = null
	var best_dist := KITE_DISTANCE
	for other: Unit in UnitGrid.near(unit.get_tree(), unit.position, KITE_DISTANCE):
		if not unit.is_enemy_of(other) or other is Worker or other.damage() <= 0 or other.is_ranged() \
				or other.is_queued_for_deletion():
			continue
		var dist := unit.position.distance_to(other.position)
		if dist < best_dist:
			best = other
			best_dist = dist
	return best
