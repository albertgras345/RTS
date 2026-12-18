class_name Research
## What the church can research: each topic unlocks the next gear tier on
## one track (see Gear.Track), so the forge can make it. Tier 1 needs
## nothing. A topic costs its price when it starts (unless the debug menu's
## "Free upgrades" is on) and takes its time in a working church.

## The index is sent over the network, so only append.
const TOPICS: Array[Dictionary] = [
	{"name": "Iron weapons", "track": Gear.Track.WEAPONS, "tier": 2, "cost": [50, 0, 100, 60], "time": 40.0},
	{"name": "Steel weapons", "track": Gear.Track.WEAPONS, "tier": 3, "cost": [100, 0, 200, 150], "time": 70.0},
	{"name": "Mail and shields", "track": Gear.Track.ARMOUR, "tier": 2, "cost": [50, 0, 100, 80], "time": 40.0},
	{"name": "Plate armour", "track": Gear.Track.ARMOUR, "tier": 3, "cost": [100, 0, 200, 200], "time": 70.0},
]
const NONE := -1


static func name_of(topic: int) -> String:
	return TOPICS[topic]["name"]


static func track(topic: int) -> int:
	return TOPICS[topic]["track"]


static func tier(topic: int) -> int:
	return TOPICS[topic]["tier"]


static func cost(topic: int) -> PackedInt32Array:
	return PackedInt32Array(TOPICS[topic]["cost"])


## Seconds it takes (times the debug timer scale).
static func time(topic: int) -> float:
	return TOPICS[topic]["time"]


## True if `topic` is the next step for a player whose unlocked tiers per
## track are `tiers`.
static func is_next(topic: int, tiers: PackedInt32Array) -> bool:
	return topic >= 0 and topic < TOPICS.size() and tiers[track(topic)] == tier(topic) - 1
