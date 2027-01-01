class_name OrdersApp
extends ProductApp
## Ordering goods by the box. Left click adds a box, right click takes one away, Shift does 5.

## Four whole rows fit the list.
const CARD := Vector2(290, 117)
const SHIFT_BOXES := 5
## How long "Ordered ..." stays, in real seconds.
const ORDERED_SECONDS := 5.0
## Per product, as the sim allows.
const MOST_BOXES := StockTuning.ORDER_MAX_BOXES

## Boxes picked but not ordered yet.
var cart: Dictionary[StringName, int] = {}
## What the last press of Order bought.
var last_order: Dictionary[StringName, int] = {}

var _button_used := MOUSE_BUTTON_LEFT
var _shift := false
var _afford_button: Button
var _total: Label
var _status: Label
var _order_button: Button
var _clear_button: Button
var _low_button: Button
var _repeat_button: Button
var _just_ordered := ""
var _just_ordered_left := 0.0
var _just_ordered_arrives := 0
var _refusal := ""


func order_button() -> Button:
	return _order_button


func clear_button() -> Button:
	return _clear_button


func low_button() -> Button:
	return _low_button


func repeat_button() -> Button:
	return _repeat_button


func afford_button() -> Button:
	return _afford_button


func plus_button(id: StringName) -> Button:
	return _entries[id].get_node(^"Plus")


func minus_button(id: StringName) -> Button:
	return _entries[id].get_node(^"Minus")


func status_text() -> String:
	return _status.text


func cart_cost() -> int:
	var total := 0
	for id: StringName in cart:
		total += _world.products[id].box_cost() * cart[id]
	return total


func cart_boxes() -> int:
	var total := 0
	for id: StringName in cart:
		total += cart[id]
	return total


func add_boxes(id: StringName, count: int) -> void:
	var asked: int = cart.get(id, 0) + count
	var now := clampi(asked, 0, MOST_BOXES)
	if now == 0:
		cart.erase(id)
	else:
		cart[id] = now
	_just_ordered = ""
	_refusal = ""
	if asked > MOST_BOXES:
		_refusal = "%s: %s" % [_world.products[id].display_name,
				_world.stock.check_order(id, MOST_BOXES + 1).reason]
	_update_entry(_world.products[id], _entries[id])
	_update_footer()


func clear_cart() -> void:
	cart.clear()
	_just_ordered = ""
	_refusal = ""
	refresh()


## The boxes that shelves running low need, for everything that isn't picked yet.
func add_low() -> void:
	var wanted := _world.stock.restock_list()
	for id: StringName in wanted:
		if not cart.has(id):
			add_boxes(id, wanted[id])


func repeat_last() -> void:
	cart = last_order.duplicate()
	_just_ordered = ""
	_refusal = ""
	refresh()


## Buys the cart. No confirmation: the button shows what it costs.
func order_cart() -> void:
	var cost := cart_cost()
	var boxes := cart_boxes()
	if boxes == 0 or not _world.money.can_pay(cost):
		return
	var bought: Dictionary[StringName, int] = {}
	var refused := ""
	for id: StringName in cart:
		var result := _world.stock.order(id, cart[id])
		if result.ok:
			bought[id] = cart[id]
		else:
			refused = "%s: %s" % [_world.products[id].display_name, result.reason]
	_refusal = refused
	if bought.is_empty():
		_update_footer()
		return
	last_order = bought
	for id: StringName in bought:
		cart.erase(id)
	var waiting := _world.stock.orders()
	_just_ordered_arrives = waiting[waiting.size() - 1].arrives_tick
	_just_ordered_left = ORDERED_SECONDS
	_just_ordered = "Ordered %s for %s. Arrives %s." % [_box_count(boxes), BuildPlan.money_text(cost),
			_when(_just_ordered_arrives)]
	refresh()


func _process(delta: float) -> void:
	if _just_ordered == "":
		return
	_just_ordered_left -= delta
	if _just_ordered_left <= 0.0:
		_just_ordered = ""
		_update_footer()
		changed.emit()


func refresh() -> void:
	if _world.clock.ticks >= _just_ordered_arrives:
		_just_ordered = ""
	super.refresh()
	_update_footer()


func _make_list() -> Container:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override(&"h_separation", 6)
	grid.add_theme_constant_override(&"v_separation", 6)
	return grid


func _add_filters(into: HBoxContainer) -> void:
	_afford_button = UiStyle.button("Can afford", Vector2(120, 40))
	_afford_button.toggle_mode = true
	_afford_button.pressed.connect(func() -> void:
		filter.affordable = not filter.affordable
		_changed_view())
	into.add_child(_afford_button)


func arrange() -> void:
	super.arrange()
	_afford_button.set_pressed_no_signal(filter.affordable)


func _add_below(into: VBoxContainer) -> void:
	_status = UiStyle.label("", 18, UiStyle.DIM)
	_status.clip_text = true
	into.add_child(_status)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	into.add_child(row)
	_total = UiStyle.label("", 20)
	_total.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_total.clip_text = true
	row.add_child(_total)
	_clear_button = UiStyle.button("Clear", Vector2(80, 56))
	_clear_button.pressed.connect(clear_cart)
	row.add_child(_clear_button)
	_repeat_button = UiStyle.button("Repeat last order", Vector2(170, 56))
	_repeat_button.pressed.connect(repeat_last)
	row.add_child(_repeat_button)
	_low_button = UiStyle.button("Add everything low", Vector2(210, 56))
	_low_button.pressed.connect(add_low)
	row.add_child(_low_button)
	_order_button = UiStyle.button("Order", Vector2(160, 56))
	_order_button.add_theme_font_size_override(&"font_size", 24)
	_order_button.pressed.connect(order_cart)
	row.add_child(_order_button)


func _make_entry(product: ProductDef) -> Control:
	var card := UiStyle.button("", CARD)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
	card.gui_input.connect(_note_click)
	card.pressed.connect(func() -> void:
		var count := SHIFT_BOXES if _shift else 1
		add_boxes(product.id, -count if _button_used == MOUSE_BUTTON_RIGHT else count))

	var stripe := ColorRect.new()
	stripe.color = product.color
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stripe.position = Vector2(4, 6)
	stripe.size = Vector2(8, CARD.y - 12)
	card.add_child(stripe)

	var title := _text(card, Vector2(18, 3), Vector2(CARD.x - 24, 25), 17)
	title.text = product.display_name
	var furniture := _text(card, Vector2(18, 27), Vector2(CARD.x - 24, 21), 15, UiStyle.DIM)
	furniture.text = furniture_name(product.display)
	var have := _text(card, Vector2(18, 46), Vector2(CARD.x - 24, 21), 15, UiStyle.DIM)
	have.name = &"Have"
	var cost := _text(card, Vector2(18, 68), Vector2(124, 24), 17)
	cost.name = &"Cost"
	cost.text = "%s a box" % BuildPlan.money_text(product.box_cost())
	var units := _text(card, Vector2(18, 91), Vector2(124, 21), 15, UiStyle.DIM)
	units.text = "of %d" % product.box_units

	for spec: Array in [[&"Minus", "-", 146.0, -1], [&"Plus", "+", 240.0, 1]]:
		var button := UiStyle.button(spec[1], Vector2(44, 44))
		button.name = spec[0]
		button.add_theme_font_size_override(&"font_size", 26)
		button.position = Vector2(spec[2], 69)
		button.add_theme_stylebox_override(&"normal", UiStyle.box(UiStyle.PANEL, 2))
		button.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		button.gui_input.connect(_note_click)
		var way: int = spec[3]
		# A right click takes a box away here too.
		button.pressed.connect(func() -> void:
			var towards := -1 if _button_used == MOUSE_BUTTON_RIGHT else way
			add_boxes(product.id, towards * (SHIFT_BOXES if _shift else 1)))
		card.add_child(button)
	var amount := _text(card, Vector2(191, 75), Vector2(48, 31), 22)
	amount.name = &"Amount"
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return card


func _update_entry(product: ProductDef, made: Control) -> void:
	var picked: int = cart.get(product.id, 0)
	(made.get_node(^"Have") as Label).text = "In stock %d, on the way %d" % [_inventory.stocked.get(product.id, 0),
			_inventory.coming.get(product.id, 0)]
	(made.get_node(^"Amount") as Label).text = str(picked)
	(made.get_node(^"Minus") as Button).disabled = picked == 0
	(made.get_node(^"Cost") as Label).add_theme_color_override(&"font_color",
			UiStyle.TEXT if _world.money.can_pay(product.box_cost()) else UiStyle.BAD)
	var button := made as Button
	if picked > 0 and not button.has_theme_stylebox_override(&"normal"):
		var style := UiStyle.box(UiStyle.BUTTON_HOVER, 6)
		style.set_border_width_all(3)
		style.border_color = UiStyle.ACCENT
		button.add_theme_stylebox_override(&"normal", style)
		button.add_theme_stylebox_override(&"hover", style)
		button.add_theme_stylebox_override(&"pressed", style)
		button.add_theme_stylebox_override(&"hover_pressed", style)
	elif picked == 0 and button.has_theme_stylebox_override(&"normal"):
		for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed"]:
			button.remove_theme_stylebox_override(state)


func _update_footer() -> void:
	var cost := cart_cost()
	var boxes := cart_boxes()
	var short := cost - _world.money.balance
	_total.text = "Click to add a box"
	if boxes > 0:
		_total.text = "%s: %s" % [_box_count(boxes), BuildPlan.money_text(cost)]
	_total.add_theme_color_override(&"font_color", UiStyle.BAD if short > 0 else UiStyle.TEXT)
	_order_button.disabled = boxes == 0 or short > 0
	_clear_button.disabled = boxes == 0
	_repeat_button.disabled = last_order.is_empty()
	var low := 0
	var wanted := _world.stock.restock_list()
	for id: StringName in wanted:
		if not cart.has(id):
			low += wanted[id]
	_low_button.disabled = low == 0
	_low_button.text = "Add everything low (%d)" % low

	var waiting := _world.stock.orders()
	var coming := ""
	if not waiting.is_empty():
		var count := 0
		for order: Stock.Order in waiting:
			count += order.boxes
		coming = "%s on the way, next %s." % [_box_count(count), _when(waiting[0].arrives_tick)]
	_status.text = _just_ordered if _just_ordered != "" else coming
	if _status.text == "":
		_status.text = "Right click takes a box away. Shift: %d at a time." % SHIFT_BOXES
	_status.add_theme_color_override(&"font_color", UiStyle.GOOD if _just_ordered != "" else UiStyle.DIM)
	if short > 0:
		_status.text = "Not enough money: %s short." % BuildPlan.money_text(short)
		_status.add_theme_color_override(&"font_color", UiStyle.BAD)
	if _refusal != "":
		_status.text = _refusal
		_status.add_theme_color_override(&"font_color", UiStyle.BAD)


func _note_click(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed:
		_button_used = click.button_index
		_shift = click.shift_pressed


## "at 08:00", or "tomorrow at 00:30".
func _when(tick: int) -> String:
	var minutes := SimTuning.START_MINUTES + tick * Clock.MINUTES_PER_TICK
	var day := floori(minutes / Clock.MINUTES_PER_DAY) + 1
	var at := "at %02d:%02d" % [floori(fmod(minutes, Clock.MINUTES_PER_DAY) / 60.0), floori(fmod(minutes, 60.0))]
	return at if day == _world.clock.day() else "tomorrow " + at


static func _box_count(boxes: int) -> String:
	return "1 box" if boxes == 1 else "%d boxes" % boxes
