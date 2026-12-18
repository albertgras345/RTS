class_name UnitPreset
extends RefCounted
## A unit design: what a troop carries in each slot (main hand, off hand,
## armour, mount), with a name and short notes. Players make them in the
## unit designer before a match; later, production equips recruits from them.
##
## Saved on the player's own computer (SAVE_PATH, JSON). Items are stored by
## their enum names ("SWORD"), not numbers, so saved designs survive new
## items being added. Built-in designs come with the game and can't be
## changed, only copied.

const SAVE_PATH := "user://unit_presets.json"
const FILE_VERSION := 1
const MAX_NAME_LENGTH := 32
const MAX_NOTES_LENGTH := 200

var preset_name := ""
var notes := ""
var weapon := Equipment.Weapon.NONE
var armor := Equipment.Armor.NONE
var shield := Equipment.Shield.NONE
var mount := Equipment.Mount.NONE
## True for designs that ship with the game.
var built_in := false


static func make(name_: String, weapon_: Equipment.Weapon, armor_: Equipment.Armor,
		shield_: Equipment.Shield, mount_: Equipment.Mount, notes_ := "") -> UnitPreset:
	var preset := UnitPreset.new()
	preset.preset_name = name_
	preset.notes = notes_
	preset.weapon = weapon_
	preset.armor = armor_
	preset.shield = shield_
	preset.mount = mount_
	return preset


## The designs every player has from the start.
static func built_ins() -> Array[UnitPreset]:
	var list: Array[UnitPreset] = [
		make("Sword and shield", Equipment.Weapon.SWORD, Equipment.Armor.GAMBESON, Equipment.Shield.ROUND,
				Equipment.Mount.NONE, "Steady front line. The shield stops arrows from the front."),
		make("Spearman", Equipment.Weapon.SPEAR, Equipment.Armor.GAMBESON, Equipment.Shield.NONE,
				Equipment.Mount.NONE, "Long reach: hits first."),
		make("Archer", Equipment.Weapon.BOW, Equipment.Armor.HARDENED_LEATHER, Equipment.Shield.NONE,
				Equipment.Mount.NONE, "Shoots from range. Weak against heavy armour."),
	]
	for preset in list:
		preset.built_in = true
	return list


func copy() -> UnitPreset:
	var other := make(preset_name, weapon, armor, shield, mount, notes)
	other.built_in = built_in
	return other


func is_mounted() -> bool:
	return mount != Equipment.Mount.NONE


## Why this design can't be saved; empty if it can.
func problems() -> PackedStringArray:
	var out: PackedStringArray = []
	if preset_name.strip_edges().is_empty():
		out.append("Give the design a name.")
	elif preset_name.length() > MAX_NAME_LENGTH:
		out.append("The name is too long (at most %d letters)." % MAX_NAME_LENGTH)
	if notes.length() > MAX_NOTES_LENGTH:
		out.append("The notes are too long (at most %d letters)." % MAX_NOTES_LENGTH)
	if Equipment.hands(weapon) == 2 and shield != Equipment.Shield.NONE:
		out.append("%s needs both hands: no shield." % Equipment.WEAPON_NAMES[weapon])
	if Equipment.hands(weapon) == 2 and is_mounted():
		out.append("%s needs both hands: it can't be used on horseback." % Equipment.WEAPON_NAMES[weapon])
	return out


func is_valid() -> bool:
	return problems().is_empty()


# --- What it takes and what it does ---

func required_tier() -> int:
	return Equipment.required_tier(weapon, armor, shield, mount)


## Buildings needed besides the tier, e.g. ["Stable"] for a horse.
func required_buildings() -> PackedStringArray:
	var out: PackedStringArray = []
	var building := Equipment.mount_building(mount)
	if not building.is_empty():
		out.append(building)
	return out


func weight() -> float:
	return Equipment.weight(weapon, armor, shield)


## Walking speed in px/s, as a Unit with this loadout would move.
func speed() -> float:
	var on_foot := Unit.SPEED - weight()
	return on_foot * Unit.MOUNTED_SPEED_FACTOR if is_mounted() else on_foot


## Seconds between attacks (or shots), slowed by the armour.
func attack_interval() -> float:
	return Equipment.cooldown(weapon, armor)


## Damage of one hit against `target` armour (no shield).
func damage_against(target: Equipment.Armor) -> float:
	return Equipment.best_hit(Equipment.damage_by_type(weapon), target)[1]


# --- Saving ---

func to_dict() -> Dictionary:
	return {
		"name": preset_name,
		"notes": notes,
		"weapon": Equipment.Weapon.find_key(weapon),
		"armor": Equipment.Armor.find_key(armor),
		"shield": Equipment.Shield.find_key(shield),
		"mount": Equipment.Mount.find_key(mount),
	}


## A design from saved data, or null if the data is broken, names an item
## that doesn't exist (any more) or is an invalid loadout.
static func from_dict(data: Variant) -> UnitPreset:
	if typeof(data) != TYPE_DICTIONARY:
		return null
	var d: Dictionary = data
	var weapon_ := _enum_value(Equipment.Weapon, d.get("weapon"))
	var armor_ := _enum_value(Equipment.Armor, d.get("armor"))
	var shield_ := _enum_value(Equipment.Shield, d.get("shield"))
	var mount_ := _enum_value(Equipment.Mount, d.get("mount", "NONE"))
	if weapon_ < 0 or armor_ < 0 or shield_ < 0 or mount_ < 0:
		return null
	if typeof(d.get("name")) != TYPE_STRING or typeof(d.get("notes", "")) != TYPE_STRING:
		return null
	var preset := make(d["name"], weapon_ as Equipment.Weapon, armor_ as Equipment.Armor,
			shield_ as Equipment.Shield, mount_ as Equipment.Mount, d.get("notes", ""))
	return preset if preset.is_valid() else null


static func _enum_value(enum_dict: Dictionary, key: Variant) -> int:
	if typeof(key) != TYPE_STRING or not enum_dict.has(key):
		return -1
	return enum_dict[key]


## The player's saved designs (not the built-ins). Broken entries are
## skipped; a missing or broken file gives an empty list.
static func load_saved(path := SAVE_PATH) -> Array[UnitPreset]:
	var out: Array[UnitPreset] = []
	if not FileAccess.file_exists(path):
		return out
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("presets")) != TYPE_ARRAY:
		push_warning("Unit designs file %s is unreadable; ignoring it." % path)
		return out
	for entry: Variant in data["presets"]:
		var preset := from_dict(entry)
		if preset:
			out.append(preset)
		else:
			push_warning("Skipping a broken unit design in %s." % path)
	return out


static func save_all(presets: Array[UnitPreset], path := SAVE_PATH) -> Error:
	var list: Array = []
	for preset in presets:
		if not preset.built_in:
			list.append(preset.to_dict())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"version": FILE_VERSION, "presets": list}, "\t"))
	file.close()
	return OK
