extends PanelContainer
## Bottom-left panel for the selected units: a portrait
## with the unit's name below it, a stats popup while the mouse is over the
## portrait, the equipment of a single selected troop, and the build menu
## while one of our workers is selected.
##
## Local only: it reads the selection every frame and changes nothing.

signal build_requested(type_id: int)

## Troop names by weapon (Equipment.Weapon order). A troop is what it carries.
const TROOP_NAMES: Array[String] = [
	"Recruit", "Axeman", "Spearman", "Archer", "Swordsman", "Maceman", "Crossbowman", "Halberdier",
]
## How many kinds the summary line of a group selection lists.
const SUMMARY_KINDS := 4
const POPUP_GAP := 8.0

## The node that holds every unit (Game/Units). Set by the HUD.
var units_root: Node = null
var _build_menu_wanted := false
## The unit the portrait shows (first of the selection), or null.
var _shown: Unit = null

@onready var portrait: Panel = %Portrait
@onready var name_label: Label = %UnitName
@onready var group_label: Label = %Group
@onready var equipment: VBoxContainer = %Equipment
@onready var weapon_slot: Label = %WeaponSlot
@onready var armor_slot: Label = %ArmorSlot
@onready var shield_slot: Label = %ShieldSlot
@onready var build_menu: VBoxContainer = %BuildMenu
@onready var stats_popup: PanelContainer = %StatsPopup
@onready var stats_label: Label = %Stats


func _ready() -> void:
	add_theme_stylebox_override("panel", UiStyle.panel_style())
	stats_popup.add_theme_stylebox_override("panel", UiStyle.panel_style())
	portrait.add_theme_stylebox_override("panel", UiStyle.block_style())
	for slot: Label in [weapon_slot, armor_slot, shield_slot]:
		var style := UiStyle.block_style()
		style.content_margin_left = 30.0
		slot.add_theme_stylebox_override("normal", style)
		slot.draw.connect(_draw_slot_icon.bind(slot))
	portrait.draw.connect(_draw_portrait)
	build_menu.build_requested.connect(build_requested.emit)
	portrait.mouse_entered.connect(_show_stats)
	portrait.mouse_exited.connect(stats_popup.hide)
	stats_popup.hide()
	build_menu.hide()
	hide()


## Called by the HUD whenever the game says a worker of ours is (or is no
## longer) selected.
func set_build_menu_visible(show_menu: bool) -> void:
	_build_menu_wanted = show_menu


func _process(_delta: float) -> void:
	refresh()
	_fit()


## Containers grow on their own but never shrink: keep the panel at its
## minimum size, pinned to the bottom-left corner.
func _fit() -> void:
	var wanted := get_combined_minimum_size()
	if size.is_equal_approx(wanted):
		return
	offset_right = offset_left + wanted.x
	offset_top = offset_bottom - wanted.y


## Reads the current selection and updates every part of the panel.
func refresh() -> void:
	var selection := selected_units()
	_shown = selection[0] if not selection.is_empty() else null
	build_menu.visible = _build_menu_wanted
	visible = _shown != null or _build_menu_wanted
	if not visible:
		stats_popup.hide()
		return
	if _shown == null:
		name_label.text = ""
		group_label.text = ""
		equipment.hide()
		return
	if selection.size() == 1:
		name_label.text = unit_name(_shown)
		group_label.text = "HP %d/%d" % [_shown.hp, _shown.max_hp()]
	else:
		name_label.text = "%d selected" % selection.size()
		group_label.text = group_summary(selection)
	var single_troop := selection.size() == 1 and is_military(_shown)
	equipment.visible = single_troop
	if single_troop:
		weapon_slot.text = "Weapon: %s" % Equipment.WEAPON_NAMES[_shown.weapon]
		armor_slot.text = "Armour: %s" % Equipment.ARMOR_NAMES[_shown.armor]
		shield_slot.text = "Shield: %s" % (Equipment.SHIELD_NAMES[_shown.shield]
				if _shown.shield != Equipment.Shield.NONE else "none")
	portrait.queue_redraw()
	for slot: Label in [weapon_slot, armor_slot, shield_slot]:
		slot.queue_redraw()
	if stats_popup.visible:
		_show_stats()


func _draw_portrait() -> void:
	if _shown == null or not is_instance_valid(_shown):
		return
	var colour := Unit.TEAM_COLOURS[_shown.team % Unit.TEAM_COLOURS.size()]
	Sprites.draw_fitted(portrait, Sprites.portrait_of(_shown), Rect2(Vector2(4, 4), portrait.size - Vector2(8, 8)), colour)


## The icon left of an equipment slot (nothing when the slot is empty).
func _draw_slot_icon(slot: Label) -> void:
	if _shown == null or not is_instance_valid(_shown):
		return
	var path := ""
	var colour := Unit.TEAM_COLOURS[_shown.team % Unit.TEAM_COLOURS.size()]
	if slot == weapon_slot:
		path = Sprites.weapon_icon(_shown.weapon)
	elif slot == armor_slot and _shown.armor != Equipment.Armor.NONE:
		path = "icons/armour"
	elif slot == shield_slot and _shown.shield != Equipment.Shield.NONE:
		path = "icons/shield"
	if path != "":
		Sprites.draw_fitted(slot, path, Rect2(Vector2(5, (slot.size.y - 20.0) / 2.0), Vector2(20, 20)), colour)


## Our selected units, in tree order.
func selected_units() -> Array[Unit]:
	var result: Array[Unit] = []
	if not is_instance_valid(units_root):
		return result
	for node in units_root.get_children():
		var unit := node as Unit
		if unit and unit.selected and unit.is_mine() and not unit.is_queued_for_deletion():
			result.append(unit)
	return result


func _show_stats() -> void:
	if _shown == null:
		stats_popup.hide()
		return
	stats_label.text = stats_text(_shown)
	stats_popup.reset_size()
	stats_popup.global_position = Vector2(global_position.x,
			global_position.y - stats_popup.size.y - POPUP_GAP)
	stats_popup.show()


## Troops can carry weapons; workers, carts and horses can't.
static func is_military(unit: Unit) -> bool:
	return unit.can_equip()


static func unit_name(unit: Unit) -> String:
	if unit is Worker:
		return "Worker"
	if unit is Cart:
		return "Cart"
	if unit is Horse:
		return "Horse"
	if unit is King:
		return (unit as King).title()
	var troop := TROOP_NAMES[unit.weapon] if unit.weapon < TROOP_NAMES.size() else "Troop"
	return "Mounted " + troop.to_lower() if unit.mounted else troop


## "3 Worker, 2 Archer": how many of each kind, most common first.
static func group_summary(selection: Array[Unit]) -> String:
	var counts: Dictionary[String, int] = {}
	for unit in selection:
		var kind := unit_name(unit)
		counts[kind] = counts.get(kind, 0) + 1
	var kinds := counts.keys()
	kinds.sort_custom(func(a: String, b: String) -> bool:
		return counts[a] > counts[b] or (counts[a] == counts[b] and a < b))
	var parts: PackedStringArray = []
	for kind: String in kinds.slice(0, SUMMARY_KINDS):
		parts.append("%d %s" % [counts[kind], kind])
	if kinds.size() > SUMMARY_KINDS:
		parts.append("...")
	return ", ".join(parts)


## The text of the stats popup: everything that matters in a fight, plus
## what a worker or cart is carrying.
static func stats_text(unit: Unit) -> String:
	var lines: PackedStringArray = [unit_name(unit)]
	lines.append("HP: %d / %d" % [unit.hp, unit.max_hp()])
	lines.append("Speed: %d" % roundi(unit.speed()))
	lines.append("Damage: %s" % _damage_text(unit.damage_by_type()))
	if is_military(unit):
		lines.append("Reach: %d%s" % [roundi(unit.attack_range()), " (ranged)" if unit.is_ranged() else ""])
		lines.append("Attack every: %.1f s" % unit.attack_cooldown())
		var protection: PackedStringArray = []
		for type in Equipment.DamageType.values():
			protection.append("%s %s" % [Equipment.DAMAGE_TYPE_NAMES[type],
					_number(Equipment.protection(unit.armor, type))])
		lines.append("Protection: %s" % ", ".join(protection))
		lines.append("Maneuverability: %d%%" % roundi(Equipment.maneuverability(unit.armor)))
		lines.append("Weight carried: %s" % _number(Equipment.weight(unit.weapon, unit.armor, unit.shield)))
		if unit.mounted:
			lines.append("On horseback")
	if unit is Worker:
		var worker := unit as Worker
		if worker.carried_amount > 0:
			lines.append("Carrying: %d %s (max %d)" % [worker.carried_amount,
					ResourceNode.TYPE_NAMES[worker.carried_type], Worker.CAPACITY])
		else:
			lines.append("Carrying: nothing (max %d)" % Worker.CAPACITY)
	elif unit is Cart:
		var cart := unit as Cart
		var cargo: PackedStringArray = []
		for type in cart.cargo.size():
			if cart.cargo[type] > 0:
				cargo.append("%s %d" % [ResourceNode.TYPE_NAMES[type], cart.cargo[type]])
		lines.append("Cargo: %s (%d/%d)" % [", ".join(cargo) if cargo else "empty",
				cart.load_total(), Cart.CAPACITY])
	return "\n".join(lines)


static func _damage_text(by_type: Array) -> String:
	var parts: PackedStringArray = []
	for type in by_type.size():
		if float(by_type[type]) > 0.0:
			parts.append("%s %s" % [Equipment.DAMAGE_TYPE_NAMES[type], _number(float(by_type[type]))])
	return ", ".join(parts) if parts else "none"


## 6 or 6.5, never 6.0.
static func _number(value: float) -> String:
	return str(int(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value
