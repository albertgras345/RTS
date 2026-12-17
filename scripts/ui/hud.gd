extends CanvasLayer
## Top bar with this player's resources.

@onready var stock_label: Label = %Stock


func show_stock(stock: PackedInt32Array) -> void:
	var parts: PackedStringArray = []
	for type in ResourceNode.TYPE_NAMES.size():
		parts.append("%s %d" % [ResourceNode.TYPE_NAMES[type], stock[type] if type < stock.size() else 0])
	stock_label.text = "   ".join(parts)
