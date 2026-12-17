extends CanvasLayer
## Host / Join screen.

signal host_requested
signal ai_requested
signal join_requested(address: String)
signal back_requested

@onready var address_edit: LineEdit = %Address
@onready var status_label: Label = %Status


func _ready() -> void:
	%HostButton.pressed.connect(func() -> void: host_requested.emit())
	%AIButton.pressed.connect(func() -> void: ai_requested.emit())
	%JoinButton.pressed.connect(
		func() -> void: join_requested.emit(address_edit.text.strip_edges())
	)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func() -> void: back_requested.emit())
	%Status.get_parent().add_child(back)


func set_status(text: String) -> void:
	status_label.text = text
