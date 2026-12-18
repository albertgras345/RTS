extends SceneTree
## Headless unit panel test, no network (offline peer = 1, owns everything).
## Run: godot --headless --path . -s tests/test_unit_panel.gd
## Exits with code 0 if every check passes, 1 otherwise.
##
## Rules: the panel is hidden with nothing selected; one unit shows its name
## and HP, a troop also shows its equipment; a group shows a count and one
## portrait per kind with how many are selected, and clicking a kind's
## portrait keeps only that kind (Shift + click drops it); a double click
## picks the units of the same kind and owner inside the view; the stats popup lists the troop's fighting stats; the
## build menu sits inside the panel and is shown only while the game says a
## worker is selected; enemy units are never shown.

const PANEL_SCENE := preload("res://scenes/ui/unit_panel.tscn")
const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const W := Equipment.Weapon
const A := Equipment.Armor
const S := Equipment.Shield

var _failures: PackedStringArray = []
var _done := false


## Runs once, on the first frame (autoloads exist by then).
func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	return true


func _run() -> void:
	var units := Node2D.new()
	root.add_child(units)
	var panel: PanelContainer = PANEL_SCENE.instantiate()
	root.add_child(panel)
	panel.units_root = units

	var sword: Unit = UNIT_SCENE.instantiate()
	units.add_child(sword)
	sword.equip(W.SWORD, A.MAIL, S.ROUND)
	var bow: Unit = UNIT_SCENE.instantiate()
	units.add_child(bow)
	bow.equip(W.BOW, A.HARDENED_LEATHER, S.NONE)
	var worker: Worker = WORKER_SCENE.instantiate()
	units.add_child(worker)
	var enemy: Unit = UNIT_SCENE.instantiate()
	enemy.owner_peer = 2
	units.add_child(enemy)

	panel.refresh()
	_check(not panel.visible, "hidden with nothing selected")

	enemy.selected = true
	panel.refresh()
	_check(not panel.visible, "an enemy unit is never shown")
	enemy.selected = false

	sword.selected = true
	panel.refresh()
	_check(panel.visible, "shown with one troop selected")
	_check(panel.name_label.text == "Swordsman", "troop named by its weapon, got '%s'" % panel.name_label.text)
	_check(panel.group_label.text == "HP %d/%d" % [sword.hp, sword.max_hp()], "single unit shows HP")
	_check(panel.equipment.visible, "troop shows its equipment")
	_check(panel.weapon_slot.text == "Weapon: Sword", "weapon slot, got '%s'" % panel.weapon_slot.text)
	_check(panel.armor_slot.text == "Armour: Mail", "armour slot, got '%s'" % panel.armor_slot.text)
	_check(panel.shield_slot.text == "Shield: Round shield", "shield slot, got '%s'" % panel.shield_slot.text)
	_check(not panel.build_menu.visible, "no build menu without the game asking")

	var stats: String = panel.stats_text(sword)
	for part in ["Swordsman", "HP: ", "Speed: ", "Damage: Cutting 12, Piercing 7", "Reach: 46",
			"Attack every: ", "Protection: Cutting 7, Piercing 3.5, Blunt 4", "Weight carried: "]:
		_check(stats.contains(part), "stats popup has '%s'" % part)
	_check(panel.stats_text(bow).contains("(ranged)"), "bow stats say ranged")

	sword.selected = false
	worker.selected = true
	panel.set_build_menu_visible(true)
	panel.refresh()
	_check(panel.name_label.text == "Worker", "worker name")
	_check(not panel.equipment.visible, "worker has no equipment slots")
	_check(panel.build_menu.visible, "build menu shown inside the panel for workers")
	_check(panel.build_menu.get_parent().get_parent() == panel, "build menu is part of the unit panel")
	_check(panel.stats_text(worker).contains("Carrying: nothing"), "worker stats say what it carries")

	sword.selected = true
	bow.selected = true
	panel.refresh()
	_check(panel.name_label.text == "3 selected", "group count, got '%s'" % panel.name_label.text)
	_check(panel.portraits.visible and not panel.portrait.visible, "a group shows small portraits, not the big one")
	_check(panel.portraits.get_child_count() == 3, "one portrait per kind, got %d" % panel.portraits.get_child_count())
	_check(not panel.equipment.visible, "no equipment slots for a group")

	var sword2: Unit = UNIT_SCENE.instantiate()
	units.add_child(sword2)
	sword2.equip(W.SWORD, A.NONE, S.NONE)
	sword2.selected = true
	panel.refresh()
	_check(panel.portraits.get_child_count() == 3, "two swordsmen share a portrait")
	_check(_tile_count(panel, 0) == "2", "most common kind first, with its count, got '%s'" % _tile_count(panel, 0))
	_check(panel.kind_unit(0) == sword, "the swordsman tile shows the first swordsman")
	_check(_tile_count(panel, 1) == "1", "archer tile counts 1")

	panel.select_kind(0, true)  # Shift + click: drop the swordsmen.
	_check(not sword.selected and not sword2.selected and bow.selected and worker.selected,
			"Shift + click on a portrait deselects that kind")
	sword.selected = true
	sword2.selected = true
	panel.refresh()
	panel.select_kind(0)  # Click: only the swordsmen.
	_check(sword.selected and sword2.selected and not bow.selected and not worker.selected,
			"click on a portrait keeps only that kind")
	_check(panel.portraits.get_child_count() == 1, "one tile left, got %d" % panel.portraits.get_child_count())
	bow.selected = true
	worker.selected = true

	# Double click: same kind, same owner, inside the view.
	sword.position = Vector2(100, 100)
	sword2.position = Vector2(300, 100)
	var far_sword: Unit = UNIT_SCENE.instantiate()
	units.add_child(far_sword)
	far_sword.equip(W.SWORD, A.NONE, S.NONE)
	far_sword.position = Vector2(5000, 100)
	var enemy_sword: Unit = UNIT_SCENE.instantiate()
	enemy_sword.owner_peer = 2
	units.add_child(enemy_sword)
	enemy_sword.equip(W.SWORD, A.NONE, S.NONE)
	enemy_sword.position = Vector2(200, 100)
	bow.position = Vector2(150, 100)
	var same := UnitKinds.same_kind_in(units.get_children(), sword, Rect2(0, 0, 1000, 600))
	_check(same.size() == 2 and sword in same and sword2 in same,
			"double click picks our swordsmen on screen only, got %d" % same.size())
	far_sword.free()
	enemy_sword.free()
	sword2.free()

	for unit: Unit in [sword, bow, worker]:
		unit.selected = false
	panel.set_build_menu_visible(false)
	panel.refresh()
	_check(not panel.visible, "hidden again once nothing is selected")

	for failure in _failures:
		printerr("test_unit_panel: FAIL: ", failure)
	if _failures.is_empty():
		print("test_unit_panel: PASS")
	quit(0 if _failures.is_empty() else 1)


func _tile_count(panel: PanelContainer, index: int) -> String:
	if index >= panel.portraits.get_child_count():
		return ""
	return (panel.portraits.get_child(index).get_child(0) as Label).text


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
