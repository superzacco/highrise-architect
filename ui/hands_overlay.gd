class_name HandsOverlay
extends Control
## What the hands show on screen: a label over each held box, the box aimed at, and a ring around
## the crosshair while a display is being filled or cleared.

const RING_RADIUS := 24.0
const RING_WIDTH := 5.0
## Height of the hint line, which the labels stay above.
const BOTTOM := 56.0

var _panels: Array[PanelContainer] = []
var _labels: Array[Label] = []
var _aimed: Label
var _fraction := -1.0
var _ring_color := Color.WHITE


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i: int in 2:
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var label := UiStyle.label("", 16)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		panel.add_child(label)
		panel.hide()
		add_child(panel)
		_panels.append(panel)
		_labels.append(label)
	_aimed = UiStyle.label("", 18)
	_aimed.add_theme_constant_override(&"outline_size", 6)
	_aimed.add_theme_color_override(&"font_outline_color", Color.BLACK)
	add_child(_aimed)


## The label of a hand, its bottom middle at this screen point. Empty text hides it.
func set_held(hand: int, text: String, at: Vector2) -> void:
	var panel := _panels[hand]
	panel.visible = text != ""
	if not panel.visible:
		return
	if _labels[hand].text != text:
		_labels[hand].text = text
		panel.reset_size()
	panel.position = (at - Vector2(panel.size.x * 0.5, panel.size.y)).clamp(Vector2(4, 4),
			size - panel.size - Vector2(4, BOTTOM))


func held_text(hand: int) -> String:
	return _labels[hand].text if _panels[hand].visible else ""


## Names the box at the crosshair.
func set_aimed(text: String) -> void:
	_aimed.text = text
	_aimed.position = (size * 0.5 + Vector2(26, 10)).round()


func aimed_text() -> String:
	return _aimed.text


## 0 to 1 around the crosshair; less than 0 hides the ring.
func set_ring(fraction: float, color: Color) -> void:
	if is_equal_approx(fraction, _fraction) and color == _ring_color:
		return
	_fraction = fraction
	_ring_color = color
	queue_redraw()


func ring() -> float:
	return _fraction


func _draw() -> void:
	if _fraction < 0.0:
		return
	var middle := size * 0.5
	draw_arc(middle, RING_RADIUS, 0.0, TAU, 48, Color(0.0, 0.0, 0.0, 0.55), RING_WIDTH + 3.0, true)
	draw_arc(middle, RING_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * minf(_fraction, 1.0), 48,
			_ring_color, RING_WIDTH, true)
