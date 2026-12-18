class_name BuildingPanel
extends CanvasLayer
## Info panel for the building this player has selected: hp, what it
## stores, its production timers and slots. Local only: it reads the
## building's replicated properties every frame and never changes them.

## Same plain block as the HUD panels.
const PANEL_COLOUR := Color("2b2118e6")
const PANEL_BORDER := Color("6b5232")
const TEXT_COLOUR := Color("f0e6d2")

@onready var panel: PanelContainer = $Panel
@onready var title: Label = %Title
@onready var body: Label = %Body

var _building: Building = null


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
	panel.show()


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
	elif building is Producer:
		lines.append_array(slot_lines(building as Producer))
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
			text = "waiting for repair" if not producer.is_working() else "waiting: population cap"
		elif value == Producer.SLOT_IDLE or not producer.is_complete:
			text = "starts when finished"
		else:
			text = "next in %.1f s" % value
		lines.append("  Slot %d: %s" % [slot + 1, text])
	return lines


static func breed_text(stable: Stable) -> String:
	if not stable.is_complete:
		return "starts when finished"
	if not stable.is_working():
		return "stopped until repaired"
	if stable.riderless >= Stable.MAX_HORSES:
		return "stable full"
	return "in %.1f s" % stable.breed_left
