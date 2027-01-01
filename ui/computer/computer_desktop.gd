class_name ComputerDesktop
extends Control
## What the back room computer shows: a desktop with the apps, one open at a time. Laid out for SIZE,
## whatever resolution it is drawn at.

const SIZE := Vector2i(1120, 700)
const TOP := 56.0
const BACKGROUND := Color(0.1, 0.16, 0.22)
const BAR := Color(0.05, 0.07, 0.1)
const ORDERS := &"orders"
const PRICES := &"prices"

var orders: OrdersApp
var prices: PricesApp
## &"" while the desktop itself shows.
var current: StringName = &""

var _world: World
var _inventory: ComputerInventory
var _apps: Dictionary[StringName, ProductApp] = {}
var _icons: Control
var _icon_buttons: Dictionary[StringName, Button] = {}
var _back: Button
var _title: Label
var _clock: Label
var _money: Label
## Data the open app shows has changed.
var _dirty := true
## The picture changed in another way.
var _redraw := true
var _opened_before := false


func setup(world: World) -> void:
	_world = world
	_inventory = ComputerInventory.new(world)
	position = Vector2.ZERO
	size = Vector2(SIZE)
	theme = _theme()
	var back_panel := ColorRect.new()
	back_panel.color = BACKGROUND
	back_panel.size = Vector2(SIZE)
	add_child(back_panel)
	_add_bar()
	_add_icons()
	orders = OrdersApp.new()
	_add_app(ORDERS, orders)
	prices = PricesApp.new()
	_add_app(PRICES, prices)
	_inventory.changed.connect(_mark_dirty)
	world.money.changed.connect(func(_balance: int) -> void: _mark_dirty())
	world.prices.changed.connect(_mark_dirty)
	show_app(&"")
	_update_bar()


## Someone sat down at it. The first time, Orders is already open.
func on_opened() -> void:
	if not _opened_before:
		_opened_before = true
		show_app(ORDERS)


## Brings the picture up to date and says whether it changed. Call before drawing it.
func update() -> bool:
	var changed := _update_bar() or _redraw
	_redraw = false
	if _dirty:
		_dirty = false
		if current != &"":
			_apps[current].refresh()
			changed = true
	return changed


func show_app(id: StringName) -> void:
	current = id
	_redraw = true
	_icons.visible = id == &""
	for key: StringName in _apps:
		_apps[key].visible = key == id
	_back.visible = id != &""
	_title.text = "Desktop" if id == &"" else String(id).capitalize()
	if id != &"":
		_apps[id].refresh()


## Whether a right click means something here. If not, it leaves the computer.
func wants_right_click() -> bool:
	return current == ORDERS


func icon_button(id: StringName) -> Button:
	return _icon_buttons[id]


func back_button() -> Button:
	return _back


func money_text() -> String:
	return _money.text


func clock_text() -> String:
	return _clock.text


func _mark_dirty() -> void:
	_dirty = true


## Says whether the clock or the money reads differently.
func _update_bar() -> bool:
	var clock := _world.clock
	var speed := "   Paused" if clock.paused else ("   %dx" % clock.speed)
	var now := "Day %d   %02d:%02d%s" % [clock.day(), clock.hour(), clock.minute(), speed]
	var money := BuildPlan.money_text(_world.money.balance)
	if now == _clock.text and money == _money.text:
		return false
	_clock.text = now
	_money.text = money
	return true


func _add_bar() -> void:
	var bar := ColorRect.new()
	bar.color = BAR
	bar.size = Vector2(SIZE.x, TOP)
	add_child(bar)
	var row := HBoxContainer.new()
	row.position = Vector2(8, 4)
	row.size = Vector2(SIZE.x - 24, TOP - 8)
	row.add_theme_constant_override(&"separation", 18)
	add_child(row)
	_back = UiStyle.button("< Desktop", Vector2(150, TOP - 8))
	_back.add_theme_font_size_override(&"font_size", 20)
	_back.pressed.connect(func() -> void: show_app(&""))
	row.add_child(_back)
	_title = UiStyle.label("", 24)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_title)
	_clock = UiStyle.label("", 20, UiStyle.DIM)
	row.add_child(_clock)
	_money = UiStyle.label("", 30, UiStyle.ACCENT)
	row.add_child(_money)


func _add_app(id: StringName, app: ProductApp) -> void:
	app.position = Vector2(10, TOP + 8)
	app.size = Vector2(SIZE.x - 20, SIZE.y - TOP - 16)
	add_child(app)
	app.setup(_world, _inventory)
	app.changed.connect(_mark_dirty)
	_apps[id] = app


func _add_icons() -> void:
	_icons = Control.new()
	_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icons)
	_add_icon(ORDERS, "Orders", Vector2(60, TOP + 50))
	_add_icon(PRICES, "Prices", Vector2(320, TOP + 50))
	var hint := UiStyle.label("Esc or right click to leave", 20, UiStyle.DIM)
	hint.position = Vector2(60, SIZE.y - 60)
	_icons.add_child(hint)


func _add_icon(id: StringName, title: String, at: Vector2) -> void:
	var button := UiStyle.button("", Vector2(220, 220))
	button.position = at
	button.size = Vector2(220, 220)
	button.pressed.connect(func() -> void: show_app(id))
	_icons.add_child(button)
	_icon_buttons[id] = button
	# A box for orders, a price tag for prices.
	var parts: Array = [[Rect2(55, 45, 110, 100), Color(0.72, 0.52, 0.3)],
			[Rect2(55, 45, 110, 22), Color(0.6, 0.42, 0.22)], [Rect2(100, 45, 20, 100), Color(0.9, 0.82, 0.6)]]
	if id == PRICES:
		parts = [[Rect2(50, 55, 120, 80), Color(0.45, 0.85, 0.55)], [Rect2(62, 85, 20, 20), BACKGROUND]]
	for part: Array in parts:
		var shape := ColorRect.new()
		shape.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shape.position = (part[0] as Rect2).position
		shape.size = (part[0] as Rect2).size
		shape.color = part[1]
		button.add_child(shape)
	if id == PRICES:
		var sign_label := UiStyle.label("$", 48, BACKGROUND)
		sign_label.position = Vector2(104, 60)
		button.add_child(sign_label)
	var label := UiStyle.label(title, 30)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector2(0, 165)
	label.size = Vector2(220, 40)
	button.add_child(label)


## The shared look, with a scroll bar wide enough to drag.
static func _theme() -> Theme:
	var result := UiStyle.theme()
	for spec: Array in [[&"scroll", UiStyle.PANEL], [&"grabber", UiStyle.BUTTON_HOVER],
			[&"grabber_highlight", UiStyle.ACCENT.darkened(0.2)], [&"grabber_pressed", UiStyle.ACCENT]]:
		result.set_stylebox(spec[0], &"VScrollBar", UiStyle.box(spec[1], 9))
	return result
