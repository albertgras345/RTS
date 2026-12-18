extends SceneTree
## Headless unit design test: UnitPreset rules, saving and loading, and the
## unit designer screen driven like a player would.
## Run: godot --headless --path . -s tests/test_unit_presets.gd
## Exits with code 0 if every check passes, 1 otherwise.

const PATH := "user://test_unit_presets.json"
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield
const M := Equipment.Mount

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
	var knight := UnitPreset.make("Knight", W.SWORD, A.FULL_PLATE, S.ROUND, M.HORSE, "Heavy rider")
	_check(knight.is_valid(), "sword, shield, plate and horse is a valid design: %s" % [knight.problems()])
	_check(knight.required_tier() == 3, "full plate makes it tier 3, got %d" % knight.required_tier())
	_check(knight.required_buildings() == PackedStringArray(["Stable"]), "a horse needs a stable")
	_check(is_equal_approx(knight.speed(), (Unit.SPEED - 32.0 - 3.0 - 5.0) * Unit.MOUNTED_SPEED_FACTOR),
			"a rider walks at horse speed minus the weight, got %.1f" % knight.speed())

	var recruit := UnitPreset.make("Recruit", W.NONE, A.NONE, S.NONE, M.NONE)
	_check(recruit.required_tier() == 0, "a bare recruit needs no tier")
	_check(recruit.required_buildings().is_empty(), "a bare recruit needs no building")

	_check(not UnitPreset.make("x", W.BOW, A.NONE, S.ROUND, M.NONE).is_valid(), "bow + shield is refused")
	_check(not UnitPreset.make("x", W.HALBERD, A.NONE, S.NONE, M.HORSE).is_valid(), "halberd on horseback is refused")
	_check(not UnitPreset.make("  ", W.SWORD, A.NONE, S.NONE, M.NONE).is_valid(), "a blank name is refused")
	_check(not UnitPreset.make("x".repeat(UnitPreset.MAX_NAME_LENGTH + 1), W.SWORD, A.NONE, S.NONE, M.NONE).is_valid(),
			"a too long name is refused")
	_check(not UnitPreset.make("x", W.SWORD, A.NONE, S.NONE, M.NONE, "n".repeat(UnitPreset.MAX_NOTES_LENGTH + 1)).is_valid(),
			"too long notes are refused")

	var mace := UnitPreset.make("Maceman", W.MACE, A.GAMBESON, S.ROUND, M.NONE)
	_check(is_equal_approx(mace.damage_against(A.FULL_PLATE), 6.5), "mace does 6.5 to full plate")
	_check(is_equal_approx(mace.attack_interval(), 1.1 / 0.85), "gambeson slows the mace to 85%")

	for preset in UnitPreset.built_ins():
		_check(preset.is_valid() and preset.built_in, "built-in %s should be valid" % preset.preset_name)


func _check_saving() -> void:
	var list: Array[UnitPreset] = [
		UnitPreset.make("Knight", W.SWORD, A.FULL_PLATE, S.ROUND, M.HORSE, "Heavy rider"),
		UnitPreset.make("Crossbow", W.CROSSBOW, A.SCALE, S.NONE, M.NONE),
	]
	list.append_array(UnitPreset.built_ins())  # Built-ins are never written.
	_check(UnitPreset.save_all(list, PATH) == OK, "saving should work")
	var loaded := UnitPreset.load_saved(PATH)
	_check(loaded.size() == 2, "two designs saved (built-ins left out), loaded %d" % loaded.size())
	if loaded.size() == 2:
		var k := loaded[0]
		_check(k.preset_name == "Knight" and k.notes == "Heavy rider" and k.weapon == W.SWORD
				and k.armor == A.FULL_PLATE and k.shield == S.ROUND and k.mount == M.HORSE,
				"a saved design comes back the same")
	var text := FileAccess.get_file_as_string(PATH)
	_check(text.contains("\"FULL_PLATE\""), "items are saved by name, not number")

	# Broken or unknown entries are skipped, the rest still load.
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "presets": [
		{"name": "Good", "notes": "", "weapon": "AXE", "armor": "GAMBESON", "shield": "NONE", "mount": "NONE"},
		{"name": "Ghost", "notes": "", "weapon": "LASER", "armor": "NONE", "shield": "NONE", "mount": "NONE"},
		{"name": "Bad", "notes": "", "weapon": "BOW", "armor": "NONE", "shield": "ROUND", "mount": "NONE"},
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
	root.add_child(designer)
	if designer.design_list == null:
		_check(false, "the designer didn't build its screen")
		return
	var built_in_count := UnitPreset.built_ins().size()
	_check(designer.design_list.item_count == built_in_count, "only the built-ins at first")

	# A built-in can't be saved under its own name.
	designer.name_edit.text = "Archer"
	designer.name_edit.text_changed.emit("Archer")
	_check(designer.save_button.disabled, "a built-in's name can't be reused")

	# New design: pick a bow while carrying a shield and riding.
	designer.design_list.item_selected.emit(0)  # Unsaved changes: asks first.
	_check(designer.discard_dialog.visible, "leaving unsaved changes should ask first")
	designer.discard_dialog.confirmed.emit()
	designer.discard_dialog.hide()
	designer._new_design()
	_pick(designer.weapon_option, W.SWORD)
	_pick(designer.shield_option, S.ROUND)
	_pick(designer.mount_option, M.HORSE)
	_pick(designer.armor_option, A.MAIL)
	_check(designer.needs_label.text.contains("Tier 2") and designer.needs_label.text.contains("Stable"),
			"needs tier 2 and a stable: '%s'" % designer.needs_label.text)
	_check(designer.save_button.disabled, "no name yet: can't save")
	_pick(designer.weapon_option, W.BOW)
	_check(designer._editing.shield == S.NONE and designer._editing.mount == M.NONE,
			"a two-handed weapon drops the shield and the horse")
	_check(designer.shield_option.is_item_disabled(S.ROUND) and designer.mount_option.is_item_disabled(M.HORSE),
			"with a bow, shields and horses can't be picked")
	designer.name_edit.text = "Mailed archer"
	designer.name_edit.text_changed.emit("Mailed archer")
	designer.notes_edit.text = "Holds the wall."
	designer.notes_edit.text_changed.emit()
	_check(not designer.save_button.disabled, "a named, valid design can be saved: %s" % [designer.save_problems()])
	designer.save_button.pressed.emit()
	var saved := UnitPreset.load_saved(PATH)
	_check(saved.size() == 1 and saved[0].preset_name == "Mailed archer" and saved[0].weapon == W.BOW
			and saved[0].armor == A.MAIL and saved[0].notes == "Holds the wall.", "the design is saved to disk")
	_check(designer.design_list.item_count == built_in_count + 1, "the saved design shows in the list")

	# Too long notes are cut.
	designer.notes_edit.text = "n".repeat(UnitPreset.MAX_NOTES_LENGTH + 50)
	designer.notes_edit.text_changed.emit()
	_check(designer.notes_edit.text.length() == UnitPreset.MAX_NOTES_LENGTH, "notes are cut at the limit")

	# Copy it, then the copy can't take the original's name.
	designer._copy_design()
	designer.name_edit.text = "Mailed archer"
	designer.name_edit.text_changed.emit("Mailed archer")
	_check(designer.save_button.disabled, "two designs can't share a name")
	designer.name_edit.text = "Light archer"
	designer.name_edit.text_changed.emit("Light archer")
	_pick(designer.armor_option, A.HARDENED_LEATHER)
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
	_check(saved.size() == 1 and saved[0].preset_name == "Light archer", "the chosen design is deleted")
	designer.design_list.select(0)
	designer.design_list.item_selected.emit(0)
	_check(designer.delete_button.disabled, "built-ins can't be deleted")
	designer.free()
	_designer_checked = true


## Picks item `index` in `option` as a player would.
func _pick(option: OptionButton, index: int) -> void:
	option.select(index)
	option.item_selected.emit(index)


func _remove_file() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func _check(ok: bool, what: String) -> void:
	if not ok and what not in _failures:
		_failures.append(what)
