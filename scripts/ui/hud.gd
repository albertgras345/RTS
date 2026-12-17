extends CanvasLayer
## Top bar with this player's spendable resources (what is in storage), and
## the build menu at the bottom.

signal build_requested(type_id: int)

@onready var stock_label: Label = %Stock
@onready var build_buttons: HBoxContainer = %BuildButtons


func _ready() -> void:
	for id in BuildingTypes.LIST.size():
		var button := Button.new()
		button.text = BuildingTypes.LIST[id]["name"]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: build_requested.emit(id))
		build_buttons.add_child(button)


func show_stock(stock: PackedInt32Array) -> void:
	var parts: PackedStringArray = []
	for type in ResourceNode.TYPE_NAMES.size():
		parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stock[type] if type < stock.size() else 0])
	stock_label.text = "Storage:   " + "   ".join(parts)
