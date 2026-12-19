class_name BuildingPanel
extends CanvasLayer
## Info panel, bottom left (where the unit panel sits while our units are
## selected): what the selected building of ours is doing (hp, what it
## stores, production timers and slots), or what the player is inspecting
## that isn't theirs: a resource (amount left of its total), a goods pile,
## an animal, an enemy unit or building. Its commands are on the command
## card. Local only: it reads replicated properties and never changes them.

## Resource names by ResourceNode.Type, as the player sees them.
const RESOURCE_NAMES: Array[String] = ["Tree", "Stone", "Berry bush", "Metal ore"]

@onready var panel: PanelContainer = $Panel
@onready var title: Label = %Title
@onready var body: Label = %Body

## Our selected building, or what is inspected; null hides the panel.
var _target: Node2D = null


func _ready() -> void:
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	title.add_theme_color_override("font_color", UiStyle.TEXT_COLOUR)
	# The emblem sits left of the name.
	var title_style := StyleBoxEmpty.new()
	title_style.content_margin_left = 30.0
	title.add_theme_stylebox_override("normal", title_style)
	title.custom_minimum_size.y = 26.0
	title.draw.connect(_draw_emblem)
	body.add_theme_color_override("font_color", UiStyle.TEXT_COLOUR)
	panel.hide()


## Connected to the game's building_selected_changed.
func show_building(building: Building) -> void:
	_target = building
	_refresh()


## Connected to the game's inspected_changed.
func show_inspected(target: Node2D) -> void:
	_target = target
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(_target) or _target.is_queued_for_deletion() \
			or (_target is Building and (_target as Building).owner_peer == multiplayer.get_unique_id()
				and not (_target as Building).selected):
		_target = null
		panel.hide()
		return
	var name_text := name_of(_target)
	if title.text != name_text:
		title.text = name_text
		title.queue_redraw()
	body.text = describe_any(_target)
	panel.show()
	_fit()


## Containers grow on their own but never shrink: keep the panel at its
## minimum size, pinned to the bottom-left corner.
func _fit() -> void:
	var wanted := panel.get_combined_minimum_size()
	if panel.size.is_equal_approx(wanted):
		return
	panel.offset_right = panel.offset_left + wanted.x
	panel.offset_top = panel.offset_bottom - wanted.y


func _draw_emblem() -> void:
	if not _target is Building:
		return
	var emblem := Sprites.emblem_of(title.text)
	if emblem != "":
		Sprites.draw_fitted(title, emblem, Rect2(Vector2.ZERO, Vector2(24, 24)))


## The building's name, without the amounts its label adds.
static func title_of(building: Building) -> String:
	return building.label().split("\n")[0]


## The panel's title for anything it can show.
static func name_of(target: Node2D) -> String:
	if target is Building:
		return title_of(target as Building)
	if target is Unit:
		return UnitKinds.name_of(target as Unit)
	if target is Carcass:
		return "%s carcass" % Animal.NAMES[(target as Carcass).species]
	if target is ResourceNode:
		return RESOURCE_NAMES[(target as ResourceNode).type]
	if target is GoodsPile:
		return "Goods pile"
	return ""


## The panel's text for anything it can show.
static func describe_any(target: Node2D) -> String:
	if target is Building:
		var building := target as Building
		var text := describe(building)
		if building.is_inside_tree() and building.owner_peer != building.multiplayer.get_unique_id():
			text = "Enemy building\n" + text.left(text.rfind("\n"))  # No cancel/demolish hint.
		return text
	if target is Unit:
		return UnitPanel.stats_text(target as Unit)
	if target is ResourceNode:
		return describe_resource(target as ResourceNode)
	if target is GoodsPile:
		var pile := target as GoodsPile
		return "Goods: %s\nGear: %s\nAny cart can pick it up" % [goods_text(pile.stored), Gear.text(pile.gear)]
	return ""


## Amount left of the total, and who can gather it.
static func describe_resource(node: ResourceNode) -> String:
	var lines: PackedStringArray = [
		"%s left: %d / %d" % [ResourceNode.TYPE_NAMES[node.type], node.amount, maxi(node.total, node.amount)],
	]
	if node is Carcass:
		lines.append("Workers gather it, or a cart hauls it to a tannery")
	elif node.is_block():
		lines.append("A block of rock: workers dig in from the outside")
	return "\n".join(lines)


## Everything the panel says about `building`, one fact per line. The
## last line is always the cancel / demolish hint.
static func describe(building: Building) -> String:
	if building is StoneWall:
		return wall_text(building as StoneWall)
	var lines: PackedStringArray = []
	var built := building.standing.count(1)
	var blocks := building.standing.size()
	if not building.is_complete:
		lines.append("Blueprint: %d / %d blocks built (%d%%)"
				% [built, blocks, roundi(100.0 * building.total_hp() / maxi(building.max_total_hp(), 1))])
	else:
		lines.append("HP %d / %d   Blocks standing %d / %d"
				% [building.total_hp(), building.max_total_hp(), built, blocks])
		lines.append("Working" if building.is_working() else "Broken: repair it to work again")
	if building is Camp:
		var camp := building as Camp
		if camp.accepts >= 0:
			lines.append("Takes: %s" % ResourceNode.TYPE_NAMES[camp.accepts])
		if camp is Tannery:
			var tannery := camp as Tannery
			lines.append("Takes: carcasses brought by carts")
			lines.append("Carcasses (%d / %d): %s" % [tannery.queued(), Tannery.QUEUE_SIZE, tannery.queue_text()])
		lines.append("Stored: %s" % goods_text(camp.stored))
	elif building is Storage:
		var storage := building as Storage
		lines.append("Stored: %s" % goods_text(storage.stored))
		lines.append("Cart: %s" % cart_text(storage))
		if storage.is_complete:
			lines.append("Carts: %d / %d" % [storage.cart_count, Storage.MAX_CARTS])
	elif building is Producer:
		lines.append_array(slot_lines(building as Producer))
		if building is Barracks:
			lines.append("Gear: %s" % loadout_text(building as Barracks))
			if (building as Barracks).has_loadout():
				lines.append("New troops fetch their gear from an armoury")
	elif building is Forge:
		lines.append_array(forge_lines(building as Forge))
	elif building is Church:
		lines.append_array(church_lines(building as Church))
	elif building is Armoury:
		lines.append("Gear: %s" % Gear.text((building as Armoury).gear))
	elif building is Stable:
		var stable := building as Stable
		lines.append("Riderless horses: %d / %d" % [stable.riderless, Stable.MAX_HORSES])
		lines.append("Next horse: %s" % breed_text(stable))
	lines.append("C to cancel" if not building.is_complete else "Hold Delete to demolish")
	return "\n".join(lines)


## "Wood 12, Stone 3", or "nothing".
static func goods_text(stored: PackedInt32Array) -> String:
	var parts: PackedStringArray = []
	for type in stored.size():
		if stored[type] > 0:
			parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stored[type]])
	return ", ".join(parts) if not parts.is_empty() else "nothing"


static func cart_text(storage: Storage) -> String:
	if storage.cart_left == Storage.CART_OUT:
		return "out"
	if storage.cart_left >= 0.0 and storage.is_complete:
		return "in %.1f s" % storage.cart_left
	return "comes when finished"


static func slot_lines(producer: Producer) -> PackedStringArray:
	var lines: PackedStringArray = []
	var timers := producer.slot_timers
	var out := 0
	for value in timers:
		if value == Producer.SLOT_ALIVE:
			out += 1
	lines.append("%ss: %d / %d out" % [producer.unit_label(), out, timers.size()])
	for slot in timers.size():
		var value := timers[slot]
		var text: String
		if value == Producer.SLOT_ALIVE:
			text = "out"
		elif value == Producer.SLOT_WAITING:
			text = "waiting for repair" if not producer.is_working() else "waiting: population cap or goods"
		elif value == Producer.SLOT_IDLE or not producer.is_complete:
			text = "starts when finished"
		else:
			text = "next in %.1f s" % value
		lines.append("  Slot %d: %s" % [slot + 1, text])
	return lines


static func forge_lines(forge: Forge) -> PackedStringArray:
	var lines: PackedStringArray = []
	lines.append("Order: %s" % ("Auto" if forge.order == Forge.AUTO else Gear.name_of(forge.order)))
	if forge.making != Gear.NONE:
		lines.append("Making: %s, %.1f s left" % [Gear.name_of(forge.making), forge.making_left])
	elif Gear.total(forge.output) >= Forge.OUTPUT_CAP:
		lines.append("Waiting: full, a cart must take the gear to an armoury")
	elif forge.is_complete:
		lines.append("Waiting for inputs (carts bring them from the storage)")
	lines.append("Inputs: %s" % goods_text(forge.inputs))
	lines.append("Ready for a cart: %s" % Gear.text(forge.output))
	return lines


static func church_lines(church: Church) -> PackedStringArray:
	var lines: PackedStringArray = []
	if church.researching != Research.NONE:
		lines.append("Researching: %s, %.1f s left" % [Research.name_of(church.researching), church.research_left])
	elif church.is_complete:
		lines.append("Pick what to research on the command card")
	var game := church.get_tree().get_first_node_in_group("game") if church.is_inside_tree() else null
	if game:
		lines.append("Gear tiers: weapons %d, armour %d" % [game.my_gear_tier(Gear.Track.WEAPONS),
				game.my_gear_tier(Gear.Track.ARMOUR)])
	return lines


static func breed_text(stable: Stable) -> String:
	if not stable.is_complete:
		return "starts when finished"
	if not stable.is_working():
		return "stopped until repaired"
	if stable.riderless >= Stable.MAX_HORSES:
		return "stable full"
	return "in %.1f s" % stable.breed_left


## "Sword, Mail, Round shield": what the barracks' new troops fetch.
static func loadout_text(barracks: Barracks) -> String:
	var values := barracks.wanted()
	return "%s, %s, %s" % [Equipment.WEAPON_NAMES[values[0]], Equipment.ARMOR_NAMES[values[1]],
			Equipment.SHIELD_NAMES[values[2]]]


## A stone wall is shown block by block: the selected one.
static func wall_text(wall: StoneWall) -> String:
	var block := maxi(wall.selected_block, 0)
	var door := wall.is_door_block(block)
	var game := wall.get_tree().get_first_node_in_group("game") if wall.is_inside_tree() else null
	var in_keep: bool = game != null and game.keeps != null and game.keeps.is_keep_wall(wall)
	var lines: PackedStringArray = [
		"%s (block %d of %d)" % ["Keep door" if door else "Stone wall", block + 1, wall.block_count()],
		"HP %d / %d" % [wall.hp_of_block(block), StoneWall.KEEP_DOOR_HP if door else StoneWall.STONE_HP],
		"Under construction" if not wall.is_complete else "Part of a keep" if in_keep else "Close a ring of walls to make a keep",
		"Hold Delete to demolish this block" if wall.is_complete else "C cancels this block",
	]
	return "\n".join(lines)
