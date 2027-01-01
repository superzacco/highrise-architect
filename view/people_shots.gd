extends Node
## Poses people and the till, saves screenshots, measures 5,000 people and quits:
##   godot --path . --position 6000,6000 --resolution 1280x720 res://view/people_shots.tscn -- --out=<folder>

const GAME := preload("res://view/game.tscn")

var _game: GameRoot
var _world: World
var _grid: BuildGrid
var _till := -1
var _folder := "user://shots_people"


func _ready() -> void:
	get_tree().create_timer(100.0, true, false, true).timeout.connect(get_tree().quit.bind(1))
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_folder = argument.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_folder)
	_game = GAME.instantiate()
	_game.settings_path = ""
	add_child(_game)
	_world = _game.world
	_world.rng.seed = 11
	_grid = _world.grids[0]
	_world.shop.arrivals = false
	# The real cursor, wherever it is, must not do anything.
	_game._taking_shots = true
	_game._hud.bar.mouse_override = Vector2(-100, -100)
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == &"till":
			_till = object.id
	_run.call_deferred()


func _run() -> void:
	await _frames(20)
	_stock_up()
	# Skip to the middle of the day, so that the shop is open.
	var ids: Array[int] = []
	for i: int in 7:
		ids.append(_customer(false, [&"crisps", &"cola"]))
		_ticks(8)
	for i: int in 900:
		var line := _world.shop.till(_till)
		if line.customer_id >= 0 and line.queue.size() >= 6:
			break
		_world.tick()
	var head := _world.shop.till(_till).customer_id
	_world.shop.customer(head).pays_cash = true
	_world.clock.toggle_pause()

	_stand(Vector2(24.3, 22.4))
	await _look(Vector2(25.8, 25.0), 0.9)
	await _shot("1_queue_from_behind_till")
	print("in line behind the one served: %d" % _world.shop.till(_till).queue.size())
	_game.set_overhead(true)
	_game.overhead.frame_on(_point(Vector2(25.0, 26.0), 0.0), 9.0, 0.0, 62.0)
	await _frames(40)
	await _shot("1b_line_of_six_from_above")
	_game.set_overhead(false)
	await _frames(40)
	_stand(Vector2(26.2, 23.55))
	await _look(Vector2(26.1, 24.45), 1.0)
	_game._till_view.sync()
	await _look_at(_game._till_view.item_center(_till, 0))
	await _shot("2_items_on_counter")
	await _click()
	await _frames(5)
	await _shot("2b_sliding")
	# The longest name on the register, paid by card.
	var longest := ""
	for product: ProductDef in _world.stock.products.values():
		if product.display_name.length() > longest.length():
			longest = product.display_name
	var before := _game._till_view.display_text(_till)
	_game._till_view.set_display(_till, "%s\n$359.00\nTotal $1,359.95\nPaid by card" % longest)
	await _frames(20)
	await _look(Vector2(26.93, 24.25), 1.3)
	await _shot("2c_long_name")
	_game._till_view.set_display(_till, before)
	var till := _world.shop.till(_till)
	while not till.items.is_empty():
		_game._till_view.scan(_till, 0)
	_game._till_work._after_scan(_till)
	await _frames(20)
	await _look(Vector2(26.4, 24.7), 1.1)
	await _key(KEY_2)
	await _key(KEY_4)
	await _key(KEY_4)
	await _shot("3_change_due")

	_world.clock.toggle_pause()
	_customer(false, [&"crisps"])
	_customer(false, [&"cola"])
	for i: int in 900:
		if _world.shop.till(_till).customer_id >= 0:
			break
		_world.tick()
	_stand(Vector2(22.0, 21.0))
	await _look(Vector2(26.0, 24.5), 0.8)
	await _shot("3b_waiting_line")
	_game._computers.try_enter(0, _find(&"computer_desk"))
	await _frames(40)
	await _shot("3c_waiting_over_computer")
	_game._computers.leave()
	await _frames(20)
	_stand(Vector2(26.3, 23.55))
	await _look(Vector2(27.2, 24.05), 0.6)
	await _key(KEY_B)
	await _look(Vector2(27.2, 24.05), 0.6)
	await _click()
	await _frames(5)
	print("till carried: %s (%s, tip \"%s\", build %s)" % [_game.tool.is_holding(), _game.player.global_position, _game.tool.tip, _game.tool.build_mode])
	# Look where its screen and bag were.
	await _look(Vector2(26.9, 26.0), 0.9)
	await _shot("7_till_carried")
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await _frames(5)
	await _key(KEY_B)

	# Twenty people about the shop.
	while ids.size() < 20:
		var wants: Array[StringName] = [&"crisps" if ids.size() % 2 == 0 else &"cola"]
		ids.append(_customer(false, wants))
		_ticks(9)
	_ticks(40)
	_game.set_overhead(true)
	_game.overhead.frame_on(_point(Vector2(23.5, 24.0), 0.0), 15.0, 0.0, 62.0)
	await _frames(40)
	await _shot("4_from_above_20_people")

	# Five side by side, walking, two of them carrying.
	var people := _world.people
	for i: int in people.rows().duplicate().size():
		people.remove(people.ids[people.rows()[0]])
	var five: Array[int] = []
	for i: int in 5:
		var id := people.add(People.Kind.CUSTOMER, 0, 0, Vector2i(40 + i * 2, 56), 1.4)
		people.follow(id, PackedVector2Array([BuildGrid.corner(Vector2i(40 + i * 2, 70))]))
		five.append(id)
	_ticks(5)
	_game._people_view._set_carried(people.row_of(five[1]), Color(0.9, 0.6, 0.1), 4)
	_game._people_view._set_carried(people.row_of(five[3]), Color(0.3, 0.6, 0.9), 2)
	_world.clock.toggle_pause()
	var middle := people.spots[people.row_of(five[2])]
	_game.overhead.frame_on(_point(middle, 0.9), 4.2, deg_to_rad(18.0), 20.0)
	await _frames(40)
	await _shot("5_five_people")
	_game.overhead.frame_on(_point(middle, 0.9), 6.0, 0.0, 60.0)
	await _frames(40)
	await _shot("5b_five_from_above")
	_world.clock.toggle_pause()

	await _many()
	get_tree().quit()


func _many() -> void:
	var people := _world.people
	var random := RandomNumberGenerator.new()
	random.seed = 1
	_game.overhead.frame_on(_point(Vector2(24.0, 24.0), 0.0), 45.0, 0.0, 60.0)
	await _frames(20)
	await _measure("shop with 5 people")
	for i: int in 5000:
		var corner := Vector2i(random.randi_range(30, 130), random.randi_range(56, 130))
		var id := people.add(People.Kind.CUSTOMER, 0, 0, corner, 1.4)
		people.follow(id, PackedVector2Array([BuildGrid.corner(corner + Vector2i(random.randi_range(-30, 30), 0))]))
	_ticks(3)
	await _frames(20)
	await _measure("5000 people")
	await _shot("6_five_thousand")


func _measure(what: String) -> void:
	const FRAMES := 90
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	var view := _game._people_view
	var script := 0
	var gpu := 0.0
	var start := Time.get_ticks_usec()
	for i: int in FRAMES:
		# A tick every frame: the dearest case, as at 8x.
		_world.tick()
		var before := Time.get_ticks_usec()
		view.refresh()
		script += Time.get_ticks_usec() - before
		await get_tree().process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	print("%s: refresh %.3f ms a frame, GPU %.1f ms, whole frame %.1f ms (ticking the sim too)" % [what,
			script / 1000.0 / FRAMES, gpu / FRAMES, (Time.get_ticks_usec() - start) / 1000.0 / FRAMES])


func _stock_up() -> void:
	var stock := _world.stock
	var shelf := _find(&"dry_shelf")
	stock.take(Stock.Hand.LEFT, stock.boxes()[0].id)
	stock.fill(Stock.Hand.LEFT, shelf, 60.0)
	_world.money.earn(100000, &"shots")
	_world.build.place_object(0, 0, &"drinks_fridge", BuildGrid.cell_at(Vector2(20.0, 19.1)), 0)
	var fridge := _find(&"drinks_fridge")
	stock.set_product(fridge, &"cola")
	stock.order(&"cola", 1)
	_ticks(300)
	for box: Stock.Box in stock.boxes():
		if box.product_id == &"cola":
			stock.take(Stock.Hand.LEFT, box.id)
			break
	stock.fill(Stock.Hand.LEFT, fridge, 60.0)


func _customer(cash: bool, wants: Array[StringName]) -> int:
	var id := _world.shop.add_customer(wants)
	var c := _world.shop.customer(id)
	c.pays_cash = cash
	c.budget = 1000000
	return id


func _ticks(count: int) -> void:
	for i: int in count:
		_world.tick()


func _find(def_id: StringName) -> int:
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == def_id:
			return object.id
	return -1


func _point(spot: Vector2, height: float) -> Vector3:
	return _grid.get_transform() * Vector3(spot.x, height, spot.y)


func _stand(spot: Vector2) -> void:
	_game.player.teleport(_point(spot, 0.02), PI)
	# In a window, setting the node alone does not always move a body that has stood still.
	PhysicsServer3D.body_set_state(_game.player.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM,
			Transform3D(Basis.IDENTITY, _point(spot, 0.02)))
	_game.player.sleeping = false


func _look(spot: Vector2, height: float) -> void:
	# The body moves on physics frames, which can be rarer than drawn ones.
	for i: int in 3:
		await get_tree().physics_frame
	await _frames(4)
	await _look_at(_point(spot, height))


func _look_at(at: Vector3) -> void:
	var player := _game.player
	var offset := at - player.camera.global_position
	var per_count := deg_to_rad(player.sensitivity * player.sensitivity_scale * 0.05)
	var now := player.camera.global_rotation
	player.look(Vector2(-wrapf(atan2(-offset.x, -offset.z) - now.y, -PI, PI),
			-(atan2(offset.y, Vector2(offset.x, offset.z).length()) - now.x)) / per_count)
	await _frames(4)


func _click() -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(1)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_folder.path_join(shot_name + ".png"))
