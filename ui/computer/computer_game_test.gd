extends Node
## The computer in the real game, driven with real input events.
##   godot --headless --fixed-fps 60 --path . res://ui/computer/computer_game_test.tscn
## Counting redraws needs a picture, so it is a run of its own, with a window:
##   godot --position 6000,6000 --fixed-fps 60 --path . res://ui/computer/computer_game_test.tscn -- --redraws

const GAME := preload("res://view/game.tscn")

var _game: GameRoot
var _world: World
var _grid: BuildGrid
var _screens: ComputerScreens
var _desk := -1
var _failures := 0
var _drawn := 0


func _ready() -> void:
	# A script error stops a test without returning; don't leave the run hanging.
	get_tree().create_timer(280.0, true, false, true).timeout.connect(get_tree().quit.bind(1))
	_game = GAME.instantiate()
	_game.settings_path = ""
	add_child(_game)
	_world = _game.world
	_grid = _world.grids[0]
	_screens = _game._computers
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == &"computer_desk":
			_desk = object.id
	get_tree().root.size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	await _frames(10)
	if OS.get_cmdline_user_args().has("--redraws"):
		# Keeps the game from grabbing the mouse of whoever is at this computer.
		_game._taking_shots = true
		await _test_redraws()
	else:
		await _test_clicks_on_the_way()
		await _test_held_while_leaving()
		await _test_cameras()
		await _test_prices()
		await _test_orders()
	print("RESULT: %s (%d failed)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


## 1: a click that began before the player is seated does nothing on the desktop.
func _test_clicks_on_the_way() -> void:
	var app := _screens.desktop.orders
	for gap: int in [4, 6, 9, 12]:
		await _walk_to_desk()
		await _click_middle()
		await _frames(gap)
		await _click_middle()
		await _frames(20)
		_check("1 double click, %d frames apart: cart %s" % [gap, app.cart],
				_screens.is_in_use() and app.cart.is_empty() and _screens.desktop.current == &"orders")
		app.clear_cart()
		await _leave()
	await _walk_to_desk()
	await _click_middle()
	await _frames(5)
	_down(MOUSE_BUTTON_LEFT, true)
	await _frames(20)
	_down(MOUSE_BUTTON_LEFT, false)
	await _frames(3)
	_check("1 pressed on the way, let go seated: cart %s" % [app.cart], app.cart.is_empty())
	app.clear_cart()
	await _leave()
	_screens.desktop.show_app(&"prices")
	await _walk_to_desk()
	_down(MOUSE_BUTTON_LEFT, true)
	_down(MOUSE_BUTTON_RIGHT, true)
	await _frames(2)
	_down(MOUSE_BUTTON_LEFT, false)
	_down(MOUSE_BUTTON_RIGHT, false)
	await _frames(20)
	_check("1 both buttons at once with Prices open sit down and stay", _screens.is_in_use())
	await _leave()


## 2: leaving lets go of every button, and that is no click.
func _test_held_while_leaving() -> void:
	var app := _screens.desktop.orders
	var prices := _screens.desktop.prices
	_screens.desktop.show_app(&"prices")
	await _sit()
	var rect := prices.markup_slider().get_global_rect()
	_screen_button(rect.position + rect.size * Vector2(0.33, 0.5), MOUSE_BUTTON_LEFT, true)
	await _frames(1)
	await _walk_off(KEY_W)
	await _sit()
	var before := _world.prices.markup
	for i: int in 5:
		_screen_motion(rect.position + Vector2(rect.size.x * (0.4 + 0.1 * i), 200.0), 0)
		await _frames(1)
	_check("2 slider held, W: markup %.2f -> %.2f with no button down" % [before, _world.prices.markup],
			is_equal_approx(before, _world.prices.markup))
	_world.prices.set_markup(1.0)
	await _leave()

	_screens.desktop.show_app(&"orders")
	for way: String in ["W", "Esc", "Tab", "focus lost"]:
		await _sit()
		var card := app.entry(app.listed_ids()[0])
		var at := card.get_global_rect().get_center() - Vector2(100, 30)
		_screen_button(at, MOUSE_BUTTON_LEFT, true)
		await _frames(1)
		match way:
			"W":
				await _walk_off(KEY_W)
			"Esc":
				await _walk_off(KEY_ESCAPE)
			"Tab":
				await _walk_off(KEY_TAB)
				await _tap(KEY_TAB)
				await _frames(30)
			"focus lost":
				get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
				await _frames(2)
		if _screens.is_in_use():
			_screen_button(at, MOUSE_BUTTON_LEFT, false)
			await _frames(2)
		_down(MOUSE_BUTTON_LEFT, false)
		await _frames(25)
		_check("2 card held, %s: cart %s" % [way, app.cart], app.cart.is_empty())
		app.clear_cart()
		# And nothing is left stuck: the next click counts once.
		await _sit()
		_screen_motion(at + Vector2(3, 3), 0)
		await _frames(1)
		_check("2 moving after it adds nothing", app.cart.is_empty())
		await _screen_click(at)
		_check("2 the next click adds one: %s" % [app.cart], app.cart_boxes() == 1)
		app.clear_cart()
		await _leave()


## 3: the newest camera move always wins.
func _test_cameras() -> void:
	await _walk_to_desk()
	await _tap(KEY_TAB)
	await _frames(30)
	await _tap(KEY_TAB, 2, 3)
	await _tap(KEY_F)
	await _frames(40)
	_check("3 Tab back, then F at once: the view is the screen's", _screens.is_in_use() and _view() == _screens.camera)
	await _leave()

	await _walk_to_desk()
	await _tap(KEY_F, 2, 3)
	await _tap(KEY_TAB)
	await _frames(40)
	_check("3 Tab while sitting down: overhead", not _screens.is_in_use() and _view() == _game.overhead.camera)
	await _tap(KEY_TAB)
	await _frames(30)

	await _sit()
	await _tap(KEY_ESCAPE, 2, 2)
	await _tap(KEY_TAB)
	await _frames(40)
	_check("3 Tab while standing up: overhead", _view() == _game.overhead.camera)
	await _tap(KEY_TAB)
	await _frames(30)

	await _walk_to_desk()
	await _tap(KEY_F, 2, 1)
	await _tap(KEY_F)
	await _frames(40)
	_check("3 F twice quickly: seated once", _screens.is_in_use() and _view() == _screens.camera)
	await _leave()

	await _walk_to_desk()
	await _tap(KEY_F, 2, 3)
	await _tap(KEY_ESCAPE)
	await _frames(40)
	_check("3 Esc while sitting down: standing", not _screens.is_in_use() and _view() == _game.player.camera
			and _game.player.is_active())

	await _sit()
	await _tap(KEY_ESCAPE, 2, 2)
	await _tap(KEY_F)
	await _frames(40)
	_check("3 F while standing up: seated", _screens.is_in_use() and _view() == _screens.camera)
	await _leave()

	await _walk_to_desk()
	await _tap(KEY_TAB)
	await _frames(30)
	await _tap(KEY_TAB, 2, 3)
	await _tap(KEY_ESCAPE)
	await _frames(40)
	_check("3 Esc while flying back from overhead: menu, player's view", _view() == _game.player.camera)
	await _tap(KEY_ESCAPE)
	await _frames(10)


## 4: a price is quick to change, and up then down comes back.
func _test_prices() -> void:
	var app := _screens.desktop.prices
	_screens.desktop.show_app(&"prices")
	_world.prices.set_markup(1.0)
	await _sit()
	var phone := &"smartphone"
	await _reveal(app, phone)
	var start := _world.prices.price_of(phone)
	var clicks := 0
	while _world.prices.price_of(phone) < start * 11 / 10 and clicks < 200:
		await _screen_click(_center(app.plus_button(phone)))
		clicks += 1
	_check("4 +10%% on %s takes %d clicks" % [BuildPlan.money_text(start), clicks], clicks <= 8)

	var wrong := PackedStringArray()
	for cents: int in [5, 495, 500, 505, 525, 1975, 1990, 2000, 2100, 4990, 9900, 9990, 10000, 10500, 27900, 1235]:
		_world.prices.set_override(phone, cents)
		await _frames(2)
		await _screen_click(_center(app.plus_button(phone)))
		await _screen_click(_center(app.minus_button(phone)))
		if _world.prices.price_of(phone) != cents:
			wrong.append("%d up down %d" % [cents, _world.prices.price_of(phone)])
	_check("4 up then down returns %s" % [wrong], wrong.is_empty())
	wrong.clear()
	if app.has_method(&"price_up"):
		for cents: int in range(5, 60001, 5):
			var up: int = app.call(&"price_up", cents)
			if up <= cents or up % 5 != 0 or app.call(&"price_down", up) != cents:
				wrong.append(str(cents))
		_check("4 every price up to $600 comes back %s" % [wrong.slice(0, 5)], wrong.is_empty())

	_world.prices.set_override(phone, 10000)
	await _frames(2)
	var plus := _center(app.plus_button(phone))
	_screen_button(plus, MOUSE_BUTTON_LEFT, true)
	await _frames(60)
	var first := _world.prices.price_of(phone) - 10000
	await _frames(60)
	var second := _world.prices.price_of(phone) - 10000 - first
	_screen_button(plus, MOUSE_BUTTON_LEFT, false)
	await _frames(2)
	var let_go := _world.prices.price_of(phone)
	await _frames(30)
	_check("4 held +: %d steps in the first second, %d in the next" % [first / 500, second / 500],
			first > 500 and second > first)
	_check("4 letting go stops it and adds nothing",
			let_go == 10000 + first + second and _world.prices.price_of(phone) == let_go)

	_world.prices.set_override(phone, 10000)
	await _frames(2)
	_screen_button(_center(app.plus_button(phone)), MOUSE_BUTTON_LEFT, true)
	await _frames(10)
	await _walk_off(KEY_W)
	_down(MOUSE_BUTTON_LEFT, false)
	await _frames(60)
	_check("4 leaving with + held changes nothing", _world.prices.price_of(phone) == 10000)
	await _sit()
	var said := app.find_children("*", "Label", true, false).any(func(label: Node) -> bool:
		return (label as Label).text.contains("Shift"))
	_check("4 the page says what Shift does", said)
	_world.prices.clear_override(phone)
	await _leave()


## 6: the order line, right click, both buttons, the limit.
func _test_orders() -> void:
	var app := _screens.desktop.orders
	_screens.desktop.show_app(&"orders")
	app.clear_cart()
	_world.money.earn(100000000, &"test")
	await _sit()
	var id: StringName = app.listed_ids()[0]
	var card := _center(app.entry(id)) - Vector2(100, 30)
	await _screen_click(card)
	await _screen_click(_center(app.order_button()))
	_check("6 says it was ordered", app.status_text().begins_with("Ordered"))
	_world.clock.toggle_pause()
	await _frames(8 * 60)
	_check("6 a few seconds later: " + app.status_text(), app.status_text().contains("on the way"))
	_world.clock.toggle_pause()
	await _screen_click(card)
	await _screen_click(_center(app.order_button()))
	for i: int in 2000:
		if _world.stock.orders().is_empty():
			break
		_world.advance(1.0)
	await _frames(3)
	_check("6 once it has arrived: " + app.status_text(), not app.status_text().begins_with("Ordered"))

	app.add_boxes(id, 10)
	await _screen_click(_center(app.plus_button(id)), MOUSE_BUTTON_RIGHT)
	_check("6 right click on + takes a box: %d" % app.cart.get(id, 0), app.cart.get(id, 0) == 9)
	await _screen_click(_center(app.minus_button(id)), MOUSE_BUTTON_RIGHT)
	_check("6 right click on - takes a box: %d" % app.cart.get(id, 0), app.cart.get(id, 0) == 8)
	_check("6 and stays seated", _screens.is_in_use())
	for first: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var second := MOUSE_BUTTON_RIGHT if first == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_LEFT
		var was: int = app.cart.get(id, 0)
		_screen_button(card, first, true)
		_screen_button(card, second, true)
		await _frames(1)
		_screen_button(card, first, false)
		_screen_button(card, second, false)
		await _frames(2)
		var wanted := was + (1 if first == MOUSE_BUTTON_LEFT else -1)
		_check("6 both buttons, %s first: %d -> %d" % ["left" if first == MOUSE_BUTTON_LEFT else "right", was,
				app.cart.get(id, 0)], app.cart.get(id, 0) == wanted)
	app.clear_cart()
	app.add_boxes(id, OrdersApp.MOST_BOXES)
	await _screen_click(_center(app.plus_button(id)))
	_check("6 at the limit + says why: " + app.status_text(), app.status_text().contains(str(OrdersApp.MOST_BOXES))
			and app.cart.get(id, 0) == OrdersApp.MOST_BOXES)
	app.clear_cart()
	await _leave()


## 5: the screen is only drawn again when something on it changed.
func _test_redraws() -> void:
	var viewport := _screens.viewport
	RenderingServer.frame_pre_draw.connect(func() -> void:
		if viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			_drawn += 1)
	# The node keeps saying ONCE after that one picture, so put it back to see the next request.
	RenderingServer.frame_post_draw.connect(func() -> void:
		if viewport.render_target_update_mode == SubViewport.UPDATE_ONCE:
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED)
	# In the shop, looking at the back room's wall with the desk behind it.
	await _aim(Vector2(23.0, 24.0), Vector3(26.0, 1.2, 19.4))
	await _frames(30)
	var monitor := _screens.monitor(_desk)
	_check("5 the screen counts as watched from here", monitor.in_view())
	_world.clock.toggle_pause()
	await _frames(60)
	_check("5 paused, nothing changes: %d redraws in 3 s" % await _count(180), _drawn == 0)
	var before := viewport.get_texture().get_image()
	_world.money.earn(100000, &"test")
	_check("5 money changes: %d redraw" % await _count(60), _drawn >= 1 and _drawn <= 2)
	_check("5 and the picture shows it", viewport.get_texture().get_image().get_data() != before.get_data())
	_world.clock.toggle_pause()
	for speed: int in [1, 8]:
		_world.clock.set_speed(speed)
		await _count(180)
		_check("5 running at %dx: %d redraws in 3 s" % [speed, _drawn], _drawn >= 3 and _drawn <= 9)


func _count(frames: int) -> int:
	_drawn = 0
	await _frames(frames)
	return _drawn


func _view() -> Camera3D:
	return get_viewport().get_camera_3d()


func _aim(from: Vector2, at: Vector3) -> void:
	var player := _game.player
	player.teleport(_grid.get_transform() * Vector3(from.x, 0.02, from.y), 0.0)
	await _frames(3)
	var offset := _grid.get_transform() * at - player.camera.global_position
	var per_count := deg_to_rad(player.sensitivity * player.sensitivity_scale * 0.05)
	var yaw := atan2(-offset.x, -offset.z)
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	var now := player.camera.global_rotation
	player.look(Vector2(-wrapf(yaw - now.y, -PI, PI), -(pitch - now.x)) / per_count)
	await _frames(3)


func _walk_to_desk() -> void:
	var area := BuildGrid.rect_of(_grid.get_object(_desk).footprint())
	await _aim(Vector2(area.get_center().x - 0.2, area.end.y + 0.9),
			Vector3(area.get_center().x - 0.2, 0.95, area.get_center().y - 0.2))


func _sit() -> void:
	if not _screens.is_in_use():
		await _walk_to_desk()
		await _tap(KEY_F)
		await _frames(24)
	if not _screens.is_in_use():
		_check("sits down", false)


func _leave() -> void:
	if _screens.is_in_use():
		await _tap(KEY_ESCAPE)
	await _frames(24)


## Leaves with a key, whatever the mouse is doing.
func _walk_off(key: Key) -> void:
	await _tap(key)
	await _frames(24)


func _reveal(app: ProductApp, id: StringName) -> void:
	app.scroll_box().ensure_control_visible(app.entry(id))
	await _frames(2)


func _center(control: Control) -> Vector2:
	return control.get_global_rect().get_center()


func _tap(key: Key, down_frames: int = 2, after: int = 2) -> void:
	_key(key, true)
	await _frames(down_frames)
	_key(key, false)
	await _frames(after)


func _key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## A mouse button in the middle of the window, as where the crosshair is.
func _down(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = get_viewport().get_final_transform() * (get_viewport().get_visible_rect().size * 0.5)
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _click_middle() -> void:
	_down(MOUSE_BUTTON_LEFT, true)
	await _frames(1)
	_down(MOUSE_BUTTON_LEFT, false)


## These take points of the desktop and go through the window, as the real mouse does.
func _screen_motion(point: Vector2, mask: int) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _screens.screen_to_window(point)
	event.global_position = event.position
	event.button_mask = mask
	get_viewport().push_input(event, true)


func _screen_button(point: Vector2, button: MouseButton, pressed: bool) -> void:
	if pressed:
		_screen_motion(point, 0)
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = _screens.screen_to_window(point)
	event.global_position = event.position
	get_viewport().push_input(event, true)


func _screen_click(point: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_screen_button(point, button, true)
	_screen_button(point, button, false)
	await _frames(2)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])
