extends CanvasLayer
## Top bar with this player's spendable resources (what is in storage), and
## the unit panel at the bottom left (selected units, and the build menu
## while one of our workers is selected).

signal build_requested(type_id: int)

@onready var stock_label: Label = %Stock
@onready var bar: PanelContainer = $Bar
@onready var unit_panel: PanelContainer = $UnitPanel
## Orders for selected carts, above the unit panel (built in code).
var cart_panel: CartPanel


## The icon row shown in the bar: [icon, amount] per resource, then the
## population. stock_label keeps the same numbers as plain text (hidden).
var _amounts: Array[Label] = []
var _pop_label: Label


func _ready() -> void:
	bar.add_theme_stylebox_override("panel", UiStyle.panel_style())
	stock_label.add_theme_color_override("font_color", UiStyle.TEXT_COLOUR)
	unit_panel.build_requested.connect(build_requested.emit)
	cart_panel = CartPanel.new()
	cart_panel.below = unit_panel
	cart_panel.units_root = unit_panel.units_root
	add_child(cart_panel)
	stock_label.hide()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)
	for type in ResourceNode.TYPE_NAMES.size():
		row.add_child(_icon(Sprites.resource_icon(type), ResourceNode.TYPE_NAMES[type]))
		var amount := UiStyle.label("0", 15)
		amount.custom_minimum_size = Vector2(52, 0)
		_amounts.append(amount)
		row.add_child(amount)
	row.add_child(_icon("icons/population", "Workers and troops"))
	_pop_label = UiStyle.label("", 15)
	row.add_child(_pop_label)


static func _icon(path: String, tooltip: String) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = Sprites.texture(path)
	icon.custom_minimum_size = Vector2(24, 24)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.tooltip_text = tooltip
	return icon


## The node holding every unit, so the unit panel can read the selection.
func set_units_root(units: Node) -> void:
	unit_panel.units_root = units
	if cart_panel:
		cart_panel.units_root = units


## Called by the game whenever the selection changes.
func set_build_menu_visible(show_menu: bool) -> void:
	unit_panel.set_build_menu_visible(show_menu)


var _pop_text := ""
var _stock_text := "Storage:   Wood 0   Stone 0   Food 0   Metal 0"


func show_pop(workers: int, worker_cap: int, troops: int, troop_cap: int) -> void:
	_pop_text = "Workers %d/%d   Troops %d/%d" % [workers, worker_cap, troops, troop_cap]
	if _pop_label:
		_pop_label.text = _pop_text
	stock_label.text = _stock_text + "      " + _pop_text


func show_stock(stock: PackedInt32Array) -> void:
	var parts: PackedStringArray = []
	for type in ResourceNode.TYPE_NAMES.size():
		parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stock[type] if type < stock.size() else 0])
	_stock_text = "Storage:   " + "   ".join(parts)
	for type in _amounts.size():
		_amounts[type].text = str(stock[type] if type < stock.size() else 0)
	stock_label.text = _stock_text + ("      " + _pop_text if _pop_text else "")
