class_name CartPanel
extends PanelContainer
## Orders for the selected carts, shown above the unit panel while only our
## carts are selected: which jobs they do, which goods they haul, and their
## route (Ctrl+right-click own camps or forges to add or remove them).
##
## Local only: it reads the carts' replicated orders and sends requests.

## The node that holds every unit (Game/Units). Set by the HUD.
var units_root: Node = null
## The unit panel this one sits on top of. Set by the HUD.
var below: Control = null

var _job_box: OptionButton
var _goods_box: OptionButton
var _route_label: Label
var _clear_button: Button
var _carts: Array[Cart] = []


func _ready() -> void:
	name = "CartPanel"
	add_theme_stylebox_override("panel", UiStyle.panel_style())
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	column.add_child(UiStyle.label("Cart orders", 15))
	_job_box = _option_row(column, "Jobs:", Cart.JOB_NAMES)
	_job_box.item_selected.connect(_on_orders_changed.unbind(1))
	var goods: Array[String] = ["All goods"]
	goods.append_array(ResourceNode.TYPE_NAMES)
	_goods_box = _option_row(column, "Goods:", goods)
	_goods_box.item_selected.connect(_on_orders_changed.unbind(1))
	var route_row := HBoxContainer.new()
	column.add_child(route_row)
	_route_label = UiStyle.label("", 13)
	_route_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	route_row.add_child(_route_label)
	_clear_button = Button.new()
	_clear_button.text = "Clear"
	_clear_button.focus_mode = Control.FOCUS_NONE
	_clear_button.add_theme_font_size_override("font_size", 13)
	_clear_button.pressed.connect(_on_clear_route)
	route_row.add_child(_clear_button)
	column.add_child(UiStyle.label("Ctrl+right-click own camps or forges\nto add them to the route (or remove).", 12, 0.7))
	hide()


func _option_row(parent: Control, caption: String, items: Array[String]) -> OptionButton:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := UiStyle.label(caption, 13)
	label.custom_minimum_size.x = 52.0
	row.add_child(label)
	var box := OptionButton.new()
	box.focus_mode = Control.FOCUS_NONE
	box.add_theme_font_size_override("font_size", 13)
	for index in items.size():
		box.add_item(items[index], index)
	row.add_child(box)
	return box


func _process(_delta: float) -> void:
	refresh()


## Shows the panel while every selected unit of ours is a cart.
func refresh() -> void:
	_carts = selected_carts(units_root)
	visible = not _carts.is_empty()
	if not visible:
		return
	var first := _carts[0]
	if not _job_box.get_popup().visible and _job_box.selected != first.job:
		_job_box.select(first.job)
	var goods_index := first.goods + 1  # ALL_GOODS (-1) is the first entry.
	if not _goods_box.get_popup().visible and _goods_box.selected != goods_index:
		_goods_box.select(goods_index)
	_route_label.text = route_text(_carts)
	_clear_button.disabled = first.route.is_empty()
	# Sit right above the unit panel, at its left edge.
	size = get_combined_minimum_size()
	if is_instance_valid(below) and below.visible:
		position = Vector2(below.position.x, below.position.y - size.y - 6.0)
	else:
		position = Vector2(10.0, get_viewport_rect().size.y - size.y - 10.0)


## Our selected carts, or none if anything else of ours is selected too.
static func selected_carts(units: Node) -> Array[Cart]:
	var carts: Array[Cart] = []
	if not is_instance_valid(units):
		return carts
	for node in units.get_children():
		var unit := node as Unit
		if unit == null or not unit.selected or not unit.is_mine() or unit.is_queued_for_deletion():
			continue
		if not unit is Cart:
			return [] as Array[Cart]
		carts.append(unit as Cart)
	return carts


## "Route: all our camps and forges" or "Route: 2 buildings".
static func route_text(carts: Array[Cart]) -> String:
	if carts.is_empty() or carts[0].route.is_empty():
		return "Route: all our camps and forges"
	var stops := carts[0].route.size()
	return "Route: %d building%s" % [stops, "" if stops == 1 else "s"]


func _names() -> PackedStringArray:
	var names := PackedStringArray()
	for cart in _carts:
		names.append(cart.name)
	return names


func _on_orders_changed() -> void:
	var game := get_tree().get_first_node_in_group("game")
	if game == null or _carts.is_empty():
		return
	game.request_cart_orders.rpc_id(1, _names(), _job_box.selected, _goods_box.selected - 1)


func _on_clear_route() -> void:
	var game := get_tree().get_first_node_in_group("game")
	if game == null or _carts.is_empty():
		return
	game.request_cart_route.rpc_id(1, _names(), "")
