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
	await _shop_shots()
	game.set_overhead(true)
	await _shot("2_overhead_cutaway", 0.6)
	await _menu_shots()
	# A room dragged off the edge of the lot.
	game.tool.select_tool(BuildTool.Tool.ROOM)
	_point_at(Vector2(28.0, 27.0))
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


## The starting shop from above, and a drag with its size shown.
func _shop_shots() -> void:
	game.set_overhead(true)
	var middle := _world_point(24.0, 23.5, 0.0)
	game.overhead.frame_on(middle, 16.0, 0.0, 90.0)
	await _shot("1b_shop_straight_down", 0.6)
	game.overhead.frame_on(middle, 15.0, deg_to_rad(30.0), 50.0)
	await _shot("1c_shop_angle", 0.6)
	game.tool.set_build_mode(true)
	game.overhead.frame_on(middle, 17.0)
	await _wait(0.5)
	await _shot("1d_land_near", 0.2)
	game.overhead.frame_on(middle, 45.0)
	await _shot("1e_land_far", 0.6)
	game.overhead.frame_on(middle, 17.0)
	game.tool.select_tool(BuildTool.Tool.ROOM)
	await _wait(0.5)
	_point_at(Vector2(19.0, 26.5))
	await _wait(0.1)
	Input.action_press(&"primary")
	game.tool.press()
	_point_at(Vector2(21.9, 29.9))
	await _shot("1f_room_drag", 0.3)
	game.tool.cancel()
	Input.action_release(&"primary")
	game.tool.select_furniture(&"dry_shelf")
	_point_at(Vector2(20.0, 27.0))
	await _wait(0.1)
	Input.action_press(&"primary")
	game.tool.press()
	_point_at(Vector2(26.0, 27.0))
	await _shot("1g_shelf_row", 0.3)
	game.tool.cancel()
	Input.action_release(&"primary")
	_shelf_backs()
	game.tool.set_build_mode(false)
	game.aim_override = null
	game.overhead.frame_on(_world_point(20.5, 27.5, 0.0), 7.0, deg_to_rad(20.0), 50.0)
	await _shot("1h_shelves_close", 0.6)
	game.world.build.bulldoze(0, 0, _cells(19, 26.5, 8, 2.5))
	game.set_overhead(false)
	await _wait(0.4)


## Every half meter deep piece, two of them back to back.
func _shelf_backs() -> void:
	game.world.money.earn(1000000, &"shots")
	var ids: Array[StringName] = [&"dry_shelf", &"toy_shelf", &"shoe_wall", &"tool_wall", &"storage_rack",
			&"magazine_stand"]
	for i: int in ids.size():
		var at := _corner(Vector2(19.0 + (i % 3) * 2.5, 27.0 + (i / 3) * 1.0))
		game.world.build.place_object(0, 0, ids[i], at, 0)
	game.world.build.place_object(0, 0, &"dry_shelf", _corner(Vector2(19.0, 26.5)), 2)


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
	displays.filter.size = Vector2i(4, 1)
	displays.filter.affordable = true
	displays.sort_button(ListFilter.Sort.NAME).pressed.emit()
	await _shot("3e_menu_filtered", 0.2)
	displays.filter.size = ListFilter.ANY
	displays.filter.affordable = false
	displays.sort_button(ListFilter.Sort.PRICE).pressed.emit()
	bar.press_tab(BuildBar.Tab.EQUIPMENT, true)
	await _shot("3f_menu_equipment", 0.2)
	bar.close_menu()


## One room with every wall, floor, door and window. Places are in meters.
func _showroom_shots() -> void:
	var world := game.world
	var build := world.build
	game.player.teleport(_world_point(16.0, 16.0, 0.0), 0.0)
	await _wait(0.1)
	world.money.earn(10000000, &"shots")
	build.bulldoze(0, 0, _cells(18, 18, 12, 12))
	var floors: Array[StringName] = [&"tile_floor", &"wood_floor", &"carpet_floor", &"concrete_floor", &"checker_floor"]
	for i: int in floors.size():
		build.place_floor(0, 0, _cells(19 + i * 2, 19, 2, 8), floors[i])
	var walls: Array[StringName] = [&"plaster_wall", &"brick_wall", &"wood_wall", &"metal_wall", &"glass_wall"]
	for i: int in walls.size():
		_walls(Vector2(19 + i * 2, 19), Vector2(21 + i * 2, 19), walls[i])
	_walls(Vector2(19, 19), Vector2(19, 23), &"brick_wall")
	_walls(Vector2(19, 23), Vector2(19, 27), &"wood_wall")
	_walls(Vector2(29, 19), Vector2(29, 23), &"metal_wall")
	_walls(Vector2(29, 23), Vector2(29, 27), &"glass_wall")
	_walls(Vector2(19, 27), Vector2(29, 27), &"plaster_wall")
	_walls(Vector2(20, 23), Vector2(24, 23), &"half_wall")
	_walls(Vector2(26, 21), Vector2(26, 25), &"glass_wall")
	_openings([[19, 27, 0, &"door"], [20, 27, 0, &"double_door"], [22.5, 27, 0, &"sliding_door"],
			[24.5, 27, 0, &"staff_door"], [25.5, 27, 0, &"window"], [26.5, 27, 0, &"shop_window"],
			[20.5, 19, 0, &"window"], [23, 19, 0, &"shop_window"], [27, 19, 0, &"sliding_door"],
			[19, 20.5, 1, &"staff_door"], [19, 24, 1, &"double_door"], [29, 20, 1, &"door"],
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


static func _cells(x: float, y: float, width: float, depth: float) -> Rect2i:
	return Rect2i(_corner(Vector2(x, y)), _corner(Vector2(width, depth)))


static func _corner(meters: Vector2) -> Vector2i:
	return Vector2i((meters / BuildGrid.CELL).round())


func _walls(from: Vector2, to: Vector2, id: StringName) -> void:
	game.world.build.place_walls(0, 0, Builder.line_edges(_corner(from), _corner(to)), id)


## Each entry is where the opening starts in meters, its side and its type.
func _openings(list: Array) -> void:
	for entry: Array in list:
		var at := _corner(Vector2(entry[0], entry[1]))
		var check := game.world.build.place_opening_type(0, 0, Vector3i(at.x, at.y, entry[2]), entry[3])
		if not check.ok:
			print("shot opening %s refused: %s" % [entry, check.reason])


func _wall_view(value: GridView.WallView) -> void:
	for view: GridView in game._views:
		view.set_wall_view(value)


func _world_point(x: float, y: float, height: float) -> Vector3:
	return game.target.grid().get_transform() * Vector3(x, height, y)


## Stands the player on a spot, in grid meters, looking at a point (x, height, y).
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


## Aims the build tool at a floor position given in grid meters.
func _point_at(meters: Vector2) -> void:
	var world_point := _world_point(meters.x, meters.y, game.target.base())
	game.aim_override = game.overhead.camera.unproject_position(world_point)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(shot_name: String, settle: float = 0.4) -> void:
	await _wait(settle)
	await RenderingServer.frame_post_draw
	var path := folder.path_join(shot_name + ".png")
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("shot %s: %s" % [path, error_string(error)])
