class_name TillOverlay
extends CanvasLayer
## What the till puts on screen: how many are waiting, the item or the reason at the crosshair, and
## the money for giving change. A layer of its own, so the waiting line also shows over the computer.

## Below the money panel.
const WAITING_AT := Vector2(12, 92)

var _root: Control
var _waiting: PanelContainer
var _waiting_label: Label
var _aimed: Label
var _tip: Label
var _cash: CashPanel
var _on_screen := false
var _serving := false


## The bills and coins with their keys.
class CashPanel:
	extends Control
	const CELL := Vector2(74, 62)
	const GAP := 8.0
	const PAD := 14.0
	const HEIGHT := 224.0

	var values: Array[int] = []
	var given := 0
	var change := 0
	var total := 0
	var counts: Array[int] = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _width() -> float:
		return values.size() * (CELL.x + GAP) - GAP + PAD * 2.0

	func handed() -> int:
		var sum := 0
		for i: int in values.size():
			sum += values[i] * counts[i]
		return sum

	func _draw() -> void:
		var font := get_theme_default_font()
		var width := _width()
		draw_style_box(UiStyle.box(UiStyle.PANEL, 8), Rect2(0.0, 0.0, width, HEIGHT))
		_line(font, "Change  %s" % BuildPlan.money_text(change), 36.0, 34, UiStyle.ACCENT)
		_line(font, "They gave %s for %s" % [BuildPlan.money_text(given), BuildPlan.money_text(total)],
				60.0, 16, UiStyle.DIM)
		var sum := handed()
		var color := UiStyle.BAD if sum > change else UiStyle.TEXT
		var text := "Counted %s" % BuildPlan.money_text(sum)
		if sum > change:
			text += "  -  %s too much" % BuildPlan.money_text(sum - change)
		_line(font, text, 86.0, 22, color)
		for i: int in values.size():
			var at := Vector2(PAD + i * (CELL.x + GAP), 98.0)
			var value := values[i]
			var label := "$%d" % (value / 100) if value >= 100 else "%dc" % value
			if value >= 500:
				draw_rect(Rect2(at + Vector2(0, 8), Vector2(CELL.x, CELL.y - 16)), Color(0.36, 0.62, 0.4))
				draw_rect(Rect2(at + Vector2(5, 13), Vector2(CELL.x - 10, CELL.y - 26)), Color(0.75, 0.88, 0.72))
			else:
				var metal := Color(0.93, 0.78, 0.36) if value >= 100 else Color(0.78, 0.8, 0.82)
				draw_circle(at + CELL * 0.5, 30.0 if value >= 100 else 24.0 + value * 0.2, metal)
			draw_string(font, at + Vector2(0, CELL.y * 0.5 + 7), label, HORIZONTAL_ALIGNMENT_CENTER, CELL.x, 20,
					Color(0.06, 0.08, 0.06))
			# The key, drawn as a key.
			var key := Rect2(at + Vector2(CELL.x * 0.5 - 15, CELL.y + 6), Vector2(30, 30))
			draw_style_box(UiStyle.box(Color(0.92, 0.92, 0.9), 0), key)
			draw_string(font, key.position + Vector2(0, 22), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 30, 20,
					Color.BLACK)
			if counts[i] > 0:
				var badge := Rect2(at + Vector2(CELL.x - 30, -4), Vector2(34, 22))
				draw_style_box(UiStyle.box(UiStyle.ACCENT, 0), badge)
				draw_string(font, badge.position + Vector2(0, 17), "x%d" % counts[i], HORIZONTAL_ALIGNMENT_CENTER,
						34, 16, Color.BLACK)
		_line(font, "Backspace or right click takes one back", HEIGHT - 12.0, 15, UiStyle.DIM)

	func _line(font: Font, text: String, y: float, size_px: int, color: Color) -> void:
		draw_string(font, Vector2(0.0, y), text, HORIZONTAL_ALIGNMENT_CENTER, _width(), size_px, color)


func _init() -> void:
	_root = Control.new()
	_root.theme = UiStyle.theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_waiting = PanelContainer.new()
	_waiting.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_waiting.position = WAITING_AT
	_waiting_label = UiStyle.label("", 20, UiStyle.ACCENT)
	_waiting.add_child(_waiting_label)
	_waiting.hide()
	_root.add_child(_waiting)

	_aimed = _outlined(18, UiStyle.TEXT)
	_tip = _outlined(18, UiStyle.BAD)
	_cash = CashPanel.new()
	_cash.hide()
	_root.add_child(_cash)


## While the computer is in use the desktop covers the corner, so the line moves into its top bar,
## past the title.
func set_screen_mode(on: bool) -> void:
	_on_screen = on
	_place_waiting()


## Every frame, as the window can change size at any time.
func _place_waiting() -> void:
	if not _on_screen:
		_waiting.position = WAITING_AT
		return
	var view := _root.size
	var desk := Vector2(ComputerDesktop.SIZE)
	var drawn := minf(view.x / desk.x, view.y / desk.y) * ComputerScreens.FILL
	var middle := Vector2(desk.x * 0.26, ComputerDesktop.TOP * 0.5) * drawn
	_waiting.position = ((view - desk * drawn) * 0.5 + middle
			- Vector2(0.0, _waiting.get_combined_minimum_size().y * 0.5)).round()


## 0 hides the line. While serving it is small, and counts those behind the one being served.
func set_waiting(count: int, serving: bool = false) -> void:
	_waiting.visible = count > 0
	var text := ("%d more waiting" if serving else "Till: %d waiting") % count
	if _waiting.visible and (_waiting_label.text != text or serving != _serving):
		_serving = serving
		_waiting_label.text = text
		_waiting_label.add_theme_font_size_override(&"font_size", 15 if serving else 20)
		_waiting_label.add_theme_color_override(&"font_color", UiStyle.DIM if serving else UiStyle.ACCENT)
		_waiting.reset_size()
	_place_waiting()


func waiting_text() -> String:
	return _waiting_label.text if _waiting.visible else ""


## Names what is at the crosshair, and says why it can't be done. "" for nothing.
func set_crosshair(aimed: String, tip: String) -> void:
	_aimed.text = aimed
	_aimed.position = (_root.size * 0.5 + Vector2(26, 10)).round()
	_tip.text = tip
	_tip.position = (_root.size * 0.5 + Vector2(-_tip.get_minimum_size().x * 0.5, 44.0)).round()


func aimed_text() -> String:
	return _aimed.text


func tip_text() -> String:
	return _tip.text


func show_cash(values: Array[int], counts: Array[int], given: int, total: int, change: int) -> void:
	_cash.values = values
	_cash.counts = counts
	_cash.given = given
	_cash.total = total
	_cash.change = change
	_cash.size = Vector2(_cash._width(), CashPanel.HEIGHT)
	_cash.position = Vector2((_root.size.x - _cash.size.x) * 0.5,
			minf(_root.size.y * 0.5 + 40.0, _root.size.y - CashPanel.HEIGHT - 56.0)).round()
	_cash.show()
	_cash.queue_redraw()


func hide_cash() -> void:
	_cash.hide()


func cash_shown() -> bool:
	return _cash.visible


func _outlined(size_px: int, color: Color) -> Label:
	var label := UiStyle.label("", size_px, color)
	label.add_theme_constant_override(&"outline_size", 6)
	label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_root.add_child(label)
	return label
