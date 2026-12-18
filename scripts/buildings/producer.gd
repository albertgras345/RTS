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

## Slot states in slot_timers, besides seconds left (0 or more).
const SLOT_ALIVE := -1.0    # Its unit is out.
const SLOT_WAITING := -2.0  # Timer done, held back (broken or population cap).
const SLOT_IDLE := -3.0     # Building not finished yet.

## Per slot, for the info panel: seconds until its unit comes, or one of
## the SLOT_ states. Server writes it, replicated.
@export var slot_timers := PackedFloat32Array()

## Server only: per slot, the timer it waits on and its state when no timer runs.
var _slot_timer: Array[SceneTreeTimer] = []
var _slot_state := PackedFloat32Array()


func setup(entry: Dictionary) -> void:
	unit_scene = entry["unit_scene"]
	slots = entry["slots"]
	first_delay = entry["first_delay"]
	respawn_delay = entry["respawn_delay"]
	loadouts = entry.get("loadouts", [])
	_troops = entry.get("troops", false)
	_slot_timer.resize(slots)
	_slot_state.resize(slots)
	_slot_state.fill(SLOT_IDLE)
	slot_timers = _slot_state.duplicate()


## Server only: slot `slot` waits on `timer` for its next unit.
func track_slot(slot: int, timer: SceneTreeTimer) -> void:
	if slot < _slot_timer.size():
		_slot_timer[slot] = timer


## Server only: slot `slot` stopped counting down (SLOT_ALIVE or SLOT_WAITING).
func set_slot_state(slot: int, state: float) -> void:
	if slot < _slot_timer.size():
		_slot_timer[slot] = null
		_slot_state[slot] = state


func _process(_delta: float) -> void:
	if _slot_timer.is_empty() or not multiplayer.is_server():
		return
	var now := _slot_state.duplicate()
	for slot in _slot_timer.size():
		if _slot_timer[slot] != null:
			now[slot] = seconds_left(_slot_timer[slot])
	if now != slot_timers:
		slot_timers = now


## What it makes, for the info panel.
func unit_label() -> String:
	return "Unit"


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
