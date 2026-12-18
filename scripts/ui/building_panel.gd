class_name BuildingPanel
extends CanvasLayer
## Info panel for the building this player has selected: hp, what it
## stores, its production timers and slots, and its menu (forge orders,
## barracks gear, church research, buying carts). Docked bottom-left, where
## the unit panel sits while units are selected. Local only: it reads the
## building's replicated properties every frame and never changes them.

## Same plain block as the HUD panels.
const PANEL_COLOUR := Color("2b2118e6")
const PANEL_BORDER := Color("6b5232")
const TEXT_COLOUR := Color("f0e6d2")

@onready var panel: PanelContainer = $Panel
@onready var title: Label = %Title
@onready var body: Label = %Body

var _building: Building = null
## Forge: what to make (first entry Auto, then every Gear item).
var _order_row: HBoxContainer
var _order_box: OptionButton
## Barracks: the loadout its troops fetch, one list per slot.
var _loadout_row: HBoxContainer
var _loadout_boxes: Array[OptionButton] = []
## Own storage: buy another cart.
var _cart_button: Button
## Church: one button per topic that can be researched next.
var _research_row: VBoxContainer
var _research_key := ""


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOUR
	style.border_color = PANEL_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	title.add_theme_color_override("font_color", TEXT_COLOUR)
	# The emblem sits left of the name.
	var title_style := StyleBoxEmpty.new()
	title_style.content_margin_left = 30.0
	title.add_theme_stylebox_override("normal", title_style)
	title.custom_minimum_size.y = 26.0
	title.draw.connect(_draw_emblem)
	body.add_theme_color_override("font_color", TEXT_COLOUR)
	_order_row = HBoxContainer.new()
	_order_row.name = "OrderRow"
	var make := Label.new()
	make.text = "Make:"
	make.add_theme_color_override("font_color", TEXT_COLOUR)
	make.add_theme_font_size_override("font_size", 13)
	_order_row.add_child(make)
	_order_box = OptionButton.new()
	_order_box.name = "Order"
	_order_box.focus_mode = Control.FOCUS_NONE
	_order_box.add_theme_font_size_override("font_size", 13)
	_order_box.add_item("Auto", 0)
	for item in Gear.count():
		_order_box.add_item("%s (tier %d)" % [Gear.name_of(item), Gear.tier(item)], item + 1)
	_order_box.item_selected.connect(_on_order_selected)
	_order_row.add_child(_order_box)
	_order_row.hide()
	body.get_parent().add_child(_order_row)
	_loadout_row = HBoxContainer.new()
	_loadout_row.name = "LoadoutRow"
	var gear_label := Label.new()
	gear_label.text = "Gear:"
	gear_label.add_theme_color_override("font_color", TEXT_COLOUR)
	gear_label.add_theme_font_size_override("font_size", 13)
	_loadout_row.add_child(gear_label)
	for names: Array[String] in [Equipment.WEAPON_NAMES, Equipment.ARMOR_NAMES, Equipment.SHIELD_NAMES]:
		var box := OptionButton.new()
		box.focus_mode = Control.FOCUS_NONE
		box.add_theme_font_size_override("font_size", 13)
		for value in names.size():
			box.add_item(names[value], value)
		box.item_selected.connect(_on_loadout_selected.unbind(1))
		_loadout_row.add_child(box)
		_loadout_boxes.append(box)
	_loadout_row.hide()
	body.get_parent().add_child(_loadout_row)
	_cart_button = Button.new()
	_cart_button.name = "BuyCart"
	_cart_button.focus_mode = Control.FOCUS_NONE
	_cart_button.add_theme_font_size_override("font_size", 13)
	_cart_button.text = "Buy cart: %s" % Prices.text(Prices.of_cart())
	_cart_button.pressed.connect(_on_buy_cart)
	_cart_button.hide()
	body.get_parent().add_child(_cart_button)
	_research_row = VBoxContainer.new()
	_research_row.name = "ResearchRow"
	_research_row.hide()
	body.get_parent().add_child(_research_row)
	panel.hide()


## Connected to the game's building_selected_changed.
func show_building(building: Building) -> void:
	# Stone walls have their own menu (WallMenu) in the same spot.
	_building = null if building is StoneWall else building
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(_building) or _building.is_queued_for_deletion() or not _building.selected:
		_building = null
		panel.hide()
		return
	if title.text != title_of(_building):
		title.text = title_of(_building)
		title.queue_redraw()
	body.text = describe(_building)
	_refresh_order()
	_refresh_loadout()
	_refresh_research()
	_refresh_cart_button()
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


## The forge's "Make" choice: only for our own forge; locked tiers greyed out.
func _refresh_order() -> void:
	var forge := _building as Forge
	_order_row.visible = forge != null and forge.is_complete
	if not _order_row.visible or _order_box.get_popup().visible:
		return
	var game := get_tree().get_first_node_in_group("game")
	for item in Gear.count():
		var unlocked: int = game.my_gear_tier(Gear.track(item)) if game else Gear.BASE_TIER
		_order_box.set_item_disabled(item + 1, Gear.tier(item) > unlocked)
	var index := _order_box.get_item_index(forge.order + 1)
	if _order_box.selected != index:
		_order_box.select(index)


## The church's research buttons: the next topic of each track, greyed
## out while it researches or is broken.
func _refresh_research() -> void:
	var church := _building as Church
	var game := get_tree().get_first_node_in_group("game")
	_research_row.visible = church != null and church.is_complete and game != null
	if not _research_row.visible:
		return
	var tiers: PackedInt32Array = game.my_tiers()
	var busy := church.researching != Research.NONE or not church.is_working()
	var key := "%s %s" % [tiers, busy]
	if key == _research_key:
		return
	_research_key = key
	for child in _research_row.get_children():
		child.queue_free()
	for topic in Research.TOPICS.size():
		if not Research.is_next(topic, tiers):
			continue
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 13)
		button.text = "Research %s: %s, %.0f s" % [Research.name_of(topic),
				Prices.text(Research.cost(topic)), Research.time(topic) * DebugSettings.timer_scale]
		button.disabled = busy
		button.pressed.connect(func() -> void: game.request_research.rpc_id(1, church.name, topic))
		_research_row.add_child(button)


## The barracks' loadout lists: only for our own barracks.
func _refresh_loadout() -> void:
	var barracks := _building as Barracks
	_loadout_row.visible = barracks != null
	if barracks == null:
		return
	for slot in _loadout_boxes.size():
		var box := _loadout_boxes[slot]
		if not box.get_popup().visible and box.selected != barracks.gear_loadout[slot]:
			box.select(barracks.gear_loadout[slot])


func _on_loadout_selected() -> void:
	var barracks := _building as Barracks
	var game := get_tree().get_first_node_in_group("game")
	if barracks == null or game == null:
		return
	var values := [_loadout_boxes[0].selected, _loadout_boxes[1].selected, _loadout_boxes[2].selected]
	# A two-handed weapon drops the shield (and a shield, a two-handed weapon).
	if not Equipment.is_valid(values[0], values[1], values[2]):
		if values[2] != barracks.gear_loadout[2]:  # The shield was picked last.
			values[0] = Equipment.Weapon.NONE
		else:
			values[2] = Equipment.Shield.NONE
	game.request_loadout.rpc_id(1, barracks.name, values[0], values[1], values[2])


## The storage's "Buy cart" button: only for our own finished storage,
## greyed out when broken or full of carts.
func _refresh_cart_button() -> void:
	var storage := _building as Storage
	_cart_button.visible = storage != null and storage.is_complete \
			and storage.owner_peer == multiplayer.get_unique_id()
	if _cart_button.visible:
		_cart_button.disabled = not storage.can_buy_cart()


func _on_buy_cart() -> void:
	var storage := _building as Storage
	var game := get_tree().get_first_node_in_group("game")
	if storage == null or game == null:
		return
	game.request_buy_cart.rpc_id(1, storage.name)


func _on_order_selected(index: int) -> void:
	var forge := _building as Forge
	var game := get_tree().get_first_node_in_group("game")
	if forge == null or game == null:
		return
	game.request_forge_order.rpc_id(1, forge.name, _order_box.get_item_id(index) - 1)


func _draw_emblem() -> void:
	if _building == null:
		return
	var emblem := Sprites.emblem_of(title.text)
	if emblem != "":
		Sprites.draw_fitted(title, emblem, Rect2(Vector2.ZERO, Vector2(24, 24)))


## The building's name, without the amounts its label adds.
static func title_of(building: Building) -> String:
	return building.label().split("\n")[0]


## Everything the panel says about `building`, one fact per line.
static func describe(building: Building) -> String:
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
		if building is Barracks and (building as Barracks).has_loadout():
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
		lines.append("Pick what to research below")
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
