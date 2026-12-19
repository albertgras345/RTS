class_name UiStyle
## Shared look for the in-match HUD: plain dark blocks with a thin border and
## light text. Crude on purpose until the real art is made.

const PANEL_COLOUR := Color("2b2118e6")
const PANEL_BORDER := Color("6b5232")
const BUTTON_COLOUR := Color("4a3a28")
const BUTTON_HOVER := Color("5e4a33")
const BUTTON_PRESSED := Color("3a2d1f")
## The current choice on the command card, and an empty slot there.
const BUTTON_ACTIVE := Color("8a6a2e")
const SLOT_EMPTY := Color("231b13")
const TEXT_COLOUR := Color("f0e6d2")


static func panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOUR
	style.border_color = PANEL_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	return style


## A flat block with a border: buttons, the portrait box, equipment slots.
static func block_style(colour: Color = BUTTON_COLOUR) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.border_color = PANEL_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(6)
	return style


static func label(text: String, font_size := 13, alpha := 1.0) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", Color(TEXT_COLOUR, alpha))
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result
