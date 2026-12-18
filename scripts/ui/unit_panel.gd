extends PanelContainer
## Bottom-left panel for the selected units. One unit: a big portrait with
## its name and HP below it, and the equipment of a troop. A group: one small
## portrait per kind of unit, with how many of that kind are selected in its
## bottom-right corner; clicking one keeps only that kind selected,
## Shift + click drops that kind. A stats popup shows while the mouse is over
## a portrait, and the build menu while one of our workers is selected.
##
## Local only: it reads the selection every frame and changes only which of
## our units are selected (which is local too).

signal build_requested(type_id: int)

const POPUP_GAP := 8.0
## Side of a kind's portrait in a group selection.
const TILE_SIZE := 44.0
const COUNT_COLOUR := Color("f0e6d2")

## The node that holds every unit (Game/Units). Set by the HUD.
var units_root: Node = null
var _build_menu_wanted := false
## The unit the portrait shows (first of the selection), or null.
var _shown: Unit = null
## A group selection split by kind: [kind name, Array[Unit]] per portrait
## tile, in tile order (see UnitKinds.group).
var _kinds: Array = []
## Which kinds and counts the tiles were built for ("" = no tiles).
var _tiles_key := ""
## The unit whose stats the popup shows.
var _popup_unit: Unit = null

@onready var portrait: Panel = %Portrait
@onready var portraits: GridContainer = %Portraits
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
	portrait.mouse_entered.connect(func() -> void: _show_stats(_shown))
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
	var is_group := selection.size() > 1
	_kinds = UnitKinds.group(selection) if is_group else []
	_update_tiles()
	portrait.visible = _shown != null and not is_group
	group_label.visible = not is_group
	if _shown == null:
		name_label.text = ""
		group_label.text = ""
		equipment.hide()
		return
	if is_group:
		name_label.text = "%d selected" % selection.size()
	else:
		name_label.text = unit_name(_shown)
		group_label.text = "HP %d/%d" % [_shown.hp, _shown.max_hp()]
	var single_troop := selection.size() == 1 and is_military(_shown)
	equipment.visible = single_troop
	if single_troop:
		weapon_slot.text = "Weapon: %s" % Equipment.WEAPON_NAMES[_shown.weapon]
		armor_slot.text = "Armour: %s" % Equipment.ARMOR_NAMES[_shown.armor]
		shield_slot.text = "Shield: %s" % (Equipment.SHIELD_NAMES[_shown.shield]
				if _shown.shield != Equipment.Shield.NONE else "none")
	portrait.queue_redraw()
	for tile in portraits.get_children():
		(tile as Control).queue_redraw()
	for slot: Label in [weapon_slot, armor_slot, shield_slot]:
		slot.queue_redraw()
	if stats_popup.visible:
		_show_stats(_popup_unit)


## Rebuilds the group's portrait tiles when the kinds or counts change.
func _update_tiles() -> void:
	var parts: PackedStringArray = []
	for entry: Array in _kinds:
		parts.append("%s:%d" % [entry[0], (entry[1] as Array).size()])
	var key := "|".join(parts)
	portraits.visible = not _kinds.is_empty()
	if key == _tiles_key:
		return
	_tiles_key = key
	for tile in portraits.get_children():
		portraits.remove_child(tile)
		tile.queue_free()
	for index in _kinds.size():
		portraits.add_child(_make_tile(index, (_kinds[index][1] as Array).size()))


func _make_tile(index: int, count: int) -> Panel:
	var tile := Panel.new()
	tile.custom_minimum_size = Vector2(TILE_SIZE, TILE_SIZE)
	tile.add_theme_stylebox_override("panel", UiStyle.block_style())
	tile.tooltip_text = ""
	var number := UiStyle.label(str(count), 12)
	number.add_theme_color_override("font_color", COUNT_COLOUR)
	number.add_theme_color_override("font_outline_color", Color.BLACK)
	number.add_theme_constant_override("outline_size", 4)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	number.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	number.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	number.offset_right = -3.0
	number.offset_bottom = -1.0
	tile.add_child(number)
	tile.draw.connect(_draw_tile.bind(tile, index))
	tile.mouse_entered.connect(func() -> void: _show_stats(kind_unit(index)))
	tile.mouse_exited.connect(stats_popup.hide)
	tile.gui_input.connect(_tile_input.bind(index))
	return tile


## The first selected unit of the tile's kind, or null.
func kind_unit(index: int) -> Unit:
	if index >= _kinds.size():
		return null
	var members: Array = _kinds[index][1]
	return members[0] if not members.is_empty() and is_instance_valid(members[0]) else null


func _draw_tile(tile: Panel, index: int) -> void:
	var unit := kind_unit(index)
	if unit == null:
		return
	var colour := Unit.TEAM_COLOURS[unit.team % Unit.TEAM_COLOURS.size()]
	Sprites.draw_fitted(tile, Sprites.portrait_of(unit), Rect2(Vector2(3, 3), tile.size - Vector2(6, 6)), colour)


func _tile_input(event: InputEvent, index: int) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		select_kind(index, mb.shift_pressed)
		accept_event()


## Click on a kind's portrait: keep only that kind selected. With `drop`
## (Shift + click) deselect that kind instead.
func select_kind(index: int, drop := false) -> void:
	if index >= _kinds.size():
		return
	var kind: String = _kinds[index][0]
	for entry: Array in _kinds:
		var keep: bool = (entry[0] == kind) != drop
		for unit: Unit in entry[1]:
			if is_instance_valid(unit):
				unit.selected = keep
	stats_popup.hide()
	refresh()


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


func _show_stats(unit: Unit) -> void:
	_popup_unit = unit
	if unit == null or not is_instance_valid(unit):
		stats_popup.hide()
		return
	stats_label.text = stats_text(unit)
	stats_popup.reset_size()
	stats_popup.global_position = Vector2(global_position.x,
			global_position.y - stats_popup.size.y - POPUP_GAP)
	stats_popup.show()


## Troops can carry weapons; workers, carts and horses can't.
static func is_military(unit: Unit) -> bool:
	return unit.can_equip()


static func unit_name(unit: Unit) -> String:
	return UnitKinds.name_of(unit)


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
