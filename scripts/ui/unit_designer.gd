class_name UnitDesigner
extends CanvasLayer
## Unit designer, from the main menu: make, change, copy and delete unit
## designs (UnitPreset), each with a name and short notes, and see what a
## design needs and how it fights before using it.
##
## Left: the designs (built-in first, then the player's own). Middle: name
## and notes, the troop as a match draws it (it changes as you equip it),
## and its slots: main hand and off hand side by side (a two-handed weapon
## takes both), and armour. Clicking a slot opens a bar below with every
## item for it. Right: stats, and damage per hit against every armour.
## Nothing is saved until Save. No mount slot: horses come from a stable and
## any troop that can ride mounts one in the match.
##
## Your king sits fixed at the top of the left column. His gear is the same
## for every player (Game.KING_LOADOUT); here you choose only how he looks
## (KingLook: crown, its metal, cape, name), which everyone sees in a match.
##
## Local only: designs and the king's look live in files on this computer
## (UnitPreset.SAVE_PATH, KingLook.SAVE_PATH).

signal closed

const SLOT_SIZE := Vector2(100, 76)
const ITEM_SIZE := Vector2(92, 80)
const ICON_SIZE := 20
const FIELD_COLOUR := Color("1e1812")
const PROBLEM_COLOUR := Color("ff9b7a")
const GOOD_COLOUR := Color("b8e08a")
## Slot keys.
const MAIN := "main"
const OFF := "off"
const ARMOR := "armor"
const CROWN := "crown"
const METAL := "metal"
const CAPE := "cape"
const SLOT_TITLES := {MAIN: "Main hand", OFF: "Off hand", ARMOR: "Armour", CROWN: "Crown", METAL: "Metal", CAPE: "Cape"}
const KING_SLOTS: Array[String] = [CROWN, METAL, CAPE]
const BADGE_SIZE := Vector2(40, 34)

## Where designs are saved. Tests point it elsewhere before adding the node.
var save_path := UnitPreset.SAVE_PATH
var king_path := KingLook.SAVE_PATH

var _built_ins: Array[UnitPreset] = []
var _saved: Array[UnitPreset] = []
## The design in the editor: a copy, so nothing changes until Save.
var _editing: UnitPreset
## Index in _saved of the design being edited; -1 for a new one or a copy
## of a built-in.
var _editing_saved := -1
var _dirty := false
## The king's saved look, and the copy being edited.
var _king: KingLook
var _king_edit: KingLook
## True while the king, not a design, is in the editor.
var editing_king := false
## Run after the player agrees to drop unsaved changes.
var _after_discard := Callable()
## The slot whose item bar is open ("" when closed).
var open_slot := ""

var king_button: Button
var _king_badge: CosmeticIcon
var design_list: ItemList
var name_edit: LineEdit
var notes_edit: TextEdit
var notes_count: Label
var preview: TroopPreview
var slot_buttons: Dictionary[String, Button] = {}
var _slot_captions: Dictionary[String, Label] = {}
var _slot_badges: Dictionary[String, CosmeticIcon] = {}
var _design_slots: Control
var _king_slots: Control
var item_bar: PanelContainer
var item_bar_title: Label
var item_buttons: HBoxContainer
var problems_label: Label
var stats_box: VBoxContainer
var damage_grid: GridContainer
var status_label: Label
var save_button: Button
var copy_button: Button
var delete_button: Button
var delete_dialog: ConfirmationDialog
var discard_dialog: ConfirmationDialog


## The troop (or the king), drawn as big as fits by the same code a match uses.
class TroopPreview extends Control:
	var weapon := Equipment.Weapon.NONE
	var armor := Equipment.Armor.NONE
	var shield := Equipment.Shield.NONE
	## Set when showing the king instead of a design.
	var king: KingLook = null

	func _draw() -> void:
		draw_style_box(UiStyle.block_style(Color("1a1510")), Rect2(Vector2.ZERO, size))
		var zoom := minf(size.x, size.y) / (Unit.RADIUS * 4.5)
		if king:
			King.draw_king(self, size / 2.0 + Vector2(0, Unit.RADIUS * 0.3) * zoom, zoom, king, Unit.TEAM_COLOURS[0])
		else:
			Unit.draw_troop(self, size / 2.0, zoom, weapon, armor, shield, Unit.TEAM_COLOURS[0])


## A small drawing of one king cosmetic (on slot and item buttons, which have
## no texture for them). `look` gives the rest: metal icons show the chosen
## crown, crown icons the chosen metal.
class CosmeticIcon extends Control:
	var slot := ""
	var item := 0
	var look := KingLook.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var zoom := size.y / 14.0
		var centre := size / 2.0
		match slot:
			UnitDesigner.CROWN:
				KingLook.draw_crown(self, centre + Vector2(0, 1) * zoom, zoom, item, look.metal)
			UnitDesigner.METAL:
				KingLook.draw_crown(self, centre + Vector2(0, 1) * zoom, zoom, look.crown, item)
			UnitDesigner.CAPE:
				if item == KingLook.Cape.NONE:
					var r := size.y * 0.3
					draw_arc(centre, r, 0.0, TAU, 24, Color(UiStyle.TEXT_COLOUR, 0.4), 2.0)
					draw_line(centre + Vector2(-r, r) * 0.7, centre + Vector2(r, -r) * 0.7, Color(UiStyle.TEXT_COLOUR, 0.4), 2.0)
				else:
					KingLook.draw_cape(self, centre + Vector2(0, -3) * zoom * 0.8, zoom * 0.8, 9.0, item)


func _ready() -> void:
	layer = 20
	_build()
	_king = KingLook.load_saved(king_path)
	_built_ins = UnitPreset.built_ins()
	_saved = UnitPreset.load_saved(save_path)
	_fill_list()
	_open(_built_ins[0], -1)
	design_list.select(0)


## Called when the screen is shown again: reload from disk.
func reopen() -> void:
	_saved = UnitPreset.load_saved(save_path)
	_king = KingLook.load_saved(king_path)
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
	var panel := _panel(Vector2(260, 0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(UiStyle.label("Your king", 18))
	king_button = Button.new()
	king_button.toggle_mode = true
	king_button.custom_minimum_size = Vector2(0, 52)
	king_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	king_button.icon = _blank_icon()
	king_button.tooltip_text = "Your king: choose how he looks. Lose him and you lose the match."
	king_button.pressed.connect(func() -> void:
		king_button.set_pressed_no_signal(editing_king)  # Until any discard is agreed.
		if not editing_king:
			_ask_discard(_open_king))
	_king_badge = CosmeticIcon.new()
	_king_badge.slot = CROWN
	_king_badge.position = Vector2(8, (52 - BADGE_SIZE.y) / 2.0)
	_king_badge.size = BADGE_SIZE
	king_button.add_child(_king_badge)
	box.add_child(king_button)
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
	var panel := _panel(Vector2(420, 0))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	# Name and notes, above the troop.
	name_edit = LineEdit.new()
	name_edit.max_length = UnitPreset.MAX_NAME_LENGTH
	name_edit.placeholder_text = "Name, e.g. Heavy maceman"
	name_edit.add_theme_font_size_override("font_size", 18)
	name_edit.text_changed.connect(func(text: String) -> void:
		if editing_king:
			_king_edit.king_name = text
		else:
			_editing.preset_name = text
		_changed())
	box.add_child(name_edit)
	notes_edit = TextEdit.new()
	notes_edit.custom_minimum_size = Vector2(0, 52)
	notes_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	notes_edit.placeholder_text = "Notes: what it's for, how to use it..."
	notes_edit.text_changed.connect(_on_notes_changed)
	box.add_child(notes_edit)
	notes_count = UiStyle.label("", 11, 0.6)
	notes_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(notes_count)

	# The troop, as a match shows it.
	preview = TroopPreview.new()
	preview.custom_minimum_size = Vector2(0, 150)
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(preview)

	# Slots: the two hands side by side, then armour. The king's are his looks.
	var centre := CenterContainer.new()
	box.add_child(centre)
	_design_slots = centre
	_king_slots = CenterContainer.new()
	_king_slots.hide()
	box.add_child(_king_slots)
	var looks := HBoxContainer.new()
	looks.add_theme_constant_override("separation", 24)
	_king_slots.add_child(looks)
	for key in KING_SLOTS:
		looks.add_child(_slot(key))
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 24)
	centre.add_child(slots)
	var hands := HBoxContainer.new()
	hands.add_theme_constant_override("separation", 2)
	slots.add_child(hands)
	hands.add_child(_slot(MAIN))
	hands.add_child(_slot(OFF))
	slots.add_child(_slot(ARMOR))

	# The bar of items for the open slot.
	item_bar = _panel(Vector2.ZERO)
	item_bar.hide()
	box.add_child(item_bar)
	var bar_box := VBoxContainer.new()
	item_bar.add_child(bar_box)
	item_bar_title = UiStyle.label("", 13, 0.8)
	bar_box.add_child(item_bar_title)
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, ITEM_SIZE.y + 14)
	bar_box.add_child(scroll)
	item_buttons = HBoxContainer.new()
	item_buttons.add_theme_constant_override("separation", 6)
	scroll.add_child(item_buttons)

	problems_label = UiStyle.label("", 13)
	problems_label.add_theme_color_override("font_color", PROBLEM_COLOUR)
	problems_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(problems_label)
	return panel


## One equipment slot: a button with the item's icon and name, and its
## title under it.
func _slot(key: String) -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	var button := _item_button(SLOT_SIZE)
	button.toggle_mode = true
	button.pressed.connect(_toggle_slot.bind(key))
	column.add_child(button)
	if key in KING_SLOTS:
		_slot_badges[key] = _add_badge(button, key, SLOT_SIZE)
	var caption := UiStyle.label(SLOT_TITLES[key], 12, 0.7)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(caption)
	slot_buttons[key] = button
	_slot_captions[key] = caption
	return column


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


func _item_button(min_size: Vector2) -> Button:
	var button := Button.new()
	button.custom_minimum_size = min_size
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 36)
	button.add_theme_font_size_override("font_size", 12)
	button.clip_text = true
	return button


## A transparent icon that keeps room for a CosmeticIcon drawn over it.
static func _blank_icon() -> Texture2D:
	var image := Image.create_empty(int(BADGE_SIZE.x), int(BADGE_SIZE.y), false, Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(image)


## Puts a cosmetic drawing where `button`'s icon goes (top, centred).
func _add_badge(button: Button, slot: String, button_size: Vector2) -> CosmeticIcon:
	button.icon = _blank_icon()
	var badge := CosmeticIcon.new()
	badge.slot = slot
	badge.size = BADGE_SIZE
	badge.position = Vector2((button_size.x - BADGE_SIZE.x) / 2.0, 4)
	button.add_child(badge)
	button.resized.connect(func() -> void: badge.position.x = (button.size.x - BADGE_SIZE.x) / 2.0)
	return badge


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
	var pressed := UiStyle.block_style(UiStyle.BUTTON_PRESSED)
	pressed.border_color = UiStyle.TEXT_COLOUR
	pressed.set_border_width_all(2)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("hover_pressed", "Button", pressed)
	theme.set_stylebox("disabled", "Button", UiStyle.block_style(Color(UiStyle.BUTTON_COLOUR, 0.4)))
	theme.set_color("font_color", "Button", UiStyle.TEXT_COLOUR)
	theme.set_color("font_hover_color", "Button", UiStyle.TEXT_COLOUR)
	theme.set_color("font_pressed_color", "Button", UiStyle.TEXT_COLOUR)
	theme.set_color("font_hover_pressed_color", "Button", UiStyle.TEXT_COLOUR)
	theme.set_color("font_disabled_color", "Button", Color(UiStyle.TEXT_COLOUR, 0.4))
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
	var index := design_list.add_item(text, _icon(MAIN, preset.weapon))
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


# --- Items ---

## Every item a slot can hold, by its enum value.
static func _items_of(slot: String) -> Array:
	match slot:
		MAIN:
			return Equipment.Weapon.values()
		OFF:
			return Equipment.Shield.values()
		CROWN:
			return KingLook.Crown.values()
		METAL:
			return KingLook.Metal.values()
		CAPE:
			return KingLook.Cape.values()
	return Equipment.Armor.values()


static func _item_name(slot: String, item: int) -> String:
	match slot:
		MAIN:
			return "Fists" if item == Equipment.Weapon.NONE else Equipment.WEAPON_NAMES[item]
		OFF:
			return "Nothing" if item == Equipment.Shield.NONE else Equipment.SHIELD_NAMES[item]
		CROWN:
			return KingLook.CROWN_NAMES[item]
		METAL:
			return KingLook.METAL_NAMES[item]
		CAPE:
			return KingLook.CAPE_NAMES[item]
	return "No armour" if item == Equipment.Armor.NONE else Equipment.ARMOR_NAMES[item]


static func _item_tier(slot: String, item: int) -> int:
	match slot:
		MAIN:
			return Equipment.tier_of_weapon(item as Equipment.Weapon)
		OFF:
			return Equipment.tier_of_shield(item as Equipment.Shield)
		ARMOR:
			return Equipment.tier(item as Equipment.Armor)
	return 0  # Looks need nothing.


## The item's icon, or null when there's none (empty slot).
static func _icon(slot: String, item: int) -> Texture2D:
	var path := ""
	match slot:
		MAIN:
			path = Sprites.weapon_icon(item)
		OFF:
			path = "" if item == Equipment.Shield.NONE else "icons/shield"
		ARMOR:
			path = "" if item == Equipment.Armor.NONE else "icons/armour"
	return Sprites.texture(path) if not path.is_empty() else null


func _item_of(slot: String) -> int:
	match slot:
		MAIN:
			return _editing.weapon
		OFF:
			return _editing.shield
		CROWN:
			return _king_edit.crown
		METAL:
			return _king_edit.metal
		CAPE:
			return _king_edit.cape
	return _editing.armor


static func _tooltip(slot: String, item: int) -> String:
	var text := _item_name(slot, item)
	var tier := _item_tier(slot, item)
	if tier > 0:
		text += " (tier %d)" % tier
	if slot == MAIN and item != Equipment.Weapon.NONE:
		text += ", %s" % ("one hand" if Equipment.hands(item as Equipment.Weapon) == 1 else "both hands")
	return text


## Clicking a slot opens its item bar; clicking it again closes it.
func _toggle_slot(slot: String) -> void:
	open_slot = "" if open_slot == slot else slot
	_fill_item_bar()
	_refresh_slots()


func _fill_item_bar() -> void:
	for child in item_buttons.get_children():
		child.free()
	item_bar.visible = not open_slot.is_empty()
	if open_slot.is_empty():
		return
	item_bar_title.text = "%s: pick an item" % SLOT_TITLES[open_slot]
	for item: int in _items_of(open_slot):
		var button := _item_button(ITEM_SIZE)
		var tier := _item_tier(open_slot, item)
		button.text = _item_name(open_slot, item) + ("\nTier %d" % tier if tier > 0 else "")
		button.icon = _icon(open_slot, item)
		button.tooltip_text = _tooltip(open_slot, item)
		button.toggle_mode = true
		button.set_meta("item", item)
		button.pressed.connect(_pick.bind(open_slot, item))
		if open_slot in KING_SLOTS:
			var badge := _add_badge(button, open_slot, ITEM_SIZE)
			badge.item = item
		item_buttons.add_child(button)
	_refresh_item_bar()


func _refresh_item_bar() -> void:
	var two_handed := Equipment.hands(_editing.weapon) == 2
	for button: Button in item_buttons.get_children():
		var item: int = button.get_meta("item")
		for badge in button.get_children():
			if badge is CosmeticIcon:
				badge.look = _king_edit
				badge.queue_redraw()
		button.set_pressed_no_signal(item == _item_of(open_slot))
		button.disabled = open_slot == OFF and two_handed and item != Equipment.Shield.NONE
		if button.disabled:
			button.tooltip_text = "%s needs both hands." % Equipment.WEAPON_NAMES[_editing.weapon]


## The player picks `item` for `slot` in the item bar.
func _pick(slot: String, item: int) -> void:
	match slot:
		MAIN:
			_editing.weapon = item as Equipment.Weapon
			if Equipment.hands(_editing.weapon) == 2 and _editing.shield != Equipment.Shield.NONE:
				_editing.shield = Equipment.Shield.NONE
				status_label.text = "%s needs both hands: shield removed." % Equipment.WEAPON_NAMES[_editing.weapon]
		OFF:
			_editing.shield = item as Equipment.Shield
		ARMOR:
			_editing.armor = item as Equipment.Armor
		CROWN:
			_king_edit.crown = item as KingLook.Crown
		METAL:
			_king_edit.metal = item as KingLook.Metal
		CAPE:
			_king_edit.cape = item as KingLook.Cape
	_changed()


func _refresh_slots() -> void:
	_design_slots.visible = not editing_king
	_king_slots.visible = editing_king
	var two_handed := Equipment.hands(_editing.weapon) == 2
	for slot: String in slot_buttons:
		if (slot in KING_SLOTS) != editing_king:
			continue
		var button := slot_buttons[slot]
		if _slot_badges.has(slot):
			_slot_badges[slot].item = _item_of(slot)
			_slot_badges[slot].look = _king_edit
			_slot_badges[slot].queue_redraw()
		var item := _item_of(slot)
		if not _slot_badges.has(slot):
			button.icon = _icon(slot, item)
		button.text = _item_name(slot, item)
		button.tooltip_text = "%s: %s. Click to change." % [SLOT_TITLES[slot], _tooltip(slot, item)]
		button.set_pressed_no_signal(slot == open_slot)
	# A two-handed weapon takes both hands: one wide slot.
	slot_buttons[OFF].get_parent().visible = not two_handed
	slot_buttons[MAIN].custom_minimum_size = Vector2(SLOT_SIZE.x * 2.0 + 2.0, SLOT_SIZE.y) if two_handed else SLOT_SIZE
	_slot_captions[MAIN].text = "Both hands" if two_handed else SLOT_TITLES[MAIN]
	if two_handed and open_slot == OFF:
		open_slot = ""
		_fill_item_bar()


# --- Editing ---

func _open(preset: UnitPreset, saved_index: int) -> void:
	_editing = preset.copy()
	_editing.built_in = false
	_editing_saved = saved_index
	_dirty = false
	_set_king_mode(false)
	name_edit.text = _editing.preset_name
	notes_edit.text = _editing.notes
	_refresh()
	delete_button.disabled = saved_index < 0


## Shows the king (his looks) in the editor instead of a design.
func _open_king() -> void:
	_king_edit = _king.copy()
	_editing_saved = -1
	_dirty = false
	_set_king_mode(true)
	design_list.deselect_all()
	name_edit.text = _king_edit.king_name
	status_label.text = ""
	_refresh()


func _set_king_mode(on: bool) -> void:
	if _king_edit == null:
		_king_edit = _king.copy() if _king else KingLook.new()
	if editing_king != on:
		open_slot = ""
		_fill_item_bar()
	editing_king = on
	king_button.set_pressed_no_signal(on)
	notes_edit.visible = not on
	notes_count.visible = not on
	copy_button.disabled = on
	delete_button.disabled = true
	name_edit.max_length = KingLook.MAX_NAME_LENGTH if on else UnitPreset.MAX_NAME_LENGTH
	name_edit.placeholder_text = "King's name (optional), e.g. Alfonso the Bold" if on else "Name, e.g. Heavy maceman"


func _new_design() -> void:
	_open(UnitPreset.make("", Equipment.Weapon.NONE, Equipment.Armor.NONE, Equipment.Shield.NONE), -1)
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


func _changed() -> void:
	_dirty = true
	_refresh()


## Why the design can't be saved as it is: its own problems, and names
## already taken.
func save_problems() -> PackedStringArray:
	if editing_king:
		return PackedStringArray()  # Every look is fine; the name is optional.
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
	var shown := _king_edit if editing_king else _king
	if shown:
		king_button.text = "        " + (shown.king_name if not shown.king_name.is_empty() else "King")
		_king_badge.item = shown.crown
		_king_badge.look = shown
		_king_badge.queue_redraw()
	preview.king = _king_edit if editing_king else null
	preview.weapon = _editing.weapon
	preview.armor = _editing.armor
	preview.shield = _editing.shield
	preview.queue_redraw()
	_refresh_slots()
	if not open_slot.is_empty():
		_refresh_item_bar()
	notes_count.text = "%d / %d" % [notes_edit.text.length(), UnitPreset.MAX_NOTES_LENGTH]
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
	if editing_king:
		p = UnitPreset.make("King", King.WEAPON, King.ARMOR, King.SHIELD)
		stats_box.add_child(UiStyle.label("Your king", 15))
		lines.append("If he dies, you lose the match.")
		lines.append("Gear, the same for every king: %s, %s, %s" % [Equipment.WEAPON_NAMES[King.WEAPON],
				Equipment.SHIELD_NAMES[King.SHIELD], Equipment.ARMOR_NAMES[King.ARMOR]])
		lines.append("Health: %d" % King.KING_HP)
		lines.append("His looks change nothing in a fight.")
	else:
		var tier := p.required_tier()
		stats_box.add_child(UiStyle.label("Needs: " + ("Tier %d" % tier if tier > 0 else "nothing (a bare recruit)"), 15))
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
	lines.append("Speed: %d" % roundi(p.speed()))
	if editing_king:
		pass  # Kings don't ride (yet).
	elif p.can_ride():
		lines.append("Can ride a horse: speed %d" % roundi(p.riding_speed()))
	else:
		lines.append("Can't ride: two-handed weapon")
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
	if editing_king:
		_save_king()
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


func _save_king() -> void:
	_king_edit.king_name = KingLook.clean_name(_king_edit.king_name)
	var err := _king_edit.save(king_path)
	if err != OK:
		status_label.text = "Could not save (error %d)." % err
		return
	_king = _king_edit.copy()
	_open_king()
	status_label.text = "Saved your king."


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

static func _num(value: float) -> String:
	return "%d" % roundi(value) if is_equal_approx(value, roundf(value)) else "%.1f" % value
