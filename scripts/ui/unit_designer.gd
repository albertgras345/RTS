class_name UnitDesigner
extends CanvasLayer
## Unit designer, from the main menu: make, change, copy and delete unit
## designs (UnitPreset), each with a name and short notes, and see what a
## design needs (tier, buildings) and how it fights before using it.
##
## Left: the designs (built-in first, then the player's own). Middle: the
## design being edited, slot by slot. Right: its stats, and its damage per
## hit against every armour. Nothing is saved until Save.
##
## Local only: designs live in a file on this computer (UnitPreset.SAVE_PATH).

signal closed

const ICON_SIZE := 20
const FIELD_COLOUR := Color("1e1812")
const PROBLEM_COLOUR := Color("ff9b7a")
const GOOD_COLOUR := Color("b8e08a")

## Where designs are saved. Tests point it elsewhere before adding the node.
var save_path := UnitPreset.SAVE_PATH

var _built_ins: Array[UnitPreset] = []
var _saved: Array[UnitPreset] = []
## The design in the editor: a copy, so nothing changes until Save.
var _editing: UnitPreset
## Index in _saved of the design being edited; -1 for a new one or a copy
## of a built-in.
var _editing_saved := -1
var _dirty := false
## Run after the player agrees to drop unsaved changes.
var _after_discard := Callable()

var design_list: ItemList
var name_edit: LineEdit
var notes_edit: TextEdit
var notes_count: Label
var weapon_option: OptionButton
var shield_option: OptionButton
var armor_option: OptionButton
var mount_option: OptionButton
var problems_label: Label
var needs_label: Label
var stats_box: VBoxContainer
var damage_grid: GridContainer
var status_label: Label
var save_button: Button
var copy_button: Button
var delete_button: Button
var delete_dialog: ConfirmationDialog
var discard_dialog: ConfirmationDialog


func _ready() -> void:
	layer = 20
	_build()
	_built_ins = UnitPreset.built_ins()
	_saved = UnitPreset.load_saved(save_path)
	_fill_list()
	_open(_built_ins[0], -1)
	design_list.select(0)


## Called when the screen is shown again: reload from disk.
func reopen() -> void:
	_saved = UnitPreset.load_saved(save_path)
	_fill_list()
	_open(_built_ins[0], -1)
	design_list.select(0)
	status_label.text = ""


# --- Building the screen ---

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = _theme()
	add_child(root)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.12, 0.11, 0.1)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	root.add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	margin.add_child(page)

	page.add_child(UiStyle.label("Unit designer", 28))
	page.add_child(UiStyle.label(
			"Decide what your troops carry. Designs are saved on this computer and used to equip recruits.", 13, 0.7))

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	page.add_child(body)
	body.add_child(_build_list_panel())
	body.add_child(_build_editor_panel())
	body.add_child(_build_stats_panel())

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 10)
	page.add_child(bottom)
	save_button = _button("Save", _save)
	save_button.custom_minimum_size = Vector2(140, 40)
	bottom.add_child(save_button)
	status_label = UiStyle.label("", 14)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(status_label)
	var back := _button("Back", _back)
	back.custom_minimum_size = Vector2(140, 40)
	bottom.add_child(back)

	delete_dialog = ConfirmationDialog.new()
	delete_dialog.title = "Delete design"
	delete_dialog.ok_button_text = "Delete"
	delete_dialog.confirmed.connect(_delete_confirmed)
	root.add_child(delete_dialog)
	discard_dialog = ConfirmationDialog.new()
	discard_dialog.title = "Unsaved changes"
	discard_dialog.dialog_text = "This design has unsaved changes. Discard them?"
	discard_dialog.ok_button_text = "Discard"
	discard_dialog.confirmed.connect(func() -> void:
		_dirty = false
		var then := _after_discard
		_after_discard = Callable()
		if then.is_valid():
			then.call())
	root.add_child(discard_dialog)


func _build_list_panel() -> Control:
	var panel := _panel(Vector2(280, 0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(UiStyle.label("Designs", 18))
	design_list = ItemList.new()
	design_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	design_list.fixed_icon_size = Vector2i(ICON_SIZE, ICON_SIZE)
	design_list.item_selected.connect(_on_design_selected)
	box.add_child(design_list)
	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	buttons.add_child(_button("New", func() -> void: _ask_discard(_new_design)))
	copy_button = _button("Copy", func() -> void: _ask_discard(_copy_design))
	buttons.add_child(copy_button)
	delete_button = _button("Delete", _ask_delete)
	buttons.add_child(delete_button)
	for button: Button in buttons.get_children():
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel


func _build_editor_panel() -> Control:
	var panel := _panel(Vector2(400, 0))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	box.add_child(UiStyle.label("Name", 14, 0.8))
	name_edit = LineEdit.new()
	name_edit.max_length = UnitPreset.MAX_NAME_LENGTH
	name_edit.placeholder_text = "e.g. Heavy maceman"
	name_edit.text_changed.connect(func(text: String) -> void:
		_editing.preset_name = text
		_changed())
	box.add_child(name_edit)

	var notes_head := HBoxContainer.new()
	box.add_child(notes_head)
	var notes_title := UiStyle.label("Notes", 14, 0.8)
	notes_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notes_head.add_child(notes_title)
	notes_count = UiStyle.label("", 12, 0.6)
	notes_head.add_child(notes_count)
	notes_edit = TextEdit.new()
	notes_edit.custom_minimum_size = Vector2(0, 70)
	notes_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	notes_edit.placeholder_text = "What it's for, how to use it..."
	notes_edit.text_changed.connect(_on_notes_changed)
	box.add_child(notes_edit)

	box.add_child(UiStyle.label("Equipment", 18))
	var slots := GridContainer.new()
	slots.columns = 2
	slots.add_theme_constant_override("h_separation", 12)
	slots.add_theme_constant_override("v_separation", 8)
	box.add_child(slots)
	weapon_option = _slot(slots, "Main hand")
	for weapon: Equipment.Weapon in Equipment.Weapon.values():
		var text := "None (fists)" if weapon == Equipment.Weapon.NONE else "%s  ·  %s, %s" % [
				Equipment.WEAPON_NAMES[weapon], _tier_text(Equipment.tier_of_weapon(weapon)),
				"one hand" if Equipment.hands(weapon) == 1 else "both hands"]
		_add_option(weapon_option, text, Sprites.weapon_icon(weapon))
	shield_option = _slot(slots, "Off hand")
	for shield: Equipment.Shield in Equipment.Shield.values():
		var text := "Nothing" if shield == Equipment.Shield.NONE else "%s  ·  %s" % [
				Equipment.SHIELD_NAMES[shield], _tier_text(Equipment.tier_of_shield(shield))]
		_add_option(shield_option, text, "" if shield == Equipment.Shield.NONE else "icons/shield")
	armor_option = _slot(slots, "Armour")
	for armor: Equipment.Armor in Equipment.Armor.values():
		var text := "None" if armor == Equipment.Armor.NONE else "%s  ·  %s" % [
				Equipment.ARMOR_NAMES[armor], _tier_text(Equipment.tier(armor))]
		_add_option(armor_option, text, "" if armor == Equipment.Armor.NONE else "icons/armour")
	mount_option = _slot(slots, "Mount")
	for mount: Equipment.Mount in Equipment.Mount.values():
		var text := "None (on foot)" if mount == Equipment.Mount.NONE else "%s  ·  %s, from a %s" % [
				Equipment.MOUNT_NAMES[mount], _tier_text(Equipment.tier_of_mount(mount)),
				Equipment.mount_building(mount)]
		_add_option(mount_option, text, "" if mount == Equipment.Mount.NONE else "icons/horse")
	weapon_option.item_selected.connect(_on_weapon_selected)
	shield_option.item_selected.connect(func(index: int) -> void:
		_editing.shield = index as Equipment.Shield
		_changed())
	armor_option.item_selected.connect(func(index: int) -> void:
		_editing.armor = index as Equipment.Armor
		_changed())
	mount_option.item_selected.connect(func(index: int) -> void:
		_editing.mount = index as Equipment.Mount
		_changed())

	needs_label = UiStyle.label("", 16)
	box.add_child(needs_label)
	problems_label = UiStyle.label("", 13)
	problems_label.add_theme_color_override("font_color", PROBLEM_COLOUR)
	problems_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(problems_label)
	return panel


func _build_stats_panel() -> Control:
	var panel := _panel(Vector2(340, 0))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	box.add_child(UiStyle.label("Stats", 18))
	stats_box = VBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 2)
	box.add_child(stats_box)
	box.add_child(UiStyle.label("Damage per hit against", 16))
	damage_grid = GridContainer.new()
	damage_grid.columns = 3
	damage_grid.add_theme_constant_override("h_separation", 16)
	box.add_child(damage_grid)
	return panel


func _slot(grid: GridContainer, title: String) -> OptionButton:
	grid.add_child(UiStyle.label(title, 14, 0.8))
	var option := OptionButton.new()
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_constant_override("icon_max_width", ICON_SIZE)
	option.get_popup().add_theme_constant_override("icon_max_width", ICON_SIZE)
	grid.add_child(option)
	return option


func _add_option(option: OptionButton, text: String, icon_path: String) -> void:
	var tex := Sprites.texture(icon_path) if not icon_path.is_empty() else null
	if tex:
		option.add_icon_item(tex, text)
	else:
		option.add_item(text)


func _panel(min_size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	return panel


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 34)
	button.pressed.connect(action)
	return button


## Buttons, fields and lists in the HUD's colours.
func _theme() -> Theme:
	var theme := Theme.new()
	theme.set_stylebox("normal", "Button", UiStyle.block_style())
	theme.set_stylebox("hover", "Button", UiStyle.block_style(UiStyle.BUTTON_HOVER))
	theme.set_stylebox("pressed", "Button", UiStyle.block_style(UiStyle.BUTTON_PRESSED))
	theme.set_stylebox("disabled", "Button", UiStyle.block_style(Color(UiStyle.BUTTON_COLOUR, 0.4)))
	for type in ["Button", "OptionButton"]:
		theme.set_color("font_color", type, UiStyle.TEXT_COLOUR)
		theme.set_color("font_hover_color", type, UiStyle.TEXT_COLOUR)
		theme.set_color("font_pressed_color", type, UiStyle.TEXT_COLOUR)
		theme.set_color("font_disabled_color", type, Color(UiStyle.TEXT_COLOUR, 0.4))
	theme.set_stylebox("normal", "OptionButton", UiStyle.block_style())
	theme.set_stylebox("hover", "OptionButton", UiStyle.block_style(UiStyle.BUTTON_HOVER))
	theme.set_stylebox("pressed", "OptionButton", UiStyle.block_style(UiStyle.BUTTON_PRESSED))
	theme.set_stylebox("normal", "LineEdit", UiStyle.block_style(FIELD_COLOUR))
	theme.set_stylebox("focus", "LineEdit", UiStyle.block_style(FIELD_COLOUR))
	theme.set_stylebox("normal", "TextEdit", UiStyle.block_style(FIELD_COLOUR))
	theme.set_stylebox("focus", "TextEdit", UiStyle.block_style(FIELD_COLOUR))
	theme.set_stylebox("panel", "ItemList", UiStyle.block_style(FIELD_COLOUR))
	theme.set_color("font_color", "LineEdit", UiStyle.TEXT_COLOUR)
	theme.set_color("font_color", "TextEdit", UiStyle.TEXT_COLOUR)
	theme.set_color("font_color", "ItemList", UiStyle.TEXT_COLOUR)
	theme.set_color("font_color", "Label", UiStyle.TEXT_COLOUR)
	return theme


# --- The list ---

func _fill_list() -> void:
	design_list.clear()
	for preset in _built_ins:
		_add_list_item(preset, "%s  (built-in)" % preset.preset_name)
	for preset in _saved:
		_add_list_item(preset, preset.preset_name)


func _add_list_item(preset: UnitPreset, text: String) -> void:
	var icon_path := Sprites.weapon_icon(preset.weapon)
	var index := design_list.add_item(text, Sprites.texture(icon_path) if not icon_path.is_empty() else null)
	design_list.set_item_tooltip(index, preset.notes)


## List row of a design: built-ins first, then saved ones.
func _row_of_saved(saved_index: int) -> int:
	return _built_ins.size() + saved_index


func _on_design_selected(row: int) -> void:
	var open_it := func() -> void:
		if row < _built_ins.size():
			_open(_built_ins[row], -1)
		else:
			_open(_saved[row - _built_ins.size()], row - _built_ins.size())
	if _dirty:
		_select_row_of_editing()  # Keep showing what's edited until they agree.
		_ask_discard(func() -> void:
			design_list.select(row)
			open_it.call())
	else:
		open_it.call()


func _select_row_of_editing() -> void:
	if _editing_saved >= 0:
		design_list.select(_row_of_saved(_editing_saved))
	else:
		design_list.deselect_all()


# --- Editing ---

func _open(preset: UnitPreset, saved_index: int) -> void:
	_editing = preset.copy()
	_editing.built_in = false
	_editing_saved = saved_index
	_dirty = false
	name_edit.text = _editing.preset_name
	notes_edit.text = _editing.notes
	_refresh()
	# Opening a built-in shows it as it is; saving needs a new name.
	delete_button.disabled = saved_index < 0
	copy_button.disabled = false


func _new_design() -> void:
	_open(UnitPreset.make("", Equipment.Weapon.NONE, Equipment.Armor.NONE, Equipment.Shield.NONE,
			Equipment.Mount.NONE), -1)
	design_list.deselect_all()
	status_label.text = "New design: pick its equipment and give it a name."
	name_edit.grab_focus()


func _copy_design() -> void:
	var copy := _editing.copy()
	copy.preset_name = (_editing.preset_name + " (copy)").left(UnitPreset.MAX_NAME_LENGTH)
	_open(copy, -1)
	_dirty = true
	design_list.deselect_all()
	status_label.text = "Copy made: change it and save it."
	_refresh()


func _on_notes_changed() -> void:
	if notes_edit.text.length() > UnitPreset.MAX_NOTES_LENGTH:
		var column := notes_edit.get_caret_column()
		notes_edit.text = notes_edit.text.left(UnitPreset.MAX_NOTES_LENGTH)
		notes_edit.set_caret_line(notes_edit.get_line_count() - 1)
		notes_edit.set_caret_column(mini(column, notes_edit.get_line(notes_edit.get_line_count() - 1).length()))
	_editing.notes = notes_edit.text
	_changed()


func _on_weapon_selected(index: int) -> void:
	_editing.weapon = index as Equipment.Weapon
	if Equipment.hands(_editing.weapon) == 2:
		var removed: PackedStringArray = []
		if _editing.shield != Equipment.Shield.NONE:
			removed.append("the shield")
			_editing.shield = Equipment.Shield.NONE
		if _editing.is_mounted():
			removed.append("the horse")
			_editing.mount = Equipment.Mount.NONE
		if not removed.is_empty():
			status_label.text = "%s needs both hands: %s removed." % [
					Equipment.WEAPON_NAMES[_editing.weapon], " and ".join(removed)]
	_changed()


func _changed() -> void:
	_dirty = true
	_refresh()


## Why the design can't be saved as it is: its own problems, and names
## already taken.
func save_problems() -> PackedStringArray:
	var out := _editing.problems()
	var wanted := _editing.preset_name.strip_edges().to_lower()
	for preset in _built_ins:
		if preset.preset_name.to_lower() == wanted:
			out.append("\"%s\" is a built-in design: give your version another name." % preset.preset_name)
	for i in _saved.size():
		if i != _editing_saved and _saved[i].preset_name.to_lower() == wanted:
			out.append("There is already a design called \"%s\"." % _saved[i].preset_name)
	return out


func _refresh() -> void:
	weapon_option.select(_editing.weapon)
	shield_option.select(_editing.shield)
	armor_option.select(_editing.armor)
	mount_option.select(_editing.mount)
	var two_handed := Equipment.hands(_editing.weapon) == 2
	for i in range(1, shield_option.item_count):
		shield_option.set_item_disabled(i, two_handed)
	for i in range(1, mount_option.item_count):
		mount_option.set_item_disabled(i, two_handed)
	notes_count.text = "%d / %d" % [notes_edit.text.length(), UnitPreset.MAX_NOTES_LENGTH]

	var tier := _editing.required_tier()
	var needs: PackedStringArray = ["Tier %d" % tier if tier > 0 else "Nothing: a bare recruit"]
	for building in _editing.required_buildings():
		needs.append("a " + building)
	needs_label.text = "Needs: " + ", ".join(needs)

	var problems := save_problems()
	problems_label.text = "\n".join(problems)
	save_button.disabled = not problems.is_empty() or not _dirty
	if _dirty and problems.is_empty() and status_label.text.is_empty():
		status_label.text = "Unsaved changes."
	_fill_stats()


func _fill_stats() -> void:
	for child in stats_box.get_children():
		child.free()
	var p := _editing
	var lines: PackedStringArray = []
	var by_type := Equipment.damage_by_type(p.weapon)
	var hits: PackedStringArray = []
	for type: Equipment.DamageType in Equipment.DamageType.values():
		if by_type[type] > 0.0:
			hits.append("%s %s" % [Equipment.DAMAGE_TYPE_NAMES[type], _num(by_type[type])])
	lines.append("Damage: " + " · ".join(hits))
	if Equipment.is_ranged(p.weapon):
		lines.append("Range: %s (ranged)" % _num(Equipment.reach(p.weapon)))
	else:
		lines.append("Reach: %s (melee)" % _num(Equipment.reach(p.weapon)))
	var every := "Attacks every %.2f s" % p.attack_interval()
	if Equipment.maneuverability(p.armor) < 100.0:
		every += " (armour: %d%% speed)" % roundi(Equipment.maneuverability(p.armor))
	lines.append(every)
	var protection: PackedStringArray = []
	for type: Equipment.DamageType in Equipment.DamageType.values():
		protection.append("%s %s" % [Equipment.DAMAGE_TYPE_NAMES[type], _num(Equipment.protection(p.armor, type))])
	lines.append("Protection: " + " · ".join(protection))
	if p.shield != Equipment.Shield.NONE:
		lines.append("Shield: blocks %d%% of hits from the front" % roundi(Equipment.BLOCK_CHANCE * 100.0))
	lines.append("Weight carried: %s" % _num(p.weight()))
	lines.append("Speed: %d%s" % [roundi(p.speed()), " (on horseback)" if p.is_mounted() else ""])
	for line in lines:
		var label := UiStyle.label(line, 13)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		stats_box.add_child(label)

	for child in damage_grid.get_children():
		child.free()
	for head in ["Armour", "Per hit", "Per second"]:
		damage_grid.add_child(UiStyle.label(head, 12, 0.6))
	for armor: Equipment.Armor in Equipment.Armor.values():
		var hit := p.damage_against(armor)
		damage_grid.add_child(UiStyle.label(Equipment.ARMOR_NAMES[armor], 13))
		var per_hit := UiStyle.label(_num(hit), 13)
		per_hit.add_theme_color_override("font_color", _damage_colour(hit))
		damage_grid.add_child(per_hit)
		damage_grid.add_child(UiStyle.label("%.1f" % (hit / p.attack_interval()), 13, 0.8))


## Green for a good hit, red for a poor one.
func _damage_colour(hit: float) -> Color:
	if hit >= 8.0:
		return GOOD_COLOUR
	if hit <= 3.0:
		return PROBLEM_COLOUR
	return UiStyle.TEXT_COLOUR


# --- Saving, deleting, leaving ---

func _save() -> void:
	if not save_problems().is_empty():
		return
	var preset := _editing.copy()
	preset.preset_name = preset.preset_name.strip_edges()
	if _editing_saved >= 0:
		_saved[_editing_saved] = preset
	else:
		_saved.append(preset)
		_editing_saved = _saved.size() - 1
	var err := UnitPreset.save_all(_saved, save_path)
	if err != OK:
		status_label.text = "Could not save (error %d)." % err
		return
	var index := _editing_saved
	_fill_list()
	design_list.select(_row_of_saved(index))
	_open(_saved[index], index)
	status_label.text = "Saved \"%s\"." % preset.preset_name


func _ask_delete() -> void:
	if _editing_saved < 0:
		return
	delete_dialog.dialog_text = "Delete \"%s\"? This can't be undone." % _saved[_editing_saved].preset_name
	delete_dialog.popup_centered()


func _delete_confirmed() -> void:
	if _editing_saved < 0:
		return
	var gone := _saved[_editing_saved].preset_name
	_saved.remove_at(_editing_saved)
	var err := UnitPreset.save_all(_saved, save_path)
	_fill_list()
	_open(_built_ins[0], -1)
	design_list.select(0)
	status_label.text = "Deleted \"%s\"." % gone if err == OK else "Could not save (error %d)." % err


## Runs `then` now, or once the player agrees to drop unsaved changes.
func _ask_discard(then: Callable) -> void:
	if not _dirty:
		then.call()
		return
	_after_discard = then
	discard_dialog.popup_centered()


func _back() -> void:
	_ask_discard(func() -> void: closed.emit())


# --- Text ---

static func _tier_text(tier: int) -> String:
	return "Tier %d" % tier if tier > 0 else "no tier"


static func _num(value: float) -> String:
	return "%d" % roundi(value) if is_equal_approx(value, roundf(value)) else "%.1f" % value
