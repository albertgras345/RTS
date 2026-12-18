extends SceneTree
## Headless unit design test: UnitPreset rules, saving and loading, and the
## unit designer screen driven like a player would (slots, item bar, save,
## copy, delete).
## Run: godot --headless --path . -s tests/test_unit_presets.gd
## Exits with code 0 if every check passes, 1 otherwise.

const PATH := "user://test_unit_presets.json"
const KING_PATH := "user://test_unit_presets_king.json"
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield

var _failures: PackedStringArray = []
var _designer_checked := false


func _initialize() -> void:
	_remove_file()
	_check_rules()
	_check_saving()


## The screen needs a running tree (its _ready), so it's checked on the
## first frame.
func _process(_delta: float) -> bool:
	_check_designer()
	_remove_file()
	_check(_designer_checked, "the designer checks stopped half way (script error?)")
	if _failures.is_empty():
		print("test_unit_presets: PASS")
	else:
		for f in _failures:
			printerr("test_unit_presets: FAIL: ", f)
	quit(0 if _failures.is_empty() else 1)
	return true


func _check_rules() -> void:
	var knight := UnitPreset.make("Knight", W.SWORD, A.FULL_PLATE, S.ROUND, "Heavy")
	_check(knight.is_valid(), "sword, shield and plate is a valid design: %s" % [knight.problems()])
	_check(knight.required_tier() == 3, "full plate makes it tier 3, got %d" % knight.required_tier())
	_check(knight.can_ride(), "a one-handed design can ride")
	_check(is_equal_approx(knight.speed(), Unit.SPEED - 32.0 - 3.0 - 5.0), "speed on foot minus the weight")
	_check(is_equal_approx(knight.riding_speed(), knight.speed() * Unit.MOUNTED_SPEED_FACTOR), "riding speed")
	_check(not UnitPreset.make("x", W.HALBERD, A.NONE, S.NONE).can_ride(), "a halberdier can't ride")

	var recruit := UnitPreset.make("Recruit", W.NONE, A.NONE, S.NONE)
	_check(recruit.required_tier() == 0, "a bare recruit needs no tier")

	_check(not UnitPreset.make("x", W.BOW, A.NONE, S.ROUND).is_valid(), "bow + shield is refused")
	_check(not UnitPreset.make("  ", W.SWORD, A.NONE, S.NONE).is_valid(), "a blank name is refused")
	_check(not UnitPreset.make("x".repeat(UnitPreset.MAX_NAME_LENGTH + 1), W.SWORD, A.NONE, S.NONE).is_valid(),
			"a too long name is refused")
	_check(not UnitPreset.make("x", W.SWORD, A.NONE, S.NONE, "n".repeat(UnitPreset.MAX_NOTES_LENGTH + 1)).is_valid(),
			"too long notes are refused")

	var mace := UnitPreset.make("Maceman", W.MACE, A.GAMBESON, S.ROUND)
	_check(is_equal_approx(mace.damage_against(A.FULL_PLATE), 6.5), "mace does 6.5 to full plate")
	_check(is_equal_approx(mace.attack_interval(), 1.1 / 0.85), "gambeson slows the mace to 85%")

	for preset in UnitPreset.built_ins():
		_check(preset.is_valid() and preset.built_in, "built-in %s should be valid" % preset.preset_name)


func _check_saving() -> void:
	var list: Array[UnitPreset] = [
		UnitPreset.make("Knight", W.SWORD, A.FULL_PLATE, S.ROUND, "Heavy"),
		UnitPreset.make("Crossbow", W.CROSSBOW, A.SCALE, S.NONE),
	]
	list.append_array(UnitPreset.built_ins())  # Built-ins are never written.
	_check(UnitPreset.save_all(list, PATH) == OK, "saving should work")
	var loaded := UnitPreset.load_saved(PATH)
	_check(loaded.size() == 2, "two designs saved (built-ins left out), loaded %d" % loaded.size())
	if loaded.size() == 2:
		var k := loaded[0]
		_check(k.preset_name == "Knight" and k.notes == "Heavy" and k.weapon == W.SWORD
				and k.armor == A.FULL_PLATE and k.shield == S.ROUND, "a saved design comes back the same")
	_check(FileAccess.get_file_as_string(PATH).contains("\"FULL_PLATE\""), "items are saved by name, not number")

	# Broken or unknown entries are skipped, the rest still load. An unknown
	# extra field (an old "mount") is ignored.
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "presets": [
		{"name": "Good", "notes": "", "weapon": "AXE", "armor": "GAMBESON", "shield": "NONE", "mount": "HORSE"},
		{"name": "Ghost", "notes": "", "weapon": "LASER", "armor": "NONE", "shield": "NONE"},
		{"name": "Bad", "notes": "", "weapon": "BOW", "armor": "NONE", "shield": "ROUND"},
		"nonsense",
	]}))
	file.close()
	loaded = UnitPreset.load_saved(PATH)
	_check(loaded.size() == 1 and loaded[0].preset_name == "Good", "only the good entry loads, got %d" % loaded.size())

	file = FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{ not json")
	file.close()
	_check(UnitPreset.load_saved(PATH).is_empty(), "an unreadable file gives no designs")
	_remove_file()
	_check(UnitPreset.load_saved(PATH).is_empty(), "no file gives no designs")


## The screen, driven through its controls.
func _check_designer() -> void:
	var designer := UnitDesigner.new()
	designer.save_path = PATH
	designer.king_path = KING_PATH
	root.add_child(designer)
	if designer.design_list == null:
		_check(false, "the designer didn't build its screen")
		return
	var built_in_count := UnitPreset.built_ins().size()
	_check(designer.design_list.item_count == built_in_count, "only the built-ins at first")
	_check(not designer.item_bar.visible, "the item bar starts closed")

	# A built-in can't be saved under its own name.
	designer.name_edit.text = "Archer"
	designer.name_edit.text_changed.emit("Archer")
	_check(designer.save_button.disabled, "a built-in's name can't be reused")

	# Leaving unsaved changes asks first.
	designer.design_list.item_selected.emit(0)
	_check(designer.discard_dialog.visible, "leaving unsaved changes should ask first")
	designer.discard_dialog.confirmed.emit()
	designer.discard_dialog.hide()

	# New design, equipped through the slots and the item bar.
	designer._new_design()
	_click_slot(designer, UnitDesigner.MAIN)
	_check(designer.item_bar.visible and designer.item_buttons.get_child_count() == W.size(),
			"the main hand slot opens a bar with every weapon")
	_pick_item(designer, W.SWORD)
	_check(designer.preview.weapon == W.SWORD, "the preview shows the sword at once")
	_click_slot(designer, UnitDesigner.OFF)
	_check(designer.item_buttons.get_child_count() == S.size(), "the off hand slot shows the shields")
	_pick_item(designer, S.ROUND)
	_click_slot(designer, UnitDesigner.ARMOR)
	_pick_item(designer, A.MAIL)
	_check(designer.preview.shield == S.ROUND and designer.preview.armor == A.MAIL, "the preview follows every slot")
	_click_slot(designer, UnitDesigner.ARMOR)
	_check(not designer.item_bar.visible, "clicking the open slot again closes the bar")
	_check(designer.save_button.disabled, "no name yet: can't save")

	# A two-handed weapon takes both hands.
	_click_slot(designer, UnitDesigner.MAIN)
	_pick_item(designer, W.BOW)
	_check(designer._editing.shield == S.NONE, "a two-handed weapon drops the shield")
	_check(not designer.slot_buttons[UnitDesigner.OFF].is_visible_in_tree(), "the off hand slot merges into the main hand")
	_check(designer.slot_buttons[UnitDesigner.MAIN].custom_minimum_size.x > UnitDesigner.SLOT_SIZE.x * 1.5,
			"the main hand slot spans both hands")
	_pick_item(designer, W.SWORD)
	_check(designer.slot_buttons[UnitDesigner.OFF].is_visible_in_tree(), "a one-handed weapon frees the off hand again")
	_click_slot(designer, UnitDesigner.OFF)
	_pick_item(designer, S.ROUND)
	_click_slot(designer, UnitDesigner.MAIN)
	_pick_item(designer, W.CROSSBOW)
	_click_slot(designer, UnitDesigner.MAIN)

	designer.name_edit.text = "Mailed crossbow"
	designer.name_edit.text_changed.emit("Mailed crossbow")
	designer.notes_edit.text = "Holds the wall."
	designer.notes_edit.text_changed.emit()
	_check(not designer.save_button.disabled, "a named, valid design can be saved: %s" % [designer.save_problems()])
	designer.save_button.pressed.emit()
	var saved := UnitPreset.load_saved(PATH)
	_check(saved.size() == 1 and saved[0].preset_name == "Mailed crossbow" and saved[0].weapon == W.CROSSBOW
			and saved[0].armor == A.MAIL and saved[0].shield == S.NONE and saved[0].notes == "Holds the wall.",
			"the design is saved to disk")
	_check(designer.design_list.item_count == built_in_count + 1, "the saved design shows in the list")

	# Too long notes are cut.
	designer.notes_edit.text = "n".repeat(UnitPreset.MAX_NOTES_LENGTH + 50)
	designer.notes_edit.text_changed.emit()
	_check(designer.notes_edit.text.length() == UnitPreset.MAX_NOTES_LENGTH, "notes are cut at the limit")

	# Copy it; the copy can't take the original's name.
	designer._copy_design()
	designer.name_edit.text = "Mailed crossbow"
	designer.name_edit.text_changed.emit("Mailed crossbow")
	_check(designer.save_button.disabled, "two designs can't share a name")
	designer.name_edit.text = "Light crossbow"
	designer.name_edit.text_changed.emit("Light crossbow")
	_click_slot(designer, UnitDesigner.ARMOR)
	_pick_item(designer, A.HARDENED_LEATHER)
	designer.save_button.pressed.emit()
	_check(UnitPreset.load_saved(PATH).size() == 2, "the copy is saved as a second design")

	# Delete the first saved one (with confirmation).
	designer.design_list.select(built_in_count)
	designer.design_list.item_selected.emit(built_in_count)
	_check(not designer.delete_button.disabled, "saved designs can be deleted")
	designer.delete_button.pressed.emit()
	_check(designer.delete_dialog.visible, "deleting asks first")
	designer.delete_dialog.confirmed.emit()
	saved = UnitPreset.load_saved(PATH)
	_check(saved.size() == 1 and saved[0].preset_name == "Light crossbow", "the chosen design is deleted")
	designer.design_list.select(0)
	designer.design_list.item_selected.emit(0)
	_check(designer.delete_button.disabled, "built-ins can't be deleted")
	_check_king(designer)
	designer.free()
	_designer_checked = true


## The king, fixed at the top: only his looks change.
func _check_king(designer: UnitDesigner) -> void:
	_check(designer.king_button.get_index() < designer.design_list.get_index(), "the king sits above the designs")
	designer.king_button.pressed.emit()
	_check(designer.editing_king, "clicking the king opens him")
	_check(designer.preview.king != null, "the preview shows the king")
	_check(not designer.slot_buttons[UnitDesigner.MAIN].is_visible_in_tree()
			and designer.slot_buttons[UnitDesigner.CAPE].is_visible_in_tree(),
			"the king shows his looks, not gear slots")
	_check(not designer.notes_edit.visible and designer.copy_button.disabled and designer.delete_button.disabled,
			"the king has no notes and can't be copied or deleted")
	_check(designer.save_button.disabled, "nothing to save yet")

	_click_slot(designer, UnitDesigner.CAPE)
	_check(designer.item_buttons.get_child_count() == KingLook.Cape.size(), "the cape slot lists every cape")
	_pick_item(designer, KingLook.Cape.PURPLE)
	_click_slot(designer, UnitDesigner.CROWN)
	_pick_item(designer, KingLook.Crown.JEWELLED)
	_click_slot(designer, UnitDesigner.METAL)
	_pick_item(designer, KingLook.Metal.SILVER)
	_check(designer.preview.king.cape == KingLook.Cape.PURPLE and designer.preview.king.crown == KingLook.Crown.JEWELLED
			and designer.preview.king.metal == KingLook.Metal.SILVER, "the preview follows his looks")
	designer.name_edit.text = "Alfonso"
	designer.name_edit.text_changed.emit("Alfonso")
	_check(not designer.save_button.disabled, "a changed king can be saved")
	designer.save_button.pressed.emit()
	var saved := KingLook.load_saved(KING_PATH)
	_check(saved.king_name == "Alfonso" and saved.cape == KingLook.Cape.PURPLE and saved.crown == KingLook.Crown.JEWELLED
			and saved.metal == KingLook.Metal.SILVER, "the king's look is saved")
	_check(designer.king_button.text.contains("Alfonso"), "the king's button shows his name")

	# Leaving him with unsaved changes asks first; then a design opens.
	designer.name_edit.text = "Alfonso II"
	designer.name_edit.text_changed.emit("Alfonso II")
	designer.design_list.item_selected.emit(0)
	_check(designer.discard_dialog.visible, "leaving an unsaved king asks first")
	designer.discard_dialog.confirmed.emit()
	designer.discard_dialog.hide()
	_check(not designer.editing_king and designer.slot_buttons[UnitDesigner.MAIN].is_visible_in_tree(),
			"picking a design leaves the king")
	_check(KingLook.load_saved(KING_PATH).king_name == "Alfonso", "discarded changes aren't saved")


func _click_slot(designer: UnitDesigner, slot: String) -> void:
	designer.slot_buttons[slot].pressed.emit()


## Clicks `item` in the open item bar, as a player would.
func _pick_item(designer: UnitDesigner, item: int) -> void:
	for button: Button in designer.item_buttons.get_children():
		if button.get_meta("item") == item:
			_check(not button.disabled, "item %d should be pickable in the %s bar" % [item, designer.open_slot])
			button.pressed.emit()
			return
	_check(false, "item %d not in the %s bar" % [item, designer.open_slot])


func _remove_file() -> void:
	for path in [PATH, KING_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
