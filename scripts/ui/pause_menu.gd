extends CanvasLayer
## In-game menu, opened and closed with Esc: blurs the game behind it and
## offers Resume, Surrender (you lose and go back to the main menu) and Exit
## game. The match keeps running underneath: it is multiplayer.

signal surrender_requested

const BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float blur = 3.0;
void fragment() {
	COLOR = vec4(textureLod(screen_texture, SCREEN_UV, blur).rgb * 0.6, 1.0);
}
"""

## Set by main.gd: true while a match is on screen.
var in_match := false
## Set by main.gd: returns true while the player is placing a building (Esc
## cancels that instead).
var is_placing: Callable = func() -> bool: return false


func _ready() -> void:
	layer = 10
	visible = false
	var blur := ColorRect.new()
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = BLUR_SHADER
	material.shader = shader
	blur.material = material
	add_child(blur)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(240, 0)
	box.add_theme_constant_override("separation", 12)
	centre.add_child(box)
	var title := Label.new()
	title.text = "Menu"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	box.add_child(_button("Resume", func() -> void: hide()))
	box.add_child(_button("Surrender", func() -> void:
		hide()
		surrender_requested.emit()))
	box.add_child(_button("Exit game", func() -> void: get_tree().quit()))


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if visible:
		hide()
		get_viewport().set_input_as_handled()
	elif in_match and not is_placing.call():
		show()
		get_viewport().set_input_as_handled()


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 40)
	button.pressed.connect(action)
	return button
