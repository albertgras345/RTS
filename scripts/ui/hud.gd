extends CanvasLayer
## Top bar with this player's spendable resources (what is in storage), and
## the unit panel at the bottom left (selected units, and the build menu
## while one of our workers is selected).

signal build_requested(type_id: int)

@onready var stock_label: Label = %Stock
@onready var bar: PanelContainer = $Bar
@onready var unit_panel: PanelContainer = $UnitPanel


func _ready() -> void:
	bar.add_theme_stylebox_override("panel", UiStyle.panel_style())
	stock_label.add_theme_color_override("font_color", UiStyle.TEXT_COLOUR)
	unit_panel.build_requested.connect(build_requested.emit)


## The node holding every unit, so the unit panel can read the selection.
func set_units_root(units: Node) -> void:
	unit_panel.units_root = units


## Called by the game whenever the selection changes.
func set_build_menu_visible(show_menu: bool) -> void:
	unit_panel.set_build_menu_visible(show_menu)


var _pop_text := ""
var _stock_text := "Storage:   Wood 0   Stone 0   Food 0   Metal 0"


func show_pop(workers: int, worker_cap: int, troops: int, troop_cap: int) -> void:
	_pop_text = "Workers %d/%d   Troops %d/%d" % [workers, worker_cap, troops, troop_cap]
	stock_label.text = _stock_text + "      " + _pop_text


func show_stock(stock: PackedInt32Array) -> void:
	var parts: PackedStringArray = []
	for type in ResourceNode.TYPE_NAMES.size():
		parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stock[type] if type < stock.size() else 0])
	_stock_text = "Storage:   " + "   ".join(parts)
	stock_label.text = _stock_text + ("      " + _pop_text if _pop_text else "")
