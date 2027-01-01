extends Node
## Screenshots of the computer in the real game. Run with a window:
## godot --position 6000,6000 --resolution 1280x720 --path . res://ui/computer/computer_shots.tscn -- --out=FOLDER

const GAME: PackedScene = preload("res://view/game.tscn")

var game: GameRoot
var screens: ComputerScreens
var folder := "user://shots_computer"


func _ready() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			folder = argument.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(folder)
	game = GAME.instantiate()
	game.settings_path = ""
	add_child(game)
	# Keeps the game from grabbing the mouse.
	game.set(&"_taking_shots", true)
	if game.get(&"_computers") != null:
		screens = game.get(&"_computers")
		print("game is wired")
	else:
		screens = ComputerScreens.new()
		game.add_child(screens)
		screens.setup(game.world, game.player)
		game.player.interaction.pressed.connect(func(g: int, o: int) -> void: screens.try_enter(g, o))
		var hud: CanvasLayer = game.get(&"_hud")
		screens.entered.connect(func() -> void: hud.visible = false)
		screens.left.connect(func() -> void: hud.visible = true)
		print("game is not wired; the shot scene did it")
	_run.call_deferred()


func _run() -> void:
	var world := game.world
	var grid := world.grids[0]
	var desk: PlacedObject
	for object: PlacedObject in grid.get_objects_in(0, Rect2i(Vector2i.ZERO, grid.size)):
		if object.def_id == &"computer_desk":
			desk = object
	var area := BuildGrid.rect_of(desk.footprint())
	var at := grid.get_transform() * Vector3(area.get_center().x - 0.2, 0.02, area.end.y + 0.8)
	game.player.teleport(at, 0.0)
	game.player.look(Vector2(0.0, 230.0))
	await _wait(1.0)
	await _shot("1_standing")
	screens.try_enter(grid.id, desk.id)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _wait(0.6)
	await _shot("2_orders")
	var orders := screens.desktop.orders
	orders.add_boxes(&"crisps", 2)
	orders.add_boxes(&"apples", 1)
	await _wait(0.2)
	await _shot("3_orders_cart")
	orders.order_cart()
	await _wait(0.2)
	await _shot("4_orders_ordered")
	orders.add_boxes(&"smartphone", 3)
	orders.scroll_box().ensure_control_visible(orders.entry(&"smartphone"))
	await _wait(0.2)
	await _shot("5_orders_too_dear")
	screens.desktop.show_app(&"")
	await _wait(0.2)
	await _shot("6_desktop")
	screens.desktop.show_app(ComputerDesktop.PRICES)
	world.prices.set_markup(1.15)
	world.prices.set_override(screens.desktop.prices.listed_ids()[1], 45)
	await _wait(0.3)
	await _shot("7_prices")
	# Three-digit counts, and the bottom of the list.
	screens.desktop.show_app(ComputerDesktop.ORDERS)
	orders.clear_cart()
	world.money.earn(1000000000, &"test")
	for id: StringName in world.products:
		orders.add_boxes(id, OrdersApp.MOST_BOXES)
	orders.order_cart()
	for id: StringName in world.products:
		orders.add_boxes(id, OrdersApp.MOST_BOXES)
	orders.scroll_box().scroll_vertical = 100000
	await _wait(0.3)
	await _shot("7b_orders_big_bottom")
	screens.leave()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _wait(0.6)
	await _shot("8_left")
	get_tree().quit()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join(shot_name + ".png"))
	print("saved ", shot_name, "  screen drawn at ", screens.viewport.size,
			"  mode ", screens.viewport.render_target_update_mode)
