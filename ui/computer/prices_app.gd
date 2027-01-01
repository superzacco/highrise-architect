class_name PricesApp
extends ProductApp
## What customers pay: the store-wide markup, and a price of its own for any product.

const SHIFT_STEPS := 5
## One step of a price, by how dear it is: below the first number of a pair, the second, in cents.
const STEPS: Array[Vector2i] = [Vector2i(500, 5), Vector2i(2000, 25), Vector2i(10000, 100)]
const DEAR_STEP := 500
## A held + or - waits this long, then repeats, ever faster.
const REPEAT_DELAY := 0.35
const REPEAT_SLOWEST := 0.14
const REPEAT_FASTEST := 0.04
const REPEAT_QUICKEN := 0.88
## Widths of name, cost, suggested, minus, price, plus, profit and the way back.
const WIDTHS: Array[float] = [262, 72, 100, 44, 100, 44, 76, 116]

var changed_only := false

var _slider: HSlider
var _readout: Label
var _changed_button: Button
var _shift := false
## The + or - being held, and what it does.
var _holding: Button
var _holding_id: StringName
var _holding_way := 0
var _wait := 0.0
var _interval := 0.0
var _repeated := false


func markup_slider() -> HSlider:
	return _slider


func readout_text() -> String:
	return _readout.text


func price_button(id: StringName) -> Button:
	return _entries[id].get_node(^"Price")


func plus_button(id: StringName) -> Button:
	return _entries[id].get_node(^"Plus")


func minus_button(id: StringName) -> Button:
	return _entries[id].get_node(^"Minus")


func store_button(id: StringName) -> Button:
	return _entries[id].get_node(^"Store")


func changed_button() -> Button:
	return _changed_button


static func step_at(cents: int) -> int:
	for step: Vector2i in STEPS:
		if cents < step.x:
			return step.y
	return DEAR_STEP


static func price_up(cents: int) -> int:
	return cents + step_at(cents)


## Undoes price_up(). A price that no step up leads to goes to the round price below it.
static func price_down(cents: int) -> int:
	for step: int in [5, 25, 100, DEAR_STEP]:
		if cents > step and step_at(cents - step) == step:
			return cents - step
	var size := step_at(cents)
	return maxi((cents - 1) / size * size, StockTuning.PRICE_STEP)


func refresh() -> void:
	super.refresh()
	_slider.set_value_no_signal(_world.prices.markup)
	var percent := roundi((_world.prices.markup - 1.0) * 100.0)
	_readout.text = ("+%d%%" % percent) if percent > 0 else "%d%%" % percent


func _price_of(product: ProductDef) -> int:
	return _world.prices.price_of(product.id)


func _wanted() -> Array[StringName]:
	var result := super._wanted()
	if changed_only:
		result = result.filter(func(id: StringName) -> bool: return _world.prices.has_override(id))
	return result


func arrange() -> void:
	super.arrange()
	_changed_button.set_pressed_no_signal(changed_only)


func _add_above(into: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)
	into.add_child(row)
	row.add_child(UiStyle.label("Store-wide markup", 20))
	_slider = UiStyle.slider(StockTuning.MARKUP_MIN, StockTuning.MARKUP_MAX, 0.05, Vector2(360, 44))
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.value = _world.prices.markup
	_slider.value_changed.connect(func(value: float) -> void:
		_world.prices.set_markup(value)
		refresh())
	row.add_child(_slider)
	_readout = UiStyle.label("", 30, UiStyle.ACCENT)
	_readout.custom_minimum_size = Vector2(100, 0)
	row.add_child(_readout)
	var suggested := UiStyle.button("Suggested", Vector2(130, 44))
	suggested.pressed.connect(func() -> void: _slider.value = 1.0)
	row.add_child(suggested)


func _add_filters(into: HBoxContainer) -> void:
	_changed_button = UiStyle.button("Own price", Vector2(120, 40))
	_changed_button.toggle_mode = true
	_changed_button.pressed.connect(func() -> void:
		changed_only = not changed_only
		_changed_view())
	into.add_child(_changed_button)


## Close enough together that ten whole rows fit.
func _make_list() -> Container:
	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 2)
	return list


## Takes the few pixels that would show the top of an eleventh row.
func _add_below(into: VBoxContainer) -> void:
	into.add_child(Control.new())


func _add_column_titles(into: VBoxContainer) -> void:
	var row := _row()
	into.add_child(row)
	var titles: PackedStringArray = ["Product", "Cost", "Suggested", "", "Your price", "", "Profit",
			"Shift: %d steps" % SHIFT_STEPS]
	for i: int in titles.size():
		var label := UiStyle.label(titles[i], 15, UiStyle.DIM)
		label.custom_minimum_size = Vector2(WIDTHS[i], 0)
		label.horizontal_alignment = (HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_CENTER)
		row.add_child(label)


func _make_entry(product: ProductDef) -> Control:
	var row := _row()
	var names := Control.new()
	names.custom_minimum_size = Vector2(WIDTHS[0], 46)
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(names)
	_text(names, Vector2(0, 0), Vector2(WIDTHS[0], 24), 17).text = product.display_name
	_text(names, Vector2(0, 23), Vector2(WIDTHS[0], 22), 14, UiStyle.DIM).text = furniture_name(product.display)
	_cell(row, &"Cost", WIDTHS[1]).text = BuildPlan.money_text(product.cost)
	_cell(row, &"Suggested", WIDTHS[2]).text = BuildPlan.money_text(product.price)
	_step_button(row, product.id, &"Minus", "-", WIDTHS[3], -1)
	var price := UiStyle.button("", Vector2(WIDTHS[4], 42))
	price.name = &"Price"
	price.mouse_filter = Control.MOUSE_FILTER_PASS
	price.add_theme_font_size_override(&"font_size", 19)
	price.pressed.connect(func() -> void:
		# Keeps the price it has now, whatever the markup does.
		_world.prices.set_override(product.id, _world.prices.price_of(product.id))
		refresh())
	row.add_child(price)
	_step_button(row, product.id, &"Plus", "+", WIDTHS[5], 1)
	_cell(row, &"Profit", WIDTHS[6])
	var store := UiStyle.button("Store price", Vector2(WIDTHS[7], 42))
	store.name = &"Store"
	store.mouse_filter = Control.MOUSE_FILTER_PASS
	store.add_theme_font_size_override(&"font_size", 16)
	store.pressed.connect(func() -> void:
		_world.prices.clear_override(product.id)
		refresh())
	row.add_child(store)
	return row


func _update_entry(product: ProductDef, made: Control) -> void:
	var price := _world.prices.price_of(product.id)
	var own: bool = _world.prices.has_override(product.id)
	var button := made.get_node(^"Price") as Button
	button.text = BuildPlan.money_text(price)
	button.add_theme_color_override(&"font_color", UiStyle.ACCENT if own else UiStyle.TEXT)
	var profit := made.get_node(^"Profit") as Label
	profit.text = BuildPlan.money_text(price - product.cost)
	profit.add_theme_color_override(&"font_color", UiStyle.GOOD if price > product.cost else UiStyle.BAD)
	# Keeps its place when unused, so no row changes width.
	var store := made.get_node(^"Store") as Button
	store.modulate.a = 1.0 if own else 0.0
	store.disabled = not own
	(made.get_node(^"Minus") as Button).disabled = price <= StockTuning.PRICE_STEP


func _step_button(row: HBoxContainer, id: StringName, node_name: StringName, text: String, width: float,
		way: int) -> void:
	var button := UiStyle.button(text, Vector2(width, 42))
	button.name = node_name
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.add_theme_font_size_override(&"font_size", 26)
	button.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click != null and click.pressed:
			_shift = click.shift_pressed)
	button.button_down.connect(func() -> void:
		_holding = button
		_holding_id = id
		_holding_way = way
		_wait = REPEAT_DELAY
		_interval = REPEAT_SLOWEST
		_repeated = false)
	button.button_up.connect(func() -> void: _holding = null)
	# A click steps when let go, like any button; a hold has already done its steps.
	button.pressed.connect(func() -> void:
		if not _repeated:
			_step(id, way))
	row.add_child(button)


func _step(id: StringName, way: int) -> void:
	var price := _world.prices.price_of(id)
	for i: int in SHIFT_STEPS if _shift else 1:
		price = price_up(price) if way > 0 else price_down(price)
	_world.prices.set_override(id, price)
	refresh()


func _process(delta: float) -> void:
	if _holding == null or not _holding.button_pressed and not _holding.is_pressed():
		_holding = null
		return
	if _holding.disabled or not _holding.is_visible_in_tree():
		_holding = null
		return
	# Off the button, the hold waits.
	if not _holding.is_hovered():
		return
	_wait -= delta
	while _wait <= 0.0:
		_wait += _interval
		_interval = maxf(_interval * REPEAT_QUICKEN, REPEAT_FASTEST)
		_repeated = true
		_step(_holding_id, _holding_way)


static func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override(&"separation", 6)
	return row


static func _cell(row: HBoxContainer, node_name: StringName, width: float) -> Label:
	var label := UiStyle.label("", 17)
	label.name = node_name
	label.custom_minimum_size = Vector2(width, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_FILL
	row.add_child(label)
	return label
