class_name UiStyle
extends RefCounted
## One flat, high-contrast look for every menu.

const PANEL := Color(0.09, 0.11, 0.14, 0.88)
const BUTTON := Color(0.18, 0.21, 0.27, 0.96)
const BUTTON_HOVER := Color(0.27, 0.32, 0.4)
const ACCENT := Color(1.0, 0.78, 0.2)
const TEXT := Color(0.95, 0.95, 0.93)
const DIM := Color(0.7, 0.73, 0.77)
const GOOD := Color(0.45, 1.0, 0.55)
const BAD := Color(1.0, 0.45, 0.4)
const FONT_SIZE := 17


static func theme() -> Theme:
	var result := Theme.new()
	result.default_font_size = FONT_SIZE
	result.set_stylebox(&"panel", &"PanelContainer", box(PANEL, 8))
	result.set_stylebox(&"normal", &"Button", box(BUTTON, 6))
	result.set_stylebox(&"hover", &"Button", box(BUTTON_HOVER, 6))
	result.set_stylebox(&"pressed", &"Button", box(ACCENT, 6))
	result.set_stylebox(&"hover_pressed", &"Button", box(ACCENT.lightened(0.2), 6))
	result.set_stylebox(&"focus", &"Button", StyleBoxEmpty.new())
	result.set_color(&"font_color", &"Button", TEXT)
	result.set_color(&"font_hover_color", &"Button", Color.WHITE)
	result.set_color(&"font_pressed_color", &"Button", Color.BLACK)
	result.set_color(&"font_hover_pressed_color", &"Button", Color.BLACK)
	result.set_color(&"font_color", &"Label", TEXT)
	return result


static func box(color: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(6)
	style.set_content_margin_all(margin)
	return style


static func label(text: String, size: int = FONT_SIZE, color: Color = TEXT) -> Label:
	var result := Label.new()
	result.text = text
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.add_theme_font_size_override(&"font_size", size)
	result.add_theme_color_override(&"font_color", color)
	return result


## Buttons never take keyboard focus, so Tab, Space and Esc always reach the game.
static func button(text: String, minimum: Vector2) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = minimum
	result.focus_mode = Control.FOCUS_NONE
	return result
