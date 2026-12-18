class_name Barracks
extends Producer
## Trains troops (see BuildingTypes). They come out with nothing; when the
## barracks has a loadout set, each new troop first walks to the nearest
## armoury holding some of it and picks it up (see Outfitter), then goes to
## the rally point.

## [weapon, armour, shield] its troops fetch from an armoury (Equipment
## values). All NONE: they stay unarmed. Server sets it, replicated.
@export var gear_loadout := PackedInt32Array([0, 0, 0])


func label() -> String:
	return "Barracks"


func unit_label() -> String:
	return "Troop"


## The loadout as [weapon, armour, shield].
func wanted() -> Array:
	return [gear_loadout[0], gear_loadout[1], gear_loadout[2]]


## True if its troops should fetch anything.
func has_loadout() -> bool:
	return not Gear.items_of_loadout(wanted()).is_empty()
