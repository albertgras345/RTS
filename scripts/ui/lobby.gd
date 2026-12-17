extends CanvasLayer
## Host / Join screen.

signal host_requested
signal ai_requested
signal join_requested(address: String)

@onready var address_edit: LineEdit = %Address
@onready var status_label: Label = %Status


func _ready() -> void:
	%HostButton.pressed.connect(func() -> void: host_requested.emit())
	%AIButton.pressed.connect(func() -> void: ai_requested.emit())
	%JoinButton.pressed.connect(
		func() -> void: join_requested.emit(address_edit.text.strip_edges())
	)


func set_status(text: String) -> void:
	status_label.text = text
