extends Node3D
## Headless check of the computer, driven with real input events through the screen's mouse mapping.
## Run: godot --headless --fixed-fps 60 --path . res://ui/computer/computer_test.tscn

const PLAYER: PackedScene = preload("res://view/player/player.tscn")

var world: World
var player: Player
var screens: ComputerScreens
var desk: PlacedObject
var failures := 0
var entered_count := 0
var left_count := 0


func _ready() -> void:
	InputSetup.register()
	world = World.new(GameRoot._load_defs(), 1)
	world.start_shop()
	player = PLAYER.instantiate()
	add_child(player)
	player.setup(world)
	screens = ComputerScreens.new()
	add_child(screens)
	screens.setup(world, player)
	player.interaction.pressed.connect(func(g: int, o: int) -> void: screens.try_enter(g, o))
	screens.entered.connect(func() -> void: entered_count += 1)
	screens.left.connect(func() -> void: left_count += 1)
	for object: PlacedObject in world.grids[0].get_objects_in(0, Rect2i(Vector2i.ZERO, world.grids[0].size)):
		if object.def_id == &"computer_desk":
			desk = object
	_run.call_deferred()


func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	await _frames(5)
	await _enter_and_leave()
	await _mapping()
	await _ordering()
	await _sorting_and_filters()
	await _pricing()
	await _big_numbers()
	await _leaving()
	print("RESULT: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(1 if failures > 0 else 0)


func _enter_and_leave() -> void:
	_stand()
	await _frames(10)
	_check("aims at the desk", player.interaction.get_selected().y == desk.id)
	await _key(KEY_F)
	_check("F sits down", screens.is_in_use() and entered_count == 1)
	_check("the player stops", not player.is_active())
	_check("the mouse is free", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE or DisplayServer.get_name() == "headless")
	await _frames(20)
	_check("camera is the screen's", get_viewport().get_camera_3d() == screens.camera)
	var screen := screens.monitor(desk.id).screen
	var to_eye := screens.camera.global_position - screen.global_position
	_check("camera faces the screen", to_eye.normalized().dot(screen.global_basis.z) > 0.999)
	_check("Orders opens the first time", screens.desktop.current == ComputerDesktop.ORDERS)
	_check("the screen renders in use", screens.viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS)
	await _key(KEY_ESCAPE)
	_check("Esc leaves", not screens.is_in_use() and left_count == 1 and player.is_active())
	await _frames(20)
	_check("camera is back", get_viewport().get_camera_3d() == player.camera)
	_check("an unwatched screen stops rendering",
			screens.viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS)
	await _click_world()
	_check("a click sits down too", screens.is_in_use())
	await _frames(20)


func _mapping() -> void:
	var view := get_viewport().get_visible_rect().size
	print("  window ", view, ", screen drawn at ", screens.viewport.size)
	var size := Vector2(ComputerDesktop.SIZE)
	var worst := 0.0
	for point: Vector2 in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y), size * 0.5,
			Vector2(37, 651)]:
		var there := screens.screen_to_window(point)
		worst = maxf(worst, screens.window_to_screen(there).distance_to(point))
		_check("corner %v is inside the window at %v" % [point, there],
				Rect2(-Vector2.ONE, view + Vector2.ONE * 2.0).has_point(there))
	_check("mapping there and back is off by %.4f px" % worst, worst < 0.05)
	var top := screens.screen_to_window(Vector2.ZERO)
	var bottom := screens.screen_to_window(size)
	_check("screen fills the window (%v to %v)" % [top, bottom],
			absf(maxf((bottom.y - top.y) / view.y, (bottom.x - top.x) / view.x) - ComputerScreens.FILL) < 0.01)
	# Events arrive in the desktop where they were aimed, at its corners.
	var probe := ProbeControl.new()
	screens.desktop.add_child(probe)
	probe.size = size
	for point: Vector2 in [Vector2(3, 3), Vector2(size.x - 3, 3), size - Vector2(3, 3), Vector2(3, size.y - 3)]:
		await _press(point, MOUSE_BUTTON_LEFT)
		_check("click at %v arrives at %v" % [point, probe.last], probe.last.distance_to(point) < 0.6)
	probe.queue_free()
	await _frames(2)


func _ordering() -> void:
	var app := screens.desktop.orders
	var start := world.money.balance
	var listed: StringName = app.listed_ids()[0]
	await _move(_center(app.entry(listed)))
	_check("hover reaches the card", screens.viewport.gui_get_hovered_control() != null)

	# Ten products, one box each, by clicking their cards, then Order.
	var ids := app.listed_ids().slice(0, 10)
	var clicks := 0
	for id: StringName in ids:
		await _reveal(app, id)
		await _press(_center(app.entry(id)) - Vector2(100, 30), MOUSE_BUTTON_LEFT)
		clicks += 1
	_check("10 clicks pick 10 boxes", app.cart_boxes() == 10 and app.cart.size() == 10)
	var cost := app.cart_cost()
	await _press(_center(app.order_button()), MOUSE_BUTTON_LEFT)
	clicks += 1
	print("  clicks to order 1 box each of 10 products: ", clicks)
	_check("Order buys them all", world.stock.orders().size() == 10 and world.money.balance == start - cost)
	_check("cart is empty after", app.cart.is_empty())
	_check("says when it arrives: " + app.status_text(), app.status_text().contains("Arrives at"))

	await _press(_center(app.repeat_button()), MOUSE_BUTTON_LEFT)
	await _press(_center(app.order_button()), MOUSE_BUTTON_LEFT)
	_check("2 clicks repeat the last order", world.stock.orders().size() == 20
			and world.money.balance == start - cost * 2)

	var first: StringName = ids[0]
	await _reveal(app, first)
	await _press(_center(app.plus_button(first)), MOUSE_BUTTON_LEFT)
	await _press(_center(app.plus_button(first)), MOUSE_BUTTON_LEFT, true)
	_check("plus adds 1, Shift adds 5", app.cart.get(first, 0) == 6)
	await _press(_center(app.minus_button(first)), MOUSE_BUTTON_LEFT)
	_check("minus takes 1", app.cart.get(first, 0) == 5)
	await _press(_center(app.entry(first)) - Vector2(100, 30), MOUSE_BUTTON_RIGHT)
	_check("right click takes a box and stays", app.cart.get(first, 0) == 4 and screens.is_in_use())
	await _press(_center(app.entry(first)) - Vector2(100, 30), MOUSE_BUTTON_RIGHT, true)
	_check("Shift right click takes 5 at most", not app.cart.has(first))
	await _press(_center(app.entry(first)) - Vector2(100, 30), MOUSE_BUTTON_LEFT, true)
	_check("Shift click adds 5", app.cart.get(first, 0) == 5)
	await _press(_center(app.clear_button()), MOUSE_BUTTON_LEFT)
	_check("Clear empties the cart", app.cart.is_empty())

	# Too dear: the button is off and says why.
	app.add_boxes(&"smartphone", 99)
	app.add_boxes(&"water", 500)
	_check("plus is capped", app.cart[&"water"] == OrdersApp.MOST_BOXES)
	_check("too dear turns Order off", app.order_button().disabled)
	var before := world.money.balance
	await _press(_center(app.order_button()), MOUSE_BUTTON_LEFT)
	_check("and buys nothing", world.money.balance == before)
	app.clear_cart()

	var scroll := app.scroll_box()
	scroll.scroll_vertical = 0
	await _frames(2)
	await _wheel(_center(scroll), MOUSE_BUTTON_WHEEL_DOWN)
	_check("the wheel scrolls (%d)" % scroll.scroll_vertical, scroll.scroll_vertical > 0)

	var bar := scroll.get_v_scroll_bar()
	scroll.scroll_vertical = 0
	await _frames(2)
	var grab := Vector2(bar.get_global_rect().get_center().x, bar.get_global_rect().position.y + 20)
	await _drag(grab, grab + Vector2(0, 200))
	_check("the scroll bar drags (%d)" % scroll.scroll_vertical, scroll.scroll_vertical > 100)

	await _frames(1)
	_check("money shows on the screen: " + screens.desktop.money_text(),
			screens.desktop.money_text() == BuildPlan.money_text(world.money.balance))
	_check("clock shows on the screen: " + screens.desktop.clock_text(), screens.desktop.clock_text().contains(":"))
	_check("in stock counts the starting crisps", app.entry(&"crisps").get_node(^"Have").text == "In stock 72, on the way 0")


func _sorting_and_filters() -> void:
	await _fits()

	var app := screens.desktop.orders
	app.scroll_box().scroll_vertical = 0
	var all := world.products.size()
	_check("lists every product", app.listed_ids().size() == all)
	await _press(_center(app.sort_button(ListFilter.Sort.NAME)), MOUSE_BUTTON_LEFT)
	var names := app.listed_ids().map(func(id: StringName) -> String: return world.products[id].display_name)
	var sorted := names.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	_check("sorts by name", names == sorted)
	await _press(_center(app.sort_button(ListFilter.Sort.PRICE)), MOUSE_BUTTON_LEFT)
	var cheap: int = world.products[app.listed_ids()[0]].box_cost()
	await _press(_center(app.sort_button(ListFilter.Sort.PRICE)), MOUSE_BUTTON_LEFT)
	_check("clicking again turns the order round", world.products[app.listed_ids()[0]].box_cost() > cheap)
	await _press(_center(app.furniture_button(&"dry_shelf")), MOUSE_BUTTON_LEFT)
	_check("filters by furniture", app.listed_ids().size() > 0 and app.listed_ids().size() < all
			and app.listed_ids().all(func(id: StringName) -> bool: return world.products[id].display == &"dry_shelf"))
	await _press(_center(app.furniture_button(&"")), MOUSE_BUTTON_LEFT)
	await _press(_center(app.afford_button()), MOUSE_BUTTON_LEFT)
	_check("Can afford", app.listed_ids().all(func(id: StringName) -> bool:
		return world.products[id].box_cost() <= world.money.balance) and app.listed_ids().size() < all)
	await _press(_center(app.afford_button()), MOUSE_BUTTON_LEFT)
	await _press(_center(app.mine_button()), MOUSE_BUTTON_LEFT)
	_check("only what my shelves hold", app.listed_ids().size() > 0
			and app.listed_ids().all(func(id: StringName) -> bool: return world.products[id].display == &"dry_shelf"))
	await _press(_center(app.mine_button()), MOUSE_BUTTON_LEFT)
	# Everything low: a shelf below a third with nothing coming.
	for object: PlacedObject in world.grids[0].get_objects_in(0, Rect2i(Vector2i.ZERO, world.grids[0].size)):
		if object.def_id == &"dry_shelf":
			world.stock.set_product(object.id, &"soup")
	await _frames(2)
	_check("Add everything low counts soup: " + app.low_button().text,
			app.low_button().text.contains("(1)") or world.stock.low_products().is_empty())
	if not app.low_button().disabled:
		await _press(_center(app.low_button()), MOUSE_BUTTON_LEFT)
		_check("and adds it", app.cart.get(&"soup", 0) == 1)
	app.clear_cart()


func _pricing() -> void:
	var desktop := screens.desktop
	await _press(_center(desktop.back_button()), MOUSE_BUTTON_LEFT)
	_check("back goes to the desktop", desktop.current == &"")
	await _press(_center(desktop.icon_button(ComputerDesktop.PRICES)), MOUSE_BUTTON_LEFT)
	_check("the Prices icon opens it", desktop.current == ComputerDesktop.PRICES)
	var app := desktop.prices
	await _frames(2)
	await _fits()
	await _frames(2)
	var slider := app.markup_slider()
	var rect := slider.get_global_rect()
	await _drag(Vector2(rect.position.x + 13 + (rect.size.x - 26) / 3.0, rect.get_center().y),
			Vector2(rect.end.x + 40, rect.get_center().y))
	_check("dragging the slider to the end", is_equal_approx(world.prices.markup, 2.0))
	_check("readout " + app.readout_text(), app.readout_text() == "+100%")
	await _drag(Vector2(rect.end.x - 13, rect.get_center().y), Vector2(rect.position.x - 40, rect.get_center().y))
	_check("and to the start", is_equal_approx(world.prices.markup, 0.5) and app.readout_text() == "-50%")
	var x := rect.position.x + 13 + (rect.size.x - 26) * (0.65 / 1.5)
	await _press(Vector2(x, rect.get_center().y), MOUSE_BUTTON_LEFT)
	_check("click sets +15%% (%s)" % app.readout_text(), app.readout_text() == "+15%")

	var id: StringName = app.listed_ids()[0]
	var shared := world.prices.price_of(id)
	await _press(_center(app.plus_button(id)), MOUSE_BUTTON_LEFT)
	_check("plus sets a price of its own", world.prices.has_override(id) and world.prices.price_of(id) == shared + 5)
	await _press(_center(app.plus_button(id)), MOUSE_BUTTON_LEFT, true)
	_check("Shift steps 25 cents", world.prices.price_of(id) == shared + 30)
	await _press(_center(app.minus_button(id)), MOUSE_BUTTON_LEFT)
	_check("minus steps down", world.prices.price_of(id) == shared + 25)
	await _press(_center(app.store_button(id)), MOUSE_BUTTON_LEFT)
	_check("Store price goes back", not world.prices.has_override(id) and world.prices.price_of(id) == shared)
	await _press(_center(app.price_button(id)), MOUSE_BUTTON_LEFT)
	_check("clicking the price keeps it", world.prices.has_override(id))
	await _press(_center(app.changed_button()), MOUSE_BUTTON_LEFT)
	_check("Own price filter", app.listed_ids() == [id])
	await _press(_center(app.changed_button()), MOUSE_BUTTON_LEFT)
	var scroll := app.scroll_box()
	await _wheel(_center(scroll), MOUSE_BUTTON_WHEEL_DOWN)
	_check("the wheel scrolls prices", scroll.scroll_vertical > 0)


func _leaving() -> void:
	await _press(Vector2(400, 400), MOUSE_BUTTON_RIGHT)
	_check("right click leaves", not screens.is_in_use())
	await _frames(20)
	await _sit()
	_check("comes back to the same app", screens.desktop.current == ComputerDesktop.PRICES)
	for key: Key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE]:
		await _sit()
		_down(key, true)
		await _frames(2)
		_check("%s walks away" % OS.get_keycode_string(key), not screens.is_in_use() and player.is_active())
		_down(key, false)
		await _frames(30)
	await _sit()
	screens.desktop.show_app(ComputerDesktop.ORDERS)
	var outside := _button(Vector2(2, 2), MOUSE_BUTTON_RIGHT, true)
	get_viewport().push_input(outside, true)
	await _frames(2)
	_check("right click beside the screen leaves, also from Orders", not screens.is_in_use())
	await _frames(20)
	_check("ends on the player's camera", get_viewport().get_camera_3d() == player.camera)


## With the list at its top: every button and label of the open app is on the screen, every text fits
## its label, nothing in a card sticks out of it or runs under a button, and no row is cut in half.
func _fits() -> void:
	var app: ProductApp = screens.desktop.orders if screens.desktop.current == ComputerDesktop.ORDERS \
			else screens.desktop.prices
	app.scroll_box().scroll_vertical = 0
	await _frames(2)
	var whole := Rect2(Vector2.ZERO, Vector2(ComputerDesktop.SIZE))
	var view := app.scroll_box().get_global_rect()
	var bad := PackedStringArray()
	for button: Button in app.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and not app.scroll_box().is_ancestor_of(button) \
				and not whole.encloses(button.get_global_rect()):
			bad.append("button off screen: " + button.text)
	for label: Label in app.find_children("*", "Label", true, false):
		if not label.is_visible_in_tree() or label.text == "":
			continue
		if _text_rect(label).size.x > label.size.x + 0.5:
			bad.append("text too wide: " + label.text)
		if not app.scroll_box().is_ancestor_of(label) and not whole.encloses(label.get_global_rect()):
			bad.append("label off screen: " + label.text)
	var half_rows := 0
	for id: StringName in app.listed_ids():
		var made := app.entry(id)
		var card := made.get_global_rect()
		if card.position.y < view.end.y - 0.5 and card.end.y > view.end.y + 0.5:
			half_rows += 1
		# A picked card has a border 3 wide.
		var inside := card.grow(-3.0) if made is Button else card.grow(0.5)
		var buttons := made.find_children("*", "Button", true, false)
		for part: Control in made.find_children("*", "Label", true, false) + buttons:
			var at: Rect2 = _text_rect(part) if part is Label else part.get_global_rect()
			if not inside.encloses(at):
				bad.append("%s: %s sticks out" % [id, part.get(&"text")])
			if part is Label:
				for button: Button in buttons:
					if button.get_global_rect().intersects(at):
						bad.append("%s: %s runs under %s" % [id, part.get(&"text"), button.text])
	_check("%s: all fits %s" % [screens.desktop.current, bad.slice(0, 6)], bad.is_empty())
	_check("%s: no row cut in half (%d, list %.0f high, rows %.0f)" % [screens.desktop.current, half_rows,
			view.size.y, app.entry(app.listed_ids()[0]).size.y], half_rows == 0)


## Where a label's words are, which can be narrower than the label.
func _text_rect(label: Label) -> Rect2:
	var font := label.get_theme_font(&"font")
	var wide := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			label.get_theme_font_size(&"font_size")).x
	var rect := label.get_global_rect()
	if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		rect.position.x += (rect.size.x - wide) * 0.5
	elif label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		rect.position.x += rect.size.x - wide
	rect.size.x = wide
	return rect


func _big_numbers() -> void:
	var desktop := screens.desktop
	desktop.show_app(ComputerDesktop.ORDERS)
	world.money.earn(1000000000, &"test")
	var app := desktop.orders
	for id: StringName in world.products:
		app.add_boxes(id, OrdersApp.MOST_BOXES)
	app.order_cart()
	for id: StringName in world.products:
		app.add_boxes(id, OrdersApp.MOST_BOXES)
	await _frames(2)
	await _fits()
	app.clear_cart()
	# Back to an app where a right click leaves.
	desktop.show_app(ComputerDesktop.PRICES)


func _stand() -> void:
	var grid := world.grids[0]
	var area := BuildGrid.rect_of(desk.footprint())
	var at := grid.get_transform() * Vector3(area.get_center().x - 0.2, 0.02, area.end.y + 0.7)
	player.teleport(at, 0.0)
	player.look(Vector2(0.0, 250.0))


func _sit() -> void:
	if screens.is_in_use():
		return
	_stand()
	await _frames(5)
	await _key(KEY_F)
	await _frames(20)
	_check("sat down", screens.is_in_use())


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func _down(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _key(key: Key) -> void:
	_down(key, true)
	await _frames(2)
	_down(key, false)
	await _frames(1)


func _click_world() -> void:
	_stand()
	await _frames(5)
	for pressed: bool in [true, false]:
		Input.parse_input_event(_button(get_viewport().get_visible_rect().size * 0.5, MOUSE_BUTTON_LEFT, pressed))
		await _frames(2)


func _button(window_point: Vector2, button: MouseButton, pressed: bool, shift := false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = window_point
	event.global_position = window_point
	event.shift_pressed = shift
	if pressed and button <= MOUSE_BUTTON_MIDDLE:
		event.button_mask = 1 << (button - 1)
	return event


func _motion(window_point: Vector2, held: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = window_point
	event.global_position = window_point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	get_viewport().push_input(event, true)


## These take points of the desktop and go through the window, as the real mouse does.
func _move(point: Vector2) -> void:
	_motion(screens.screen_to_window(point), false)
	await _frames(1)


func _press(point: Vector2, button: MouseButton, shift := false) -> void:
	var at := screens.screen_to_window(point)
	_motion(at, false)
	get_viewport().push_input(_button(at, button, true, shift), true)
	get_viewport().push_input(_button(at, button, false, shift), true)
	await _frames(2)


func _wheel(point: Vector2, button: MouseButton) -> void:
	var at := screens.screen_to_window(point)
	_motion(at, false)
	for pressed: bool in [true, false]:
		get_viewport().push_input(_button(at, button, pressed), true)
	await _frames(2)


func _drag(from: Vector2, to: Vector2) -> void:
	_motion(screens.screen_to_window(from), false)
	get_viewport().push_input(_button(screens.screen_to_window(from), MOUSE_BUTTON_LEFT, true), true)
	for i: int in range(1, 9):
		_motion(screens.screen_to_window(from.lerp(to, i / 8.0)), true)
		await _frames(1)
	get_viewport().push_input(_button(screens.screen_to_window(to), MOUSE_BUTTON_LEFT, false), true)
	await _frames(2)


func _center(control: Control) -> Vector2:
	return control.get_global_rect().get_center()


func _reveal(app: ProductApp, id: StringName) -> void:
	app.scroll_box().ensure_control_visible(app.entry(id))
	await _frames(2)


func _check(what: String, ok: bool) -> void:
	if not ok:
		failures += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])


## Covers the desktop and remembers where the last click landed.
class ProbeControl:
	extends Control
	var last := -Vector2.ONE * 100.0

	func _gui_input(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click != null and click.pressed:
			last = click.position
			accept_event()
