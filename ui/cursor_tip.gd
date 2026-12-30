class_name CursorTip
extends PanelContainer
## The price of what is about to happen, or why it can't, right where the player is looking.

const OFFSET := Vector2(22, 22)
## Height of the tool bar and hint line, which the tip stays out of.
const BOTTOM_BAR := 110.0


var _label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = UiStyle.label("", 18)
	add_child(_label)
	hide()


func show_tip(text: String, color: Color, anchor: Vector2, centered: bool) -> void:
	visible = text != ""
	if not visible:
		return
	if _label.text != text:
		_label.text = text
		reset_size()
	_label.add_theme_color_override(&"font_color", color)
	var at := anchor + (Vector2(-size.x * 0.5, 44.0) if centered else OFFSET)
	var room := get_viewport_rect().size - size - Vector2(4, 4)
	if at.y > room.y - BOTTOM_BAR:
		at.y = anchor.y - size.y - 14.0
	position = at.clamp(Vector2(4, 4), room)
