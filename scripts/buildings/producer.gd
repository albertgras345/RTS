class_name Producer
extends Building
## A building that keeps a fixed number of units alive: when it is finished
## it fills its slots after `first_delay`, and each time one of its units
## dies that slot is filled again after `respawn_delay`. The game (server)
## does the spawning; this only holds the settings, which are server-only.

var unit_scene: PackedScene
var slots := 0
var first_delay := 0.0
var respawn_delay := 0.0
## Per slot, for troops: [weapon, armour, shield] (see Equipment). Empty
## for units that carry nothing.
var loadouts: Array = []
var _troops := false


func setup(entry: Dictionary) -> void:
	unit_scene = entry["unit_scene"]
	slots = entry["slots"]
	first_delay = entry["first_delay"]
	respawn_delay = entry["respawn_delay"]
	loadouts = entry.get("loadouts", [])
	_troops = entry.get("troops", false)


## True for barracks (troops), false for houses (workers): which population
## cap it raises and is held to.
## Server only.
func makes_troops() -> bool:
	return _troops


## The equipment for the unit in `slot`, or [] for none.
func loadout_of(slot: int) -> Array:
	return loadouts[slot % loadouts.size()] if not loadouts.is_empty() else []


func can_rally() -> bool:
	return true
