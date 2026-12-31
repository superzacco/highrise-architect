class_name ShotRunner
extends Node
## `-- --shots=<folder>`: poses the game, saves screenshots and quits.

var game: GameRoot
var folder := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	# A slow machine or a missing frame must still not leave the window open.
	get_tree().create_timer(60.0).timeout.connect(get_tree().quit.bind(1))
	_run()


func _run() -> void:
	# The real cursor, wherever it is, must not open or close menus.
	game._hud.bar.mouse_override = Vector2(-100, -100)
	await _shot("1_first_person")
	game.set_overhead(true)
	await _shot("2_overhead_cutaway", 0.6)
	await _menu_shots()
	# A room dragged off the edge of the lot.
	game.tool.select_tool(BuildTool.Tool.ROOM)
	_point_at(Vector2(25.5, 26.5))
	await _wait(0.1)
	Input.action_press(&"primary")
	game.tool.press()
	_point_at(Vector2(31.5, 29.5))
	await _shot("4_refused_preview")
	game.tool.cancel()
	Input.action_release(&"primary")
	await _showroom_shots()
	game._open_menu()
	await _shot("8_pause_menu")
	get_tree().quit()


func _menu_shots() -> void:
	game.tool.set_build_mode(true)
	var bar := game._hud.bar
	await _shot("3a_tabs", 0.2)
	bar.press_tab(BuildBar.Tab.STRUCTURE, true)
	await _shot("3b_menu_walls", 0.2)
	for section: String in ["floors", "doors", "windows"]:
		bar.press_tab(BuildBar.Tab.STRUCTURE, true)
		await _shot("3c_menu_" + section, 0.2)
	bar.press_tab(BuildBar.Tab.DISPLAYS, true)
	await _shot("3d_menu_displays", 0.2)
	var displays := bar.menu(BuildBar.Tab.DISPLAYS)
	displays.filter.size = Vector2i(2, 1)
	displays.filter.affordable = true
	displays.sort_button(ListFilter.Sort.NAME).pressed.emit()
	await _shot("3e_menu_filtered", 0.2)
	displays.filter.size = ListFilter.ANY
	displays.filter.affordable = false
	displays.sort_button(ListFilter.Sort.PRICE).pressed.emit()
	bar.press_tab(BuildBar.Tab.EQUIPMENT, true)
	await _shot("3f_menu_equipment", 0.2)
	bar.close_menu()


## One room with every wall, floor, door and window.
func _showroom_shots() -> void:
	var world := game.world
	var build := world.build
	game.player.teleport(_world_point(16.0, 16.0, 0.0), 0.0)
	await _wait(0.1)
	world.money.earn(10000000, &"shots")
	build.bulldoze(0, 0, Rect2i(18, 18, 12, 12))
	var floors: Array[StringName] = [&"tile_floor", &"wood_floor", &"carpet_floor", &"concrete_floor", &"checker_floor"]
	for i: int in floors.size():
		build.place_floor(0, 0, Rect2i(19 + i * 2, 19, 2, 8), floors[i])
	var walls: Array[StringName] = [&"plaster_wall", &"brick_wall", &"wood_wall", &"metal_wall", &"glass_wall"]
	for i: int in walls.size():
		_walls(Vector2i(19 + i * 2, 19), Vector2i(21 + i * 2, 19), walls[i])
	_walls(Vector2i(19, 19), Vector2i(19, 23), &"brick_wall")
	_walls(Vector2i(19, 23), Vector2i(19, 27), &"wood_wall")
	_walls(Vector2i(29, 19), Vector2i(29, 23), &"metal_wall")
	_walls(Vector2i(29, 23), Vector2i(29, 27), &"glass_wall")
	_walls(Vector2i(19, 27), Vector2i(29, 27), &"plaster_wall")
	_walls(Vector2i(20, 23), Vector2i(24, 23), &"half_wall")
	_walls(Vector2i(26, 21), Vector2i(26, 25), &"glass_wall")
	_openings([[19, 27, 0, &"door"], [20, 27, 0, &"double_door"], [22, 27, 0, &"sliding_door"],
			[24, 27, 0, &"staff_door"], [25, 27, 0, &"window"], [26, 27, 0, &"shop_window"],
			[21, 19, 0, &"window"], [22, 19, 0, &"shop_window"], [27, 19, 0, &"sliding_door"],
			[19, 21, 1, &"staff_door"], [19, 24, 1, &"double_door"], [29, 20, 1, &"door"],
			[26, 22, 1, &"sliding_door"]])

	game.tool.set_build_mode(false)
	game.aim_override = null
	var middle := _world_point(24.0, 23.5, 0.0)
	game.overhead.frame_on(middle, 17.0, 0.0, 90.0)
	await _shot("5a_showroom_straight_down", 0.6)
	_wall_view(GridView.WallView.FULL)
	game.overhead.frame_on(middle, 18.0, deg_to_rad(25.0), 48.0)
	await _shot("5b_showroom_full_walls", 0.6)
	_wall_view(GridView.WallView.LOW)
	await _shot("5c_showroom_low_walls", 0.4)
	_wall_view(GridView.WallView.AUTO)
	await _shot("5d_showroom_cutaway", 0.4)
	game.overhead.frame_on(middle + Vector3(0.0, 0.0, 6.0), 14.0, 0.0, 35.0)
	_wall_view(GridView.WallView.FULL)
	await _shot("5e_showroom_street_side", 0.6)
	_wall_view(GridView.WallView.AUTO)

	# Previews: a wide door, a refusal and a swap.
	game.overhead.frame_on(middle, 17.0)
	await _wait(0.4)
	game.tool.select_structure(&"half_wall")
	_point_at(Vector2(20.6, 27.0))
	await _shot("6a_refused_half_wall_on_door", 0.3)
	game.tool.select_structure(&"double_door")
	_point_at(Vector2(28.0, 19.0))
	await _shot("6b_replace_sliding_with_double_door", 0.3)
	game.tool.select_structure(&"brick_wall")
	_point_at(Vector2(19.0, 27.0))
	await _wait(0.1)
	Input.action_press(&"primary")
	game.tool.press()
	_point_at(Vector2(29.0, 27.0))
	await _shot("6c_swap_preview", 0.3)
	game.tool.cancel()
	Input.action_release(&"primary")
	game.tool.set_build_mode(false)
	game.aim_override = null

	game.set_overhead(false)
	await _look(Vector2(22.5, 21.0), Vector3(23.0, 1.4, 27.0))
	await _shot("7a_first_person_south", 0.6)
	await _look(Vector2(24.0, 26.0), Vector3(23.0, 1.4, 19.0))
	await _shot("7b_first_person_north", 0.6)
	await _look(Vector2(23.0, 25.2), Vector3(23.2, 1.2, 27.0))
	await _shot("7c_sliding_door_open", 0.8)
	await _look(Vector2(23.0, 20.0), Vector3(21.0, 1.0, 27.0))
	game.tool.set_build_mode(true)
	game._hud.bar.press_tab(BuildBar.Tab.STRUCTURE, true)
	await _shot("7d_first_person_menu", 0.3)
	game.tool.set_build_mode(false)
	game.set_overhead(true)
	await _wait(0.5)


func _walls(from: Vector2i, to: Vector2i, id: StringName) -> void:
	game.world.build.place_walls(0, 0, Builder.line_edges(from, to), id)


func _openings(list: Array) -> void:
	for entry: Array in list:
		var check := game.world.build.place_opening_type(0, 0, Vector3i(entry[0], entry[1], entry[2]), entry[3])
		if not check.ok:
			print("shot opening %s refused: %s" % [entry, check.reason])


func _wall_view(value: GridView.WallView) -> void:
	for view: GridView in game._views:
		view.set_wall_view(value)


func _world_point(x: float, y: float, height: float) -> Vector3:
	return game.target.grid().get_transform() * Vector3(x, height, y)


## Stands the player on a spot, in grid cells, looking at a point (x, height, y).
func _look(from: Vector2, at: Vector3) -> void:
	var player := game.player
	var spot := _world_point(from.x, from.y, 0.02)
	player.teleport(spot, 0.0)
	await _wait(0.2)
	var offset := _world_point(at.x, at.z, at.y) - player.camera.global_position
	player.teleport(spot, atan2(-offset.x, -offset.z))
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	var per_count := deg_to_rad(player.sensitivity * player.sensitivity_scale * 0.05)
	player.look(Vector2(0.0, -pitch / per_count))


## Aims the build tool at a floor position given in grid cells.
func _point_at(cell: Vector2) -> void:
	var world_point := _world_point(cell.x, cell.y, game.target.base())
	game.aim_override = game.overhead.camera.unproject_position(world_point)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(shot_name: String, settle: float = 0.4) -> void:
	await _wait(settle)
	await RenderingServer.frame_post_draw
	var path := folder.path_join(shot_name + ".png")
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("shot %s: %s" % [path, error_string(error)])
