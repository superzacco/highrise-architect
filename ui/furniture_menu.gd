class_name FurnitureMenu
extends PanelContainer
## Large cards for everything that can be placed. One click picks.

signal picked(def_id: StringName)
signal dismissed

const COLUMNS := 6
const CARD := Vector2(180, 104)

var _money: Money
var _prices: Dictionary[StringName, Label] = {}
var _costs: Dictionary[StringName, int] = {}


func setup(defs: Array[ObjectDef], money: Money) -> void:
	_money = money
	var sorted := defs.duplicate()
	sorted.sort_custom(func(a: ObjectDef, b: ObjectDef) -> bool:
		if a.category != b.category:
			return a.category > b.category
		return a.price < b.price)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override(&"h_separation", 6)
	grid.add_theme_constant_override(&"v_separation", 6)
	add_child(grid)
	for def: ObjectDef in sorted:
		grid.add_child(_card(def))
	_money.changed.connect(func(_balance: int) -> void: _refresh_prices())
	_refresh_prices()
	hide()


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"secondary"):
		dismissed.emit()
		accept_event()


func _card(def: ObjectDef) -> Button:
	var card := UiStyle.button("", CARD)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.pressed.connect(func() -> void: picked.emit(def.id))

	var stripe := ColorRect.new()
	stripe.color = def.color
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stripe.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	stripe.offset_right = 6.0
	card.add_child(stripe)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 1)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 12.0
	column.offset_right = -4.0
	column.offset_top = 4.0
	card.add_child(column)
	var title := UiStyle.label(def.display_name, 17)
	title.clip_text = true
	column.add_child(title)
	var price := UiStyle.label(BuildPlan.money_text(def.price), 17, UiStyle.ACCENT)
	column.add_child(price)
	var description := UiStyle.label(def.description, 16, UiStyle.DIM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_constant_override(&"line_spacing", -2)
	column.add_child(description)
	_prices[def.id] = price
	_costs[def.id] = def.price
	return card


func _refresh_prices() -> void:
	for id: StringName in _prices:
		var color := UiStyle.ACCENT if _money.can_pay(_costs[id]) else UiStyle.BAD
		_prices[id].add_theme_color_override(&"font_color", color)
