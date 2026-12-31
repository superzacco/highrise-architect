extends Node
## Headless checks of building controls, run on the real game scene:
##   godot --headless --fixed-fps 60 --path . res://tools/build_tool_test.tscn
## Prints PASS or FAIL per check and exits with code 1 if any failed.

const GAME := preload("res://view/game.tscn")

var _game: GameRoot
var _tool: BuildTool
var _world: World
var _grid: BuildGrid
var _screen := Vector2.ZERO
var _failures := 0


func _ready() -> void:
	# A script error stops a test without returning; don't leave the run hanging.
	get_tree().create_timer(120.0, true, false, true).timeout.connect(get_tree().quit.bind(1))
	_remove_settings()
	_game = GAME.instantiate()
	_game.settings_path = _settings_file()
	add_child(_game)
	_tool = _game.tool
	_world = _game.world
	_grid = _world.grids[0]
	await _frames(5)
	await _test_owner_spot()
	await _test_pick_up_overhead()
	await _test_pick_up_first_person()
	await _test_aim_without_floor()
	await _test_bulldoze()
	await _test_cancelled_drags()
	await _test_money()
	await _test_already_there()
	await _test_redraws()
	await _test_far_border()
	await _test_tab_keys()
	await _test_menu_hover()
	await _test_menu_layout()
	_test_sort_and_filter()
	await _test_wide_openings()
	await _test_swaps()
	await _test_half_and_glass()
	await _test_sliding_to_fit()
	await _test_hover_never_changes_keys()
	await _test_resting_cursor()
	await _test_camera_drags()
	await _test_split_openings()
	await _test_redraw_matches_fresh()
	await _test_double_click()
	await _test_bar_area()
	await _test_right_click_on_bar()
	await _test_no_pop_after_drag_or_pause()
	await _test_tab_click_and_replaces()
	await _test_options()
	_remove_settings()
	print("%d failed" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _test_owner_spot() -> void:
	_game.player.teleport(_at(22.5, 27.5), 0.0)
	await _physics(3)
	var check := _world.build.check_place_object(0, 0, &"bargain_bin", Vector2i(22, 27), 0)
	_check("building on the player is refused", not check.ok and check.reason == Builder.IN_THE_WAY_YOURSELF)
	await _overhead()
	_tool.select_furniture(&"bargain_bin")
	await _move(_screen_of(22.5, 0.0, 27.5))
	_check("the preview says why", _tool.tip == Builder.IN_THE_WAY_YOURSELF and not _tool.tip_ok)
	_game.player.teleport(_at(22.5, 22.5), PI)
	await _physics(3)
	await _move(_screen_of(22.5, 0.0, 27.5))
	_check("free again once the player leaves", _tool.tip_ok)
	_tool.set_build_mode(false)


func _test_pick_up_overhead() -> void:
	var till := _grid.get_object_at(0, Vector2i(25, 24))
	var home := _grid.get_object(till).cell
	var top := _screen_of(25.5, 1.0, 24.5)
	await _click(top)
	_check("clicking the top of the till picks it up", _tool.held_object == till)
	await _click(top)
	_check("clicking again without moving leaves it in place", _tool.held_object == -1
			and _grid.get_object(till).cell == home)
	await _click(top)
	await _move(top + Vector2(3, 2))
	await _click(top + Vector2(3, 2))
	_check("a few pixels of wobble don't move it", _grid.get_object(till).cell == home)

	await _click(top)
	for i: int in 4:
		_tool.rotate_item()
	await _frames(2)
	await _click(top)
	_check("four rotations bring it back", _grid.get_object(till).cell == home
			and _grid.get_object(till).rotation == 0)

	await _click(top)
	var shifted := _screen_of(23.5, 1.0, 24.5)
	await _move(shifted)
	await _click(shifted)
	var moved := _grid.get_object(till).cell - home
	_check("moving the aim two cells moves it two cells (got %s)" % moved, absi(moved.x + 2) == 0 and moved.y == 0)
	_world.build.move_object(0, till, 0, home, 0)


func _test_pick_up_first_person() -> void:
	await _first_person()
	_tool.set_build_mode(true)
	var till := _grid.get_object_at(0, Vector2i(25, 24))
	var home := _grid.get_object(till).cell
	await _stand(25.0, 22.6, Vector3(25.6, 1.0, 24.5))
	await _click(_eye_center())
	_check("first person: picks up the till", _tool.held_object == till)
	await _click(_eye_center())
	_check("first person: putting it straight down leaves it", _tool.held_object == -1
			and _grid.get_object(till).cell == home)

	# A tall fridge looked at from level height: the ray never reaches the floor.
	var fridge := _world.build.place_object(0, 0, &"drinks_fridge", Vector2i(21, 28), 0).object_id
	await _stand(21.5, 26.6, Vector3(21.5, 1.8, 28.5))
	await _click(_eye_center())
	_check("first person, level gaze: picks up the fridge", _tool.held_object == fridge)
	await _click(_eye_center())
	_check("and putting it straight down leaves it", _tool.held_object == -1
			and _grid.get_object(fridge).cell == Vector2i(21, 28))
	_world.build.remove_object(0, fridge)
	_tool.set_build_mode(false)


func _test_aim_without_floor() -> void:
	var fridge := _world.build.place_object(0, 0, &"drinks_fridge", Vector2i(21, 28), 0).object_id
	for height: float in [1.66, 2.05]:
		await _stand(21.5, 26.6, Vector3(21.5, height, 28.0))
		var aim := _game.target.aim(_game.player.camera, _eye_center())
		_check("aiming %s at furniture with nothing behind finds it" % ("level" if height < 2.0 else "up"),
				aim != null and aim.object_id == fridge)
	_world.build.remove_object(0, fridge)


func _test_bulldoze() -> void:
	await _overhead()
	var walls := _count_edges()
	# Press on the shelf, wobble across a cell line, release.
	var shelf := _grid.get_object_at(0, Vector2i(24, 19))
	_tool.select_tool(BuildTool.Tool.BULLDOZE)
	var on_shelf := _screen_of(24.98, 1.8, 19.6)
	await _down(on_shelf)
	await _move(on_shelf + Vector2(7, 0))
	_check("wobbling on a shelf still previews selling it", _tool.tip.begins_with("Sell"))
	await _up(on_shelf + Vector2(7, 0))
	_check("and sells only the shelf", _grid.get_object(shelf) == null and _count_edges() == walls)

	# Press on bare floor just short of a cell line, release just past it.
	var near_line := _screen_of(26.97, 0.0, 22.5)
	var floors := _count_floors()
	await _down(near_line)
	await _move(near_line + Vector2(6, 0))
	_check("a click near a cell line previews one cell", _tool.tip.begins_with("Bulldoze 1 x 1"))
	await _up(near_line + Vector2(6, 0))
	_check("and removes one cell", _count_floors() == floors - 1)

	# Released far off, but still on the same object.
	var till := _grid.get_object_at(0, Vector2i(25, 24))
	walls = _count_edges()
	await _down(_screen_of(25.2, 1.0, 24.5))
	await _move(_screen_of(26.8, 1.0, 24.5))
	await _up(_screen_of(26.8, 1.0, 24.5))
	_check("releasing on the same object acts only on it", _grid.get_object(till) == null and _count_edges() == walls)

	# A drag marks exactly the walls the sim will remove, border ones included.
	var area := Rect2i(19, 19, 3, 3)
	var expected: Array[Vector3i] = []
	var edges := Edges.border(area)
	edges.append_array(Edges.inside(area))
	for edge: Vector3i in edges:
		if _grid.get_edge(0, edge) != BuildGrid.EdgeKind.NONE:
			expected.append(edge)
	await _down(_screen_of(19.5, 0.0, 19.5))
	await _move(_screen_of(21.5, 0.0, 21.5))
	var marked := _tool.preview.marked_edges.duplicate()
	marked.sort()
	expected.sort()
	_check("bulldoze preview marks all %d walls it removes" % expected.size(), marked == expected and not expected.is_empty())
	walls = _count_edges()
	await _up(_screen_of(21.5, 0.0, 21.5))
	_check("and removes that many", walls - _count_edges() == expected.size())
	_tool.set_build_mode(false)


func _test_cancelled_drags() -> void:
	_tool.select_tool(BuildTool.Tool.ROOM)
	var from := _screen_of(19.5, 0.0, 27.5)
	var to := _screen_of(21.5, 0.0, 28.5)
	var money := _world.money.balance
	var walls := _count_edges()

	await _down(from)
	await _move(to)
	_tool.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check("losing focus drops the drag", not _tool.is_dragging())
	await _up(to)

	await _down(from)
	await _move(to)
	Input.action_release(&"primary")
	await _frames(2)
	_check("a button that is up without a release event drops the drag", not _tool.is_dragging())

	await _down(from)
	await _move(to)
	_game.set_overhead(false)
	_check("switching views drops the drag", not _tool.is_dragging())
	await _up(to)
	await _overhead()

	await _down(from)
	await _move(to)
	_game._open_menu()
	_check("opening the menu drops the drag", not _tool.is_dragging())
	await _up(to)
	_game._close_menu()
	_check("none of those built anything", _world.money.balance == money and _count_edges() == walls)
	_tool.set_build_mode(false)


func _test_money() -> void:
	_world.money.pay(_world.money.balance - 12000, &"test")
	_tool.select_tool(BuildTool.Tool.ROOM)
	await _down(_screen_of(19.5, 0.0, 26.5))
	await _move(_screen_of(23.5, 0.0, 29.5))
	_check("too dear shows price and what you have: %s" % _tool.tip,
			_tool.tip.contains("$") and _tool.tip.contains("(you have $120)") and not _tool.tip_ok)
	_tool.cancel()
	await _up(_screen)

	_world.money.earn(200000, &"test")
	await _frames(3)
	_tool.select_furniture(&"impulse_rack")
	await _down(_screen_of(19.5, 0.0, 28.5))
	await _move(_screen_of(24.5, 0.0, 28.5))
	await _up(_screen)
	await _frames(2)
	_check("a row of six shows one total (%s)" % _game._hud._delta_label.text,
			_game._hud._delta_label.text == "-$480")
	_tool.set_build_mode(false)


func _test_already_there() -> void:
	_tool.select_structure(&"door")
	# The shop's street door.
	await _move(_screen_of(24.5, 0.0, 26.0))
	_check("door on a door: %s" % _tool.tip, _tool.tip == "Already a Door" and _tool.tip_neutral)
	_tool.select_structure(&"plaster_wall")
	await _down(_screen_of(23.0, 0.0, 26.0))
	await _move(_screen_of(27.0, 0.0, 26.0))
	_check("wall where walls are: %s" % _tool.tip, _tool.tip == "Already Plaster Wall" and _tool.tip_neutral)
	await _up(_screen)
	_tool.set_build_mode(false)


func _test_redraws() -> void:
	var view := _game._views[0]
	await _frames(2)
	var before := view.rebuilds
	view.set_hidden_object(_grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size))[0].id)
	await _frames(2)
	_check("carrying redraws one chunk's furniture (%d parts)" % (view.rebuilds - before), view.rebuilds - before == 1)
	view.set_hidden_object(-1)
	await _frames(2)
	before = view.rebuilds
	await _first_person()
	await _overhead()
	_game.overhead.frame_on(_game.lot_center(), 22.0, 2.0)
	await _frames(3)
	_check("switching views and orbiting rebuild nothing", view.rebuilds == before)


func _test_far_border() -> void:
	var small := BuildGrid.new(99, Vector2i(16, 16))
	small.write_wall(0, Vector3i(16, 3, Edges.WEST), BuildGrid.EdgeKind.WALL, 0)
	var view := GridView.new()
	add_child(view)
	view.setup(small, _world.defs, WallMeshes.new(_world.structures), ObjectMeshes.new())
	await _frames(2)
	var drawn := 0
	for node: Node in view.find_children("*", "MultiMeshInstance3D", true, false):
		var instance := node as MultiMeshInstance3D
		if instance.visible:
			drawn += instance.multimesh.instance_count
	_check("a wall on the grid's far border is drawn (%d pieces)" % drawn, drawn == 3)
	view.queue_free()


func _test_options() -> void:
	var path := _settings_file()
	var menu := _game._hud._pause_menu
	var slider := menu._slider
	_game._open_menu()
	await _frames(3)
	_check("the slider starts at 1.00", menu._value_label.text == "1.00" and _game.player.sensitivity_scale == 1.0)
	_check("the slider is a big target (%s)" % slider.size, slider.size.x >= 260.0 and slider.size.y >= 32.0)
	_check("the slider takes no keyboard focus", slider.focus_mode == Control.FOCUS_NONE)

	var area := slider.get_global_rect()
	await _click_at(area.get_center(), MOUSE_BUTTON_WHEEL_UP)
	_check("wheel up steps it (%s)" % menu._value_label.text, menu._value_label.text == "1.05"
			and is_equal_approx(_game.player.sensitivity_scale, 1.05))
	await _click_at(area.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
	_check("wheel down steps it back", menu._value_label.text == "1.00")
	# Near the bottom edge, well below the track itself.
	await _click_at(area.end - Vector2(3, 3), MOUSE_BUTTON_LEFT)
	_check("clicking the end of the slider gives 4.00 (%s)" % menu._value_label.text,
			menu._value_label.text == "4.00" and is_equal_approx(_game.player.sensitivity_scale, 4.0))
	_check("nothing is written while the menu is open", not FileAccess.file_exists(path))
	_game._close_menu()
	var saved := UserSettings.new(path)
	saved.load_file()
	_check("closing the menu saves it", is_equal_approx(saved.mouse_sensitivity, 4.0))

	# Esc in the middle of a drag: the button comes up with the menu already gone.
	_game._open_menu()
	await _frames(2)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = area.end - Vector2(3, 3)
	press.global_position = press.position
	get_viewport().push_input(press, true)
	_game._close_menu()
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	get_viewport().push_input(release, true)
	_game._open_menu()
	await _frames(2)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(area.position.x + 3.0, area.get_center().y)
	motion.global_position = motion.position
	get_viewport().push_input(motion, true)
	await _frames(2)
	_check("hovering after reopening changes nothing", menu._value_label.text == "4.00")
	_game._close_menu()

	var fresh: GameRoot = GAME.instantiate()
	fresh.settings_path = path
	add_child(fresh)
	_check("a new game loads it", is_equal_approx(fresh.player.sensitivity_scale, 4.0)
			and fresh._hud._pause_menu._value_label.text == "4.00")
	fresh._on_sensitivity_changed(2.0)
	remove_child(fresh)
	fresh.free()
	saved = UserSettings.new(path)
	saved.load_file()
	_check("leaving the game saves it", is_equal_approx(saved.mouse_sensitivity, 2.0))

	_check("no file gives the default", _loaded(null) == 1.0)
	_check("a damaged file gives the default", _loaded("[input\nmouse_sensitivity=%{") == 1.0)
	for bad: String in ["\"fast\"", "0", "-3.0", "900", "nan", "inf", "[2.0]"]:
		_check("a saved value of %s gives the default" % bad, _loaded("[input]\nmouse_sensitivity=%s\n" % bad) == 1.0)
	_check("a saved value of 2.5 is used", is_equal_approx(_loaded("[input]\nmouse_sensitivity=2.5\n"), 2.5))


## The sensitivity read from a file holding this text, or from no file for null.
func _loaded(text: Variant) -> float:
	_remove_settings()
	if text != null:
		FileAccess.open(_settings_file(), FileAccess.WRITE).store_string(text)
	var settings := UserSettings.new(_settings_file())
	settings.load_file()
	return settings.mouse_sensitivity


func _settings_file() -> String:
	return "user://test_settings_%d.cfg" % OS.get_process_id()


func _remove_settings() -> void:
	if FileAccess.file_exists(_settings_file()):
		DirAccess.remove_absolute(_settings_file())


func _test_tab_keys() -> void:
	_world.money.earn(500000, &"test")
	await _overhead()
	var bar := _game._hud.bar
	bar.set_process(false)
	await _key(KEY_B)
	await _key(KEY_2)
	_check("2 opens Structure and arms a plaster wall", bar.open_tab == BuildBar.Tab.STRUCTURE and bar.pinned
			and _tool.tool == BuildTool.Tool.STRUCTURE and _tool.structure_id == &"plaster_wall")
	await _key(KEY_2)
	_check("2 again steps to floors", bar.menu(BuildBar.Tab.STRUCTURE).section == 1 and _tool.structure_id == &"tile_floor")
	await _key(KEY_2)
	_check("then doors", _tool.structure_id == &"door")
	await _key(KEY_2)
	_check("then windows", _tool.structure_id == &"window")
	await _key(KEY_2)
	_check("and around to walls", _tool.structure_id == &"plaster_wall")
	await _key(KEY_3)
	_check("3 opens Displays with the item used last", bar.open_tab == BuildBar.Tab.DISPLAYS
			and _tool.tool == BuildTool.Tool.FURNITURE and _tool.def_id == &"impulse_rack")
	await _key(KEY_3)
	_check("3 again steps to food and drink", bar.menu(BuildBar.Tab.DISPLAYS).section == 1
			and _world.defs[_tool.def_id].group == &"food_drink")
	await _key(KEY_1)
	_check("1 arms rooms with no menu", _tool.tool == BuildTool.Tool.ROOM and bar.open_tab == -1)
	await _key(KEY_5)
	_check("5 arms bulldoze with no menu", _tool.tool == BuildTool.Tool.BULLDOZE and bar.open_tab == -1)
	await _key(KEY_4)
	await _key(KEY_4)
	_check("4 arms equipment, and again changes nothing", _tool.tool == BuildTool.Tool.FURNITURE
			and _world.defs[_tool.def_id].category == &"equipment" and bar.open_tab == BuildBar.Tab.EQUIPMENT)

	# Picking a card closes the menu; the tab remembers it.
	await _key(KEY_2)
	var walls := bar.menu(BuildBar.Tab.STRUCTURE)
	await _frames(2)
	await _click_at(walls.card(&"brick_wall").get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	_check("clicking a card arms it and closes the menu", _tool.structure_id == &"brick_wall" and bar.open_tab == -1)
	await _key(KEY_5)
	await _key(KEY_2)
	_check("2 comes back to the wall used last", _tool.structure_id == &"brick_wall")

	# 2 and drag builds, without touching the menu.
	var count := _count_edges()
	_check("menu is up before the drag", _tool.menu_open)
	await _down(_screen_of(19.0, 0.0, 28.0))
	_check("a press in the world closes it", bar.open_tab == -1 and _tool.is_dragging())
	await _move(_screen_of(22.0, 0.0, 28.0))
	await _up(_screen)
	_check("and the drag builds 3 brick walls", _count_edges() == count + 3
			and _grid.get_wall_id(0, Vector3i(19, 28, 0)) == &"brick_wall")

	await _key(KEY_2)
	_tool.cancel()
	_check("right click closes the menu first", bar.open_tab == -1 and _tool.tool == BuildTool.Tool.STRUCTURE)
	await _key(KEY_2)
	await _key(KEY_ESCAPE)
	_check("Esc closes the menu", bar.open_tab == -1 and _tool.tool == BuildTool.Tool.STRUCTURE)
	await _key(KEY_ESCAPE)
	_check("then puts the tool away", _tool.tool == BuildTool.Tool.NONE and _tool.build_mode)
	await _key(KEY_ESCAPE)
	_check("then leaves build mode", not _tool.build_mode)

	# First person: an open menu frees the mouse, and a click outside it builds.
	await _first_person()
	await _key(KEY_B)
	await _key(KEY_2)
	await _frames(2)
	_check("first person: the menu is open", _tool.menu_open)
	await _stand(20.5, 27.0, Vector3(20.5, 0.0, 29.0))
	await _down(_eye_center())
	_check("first person: a click closes it and starts building", not _tool.menu_open and _tool.is_dragging())
	await _up(_eye_center())
	_tool.set_build_mode(false)
	bar.set_process(true)


func _test_menu_hover() -> void:
	await _overhead()
	var bar := _game._hud.bar
	bar.set_process(false)
	_tool.set_build_mode(true)
	await _frames(3)
	var away := Vector2(600, 60)
	var structure := bar.tab_button(BuildBar.Tab.STRUCTURE).get_global_rect().get_center()
	var displays := bar.tab_button(BuildBar.Tab.DISPLAYS).get_global_rect().get_center()
	bar.update_hover(away, 0.1)
	bar.update_hover(structure, 0.01)
	_check("hovering a tab opens its menu, unpinned", bar.open_tab == BuildBar.Tab.STRUCTURE and not bar.pinned)
	_check("and arms nothing", _tool.tool == BuildTool.Tool.NONE)
	await _frames(2)
	var menu := bar.menu(BuildBar.Tab.STRUCTURE)
	_check("the menu touches the tabs", bar.tab_button(1).get_global_rect().position.y - menu.get_global_rect().end.y <= 3.0)

	bar.update_hover(away, 0.2)
	_check("it outlasts a short slip", bar.open_tab == BuildBar.Tab.STRUCTURE)
	bar.update_hover(menu.get_global_rect().get_center(), 0.1)
	bar.update_hover(away, 0.2)
	_check("coming back restarts the grace time", bar.open_tab == BuildBar.Tab.STRUCTURE)
	bar.update_hover(away, 0.2)
	_check("and then it closes", bar.open_tab == -1)

	# A slanted path that clips the next tab on the way up to a card.
	bar.update_hover(structure, 0.01)
	bar.update_hover(displays, 0.05)
	bar.update_hover(menu.get_global_rect().get_center(), 0.3)
	_check("brushing another tab keeps the menu", bar.open_tab == BuildBar.Tab.STRUCTURE)
	bar.update_hover(displays, 0.1)
	bar.update_hover(displays, 0.1)
	_check("resting on another tab switches to it", bar.open_tab == BuildBar.Tab.DISPLAYS)

	await _frames(2)
	menu = bar.menu(BuildBar.Tab.DISPLAYS)
	var rect := menu.get_global_rect()
	var home := menu.section_button(3).get_global_rect().get_center()
	bar.update_hover(home, 0.01)
	bar.update_hover(home, 0.1)
	await _frames(2)
	_check("hovering a sub-tab switches to it", menu.section == 3 and menu.get_global_rect() == rect)

	await _click_at(menu.sort_button(ListFilter.Sort.NAME).get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	bar.update_hover(away, 1.0)
	_check("clicking inside keeps it open", bar.open_tab == BuildBar.Tab.DISPLAYS and bar.pinned)
	_tool.cancel()
	bar.update_hover(displays, 0.01)
	bar.update_hover(displays, 0.5)
	_check("hovering opens it again after arriving anew", bar.open_tab == BuildBar.Tab.DISPLAYS)
	_tool.cancel()
	bar.update_hover(displays, 0.5)
	_check("a dismissed menu stays away under a resting cursor", bar.open_tab == -1)
	await _click_at(menu.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	menu.filter.sort = ListFilter.Sort.PRICE
	menu.show_section(0)
	_tool.set_build_mode(false)
	bar.set_process(true)


## Today's content fits at the base window size without scrolling, and leaves the middle clear.
func _test_menu_layout() -> void:
	var bar := _game._hud.bar
	bar.set_process(false)
	_tool.set_build_mode(true)
	var view := get_viewport().get_visible_rect().size
	for tab: int in [BuildBar.Tab.STRUCTURE, BuildBar.Tab.DISPLAYS, BuildBar.Tab.EQUIPMENT]:
		bar.press_tab(tab, false)
		var menu := bar.menu(tab)
		for section: int in menu.sections.size():
			menu.show_section(section)
			await _frames(2)
			var rect := menu.get_global_rect()
			var name := "%s / %s" % [BuildBar.TITLES[tab], menu.sections[section].title]
			_check("%s is on screen and below the middle %s" % [name, rect],
					rect.position.x >= 0.0 and rect.end.x <= view.x and rect.position.y > view.y * 0.5)
			var cards := 0
			var fit := true
			for id: StringName in menu.listed_ids():
				var card := menu.card(id)
				if card == null:
					continue
				cards += 1
				fit = fit and card.size.x >= 170.0 and card.size.y >= 56.0 and card.focus_mode == Control.FOCUS_NONE \
						and rect.grow(1.0).encloses(card.get_global_rect())
			_check("%s shows all %d cards at full size" % [name, menu.sections[section].items.size()],
					fit and cards == menu.sections[section].items.size())
		menu.show_section(0)
	_tool.set_build_mode(false)
	bar.set_process(true)


func _test_sort_and_filter() -> void:
	var items: Array[MenuItem] = [
		MenuItem.make(&"b", "Bravo", 200, Vector2i(2, 1), "", Color.WHITE),
		MenuItem.make(&"a", "Alpha", 300, Vector2i(1, 1), "", Color.WHITE),
		MenuItem.make(&"c", "Charlie", 100, Vector2i(2, 2), "", Color.WHITE),
	]
	var filter := ListFilter.new()
	_check("sorted by price", _ids(filter, items, 1000) == "c b a")
	filter.choose_sort(ListFilter.Sort.PRICE)
	_check("again turns it around", _ids(filter, items, 1000) == "a b c")
	filter.choose_sort(ListFilter.Sort.SIZE)
	_check("by size, smallest first", _ids(filter, items, 1000) == "a b c")
	filter.choose_sort(ListFilter.Sort.NAME)
	_check("by name", _ids(filter, items, 1000) == "a b c")
	filter.affordable = true
	_check("only what you can afford", _ids(filter, items, 200) == "b c")
	filter.size = Vector2i(2, 1)
	_check("only one size", _ids(filter, items, 1000) == "b")
	filter.size = Vector2i(9, 9)
	_check("a size the list doesn't have is ignored", _ids(filter, items, 1000) == "a b c")
	var bar := _game._hud.bar
	_check("each tab keeps its own", bar.menu(1).filter != bar.menu(2).filter)


func _ids(filter: ListFilter, items: Array[MenuItem], balance: int) -> String:
	var ids := PackedStringArray()
	for item: MenuItem in filter.arrange(items, balance):
		ids.append(item.id)
	return " ".join(ids)


func _test_wide_openings() -> void:
	await _overhead()
	var view := _game._views[0]
	# The shop's south wall runs along y = 26.
	await _frames(2)
	var posts := _posts(view)
	_tool.select_structure(&"double_door")
	await _move(_screen_of(27.0, 0.0, 26.05))
	_check("double door preview: %s" % _tool.tip, _tool.tip == "Double Door: $110" and _tool.tip_ok)
	await _click(_screen_of(27.0, 0.0, 26.05))
	var opening := _grid.get_opening(0, Vector3i(26, 26, 0))
	_check("it is centered on the aimed point", opening != null and opening.def_id == &"double_door"
			and opening.first == Vector3i(26, 26, 0) and opening.width == 2)
	await _move(_screen_of(27.0, 0.0, 26.05))
	_check("same again: %s" % _tool.tip, _tool.tip == "Already a Double Door" and _tool.tip_neutral)
	await _frames(2)
	_check("no post in the middle of it", _posts(view) == posts - 1)

	await _move(_screen_of(26.6, 0.0, 26.05))
	_tool.select_structure(&"sliding_door")
	await _click(_screen_of(27.0, 0.0, 26.05))
	_check("a sliding door replaces it", _grid.get_opening(0, Vector3i(27, 26, 0)).def_id == &"sliding_door")
	_game.player.teleport(_at(21.0, 21.0), 0.0)
	await _physics(3)
	await _seconds(0.5)
	_check("closed while nobody is near", view.door_openness(0, Vector3i(26, 26, 0)) == 0.0)
	_game.player.teleport(_at(27.0, 27.2), 0.0)
	await _physics(3)
	await _seconds(0.5)
	_check("opens when the player is near", view.door_openness(0, Vector3i(26, 26, 0)) == 1.0)
	_check("the doorway is two meters clear", not _blocked(26.3, 26.0, 1.0) and not _blocked(27.0, 26.0, 1.0)
			and not _blocked(27.7, 26.0, 1.0))
	_game.player.teleport(_at(21.0, 21.0), 0.0)
	await _physics(3)
	await _seconds(0.5)
	_check("and closes behind them", view.door_openness(0, Vector3i(26, 26, 0)) == 0.0)

	_tool.select_tool(BuildTool.Tool.BULLDOZE)
	await _move(_screen_of(27.7, 0.0, 26.0))
	_check("removing one half marks both", _tool.preview.marked_edges.has(Vector3i(26, 26, 0))
			and _tool.preview.marked_edges.has(Vector3i(27, 26, 0)))

	await _frames(2)
	posts = _posts(view)
	_tool.select_structure(&"shop_window")
	await _click(_screen_of(27.0, 0.0, 19.0))
	_check("shop window placed", _grid.get_opening(0, Vector3i(26, 19, 0)) != null)
	await _frames(2)
	_check("with no post in the middle", _posts(view) == posts - 1)
	_tool.set_build_mode(false)


func _test_swaps() -> void:
	await _overhead()
	_game.player.teleport(_at(23.0, 23.0), 0.0)
	await _physics(3)
	_tool.select_structure(&"wood_wall")
	var money := _world.money.balance
	await _down(_screen_of(23.0, 0.0, 26.0))
	await _move(_screen_of(27.0, 0.0, 26.0))
	_check("swapping walls shows a price: %s" % _tool.tip, _tool.tip.begins_with("Wood Panel Wall, 4 m:")
			and _tool.tip_ok and not _tool.tip_neutral)
	await _up(_screen)
	_check("swapped, keeping the door", _grid.get_wall_id(0, Vector3i(24, 26, 0)) == &"wood_wall"
			and _grid.get_opening(0, Vector3i(26, 26, 0)) != null and _world.money.balance != money)

	_tool.select_structure(&"half_wall")
	await _move(_screen_of(26.5, 0.0, 26.0))
	await _down(_screen)
	_check("a half wall can't take a door's place: %s" % _tool.tip,
			_tool.tip == Builder.NO_OPENINGS_HERE and _tool.tip_neutral)
	await _up(_screen)

	_tool.select_structure(&"carpet_floor")
	await _move(_screen_of(23.5, 0.0, 22.5))
	_check("swapping floor: %s" % _tool.tip, _tool.tip.begins_with("Carpet 1 x 1:") and _tool.tip_ok)
	await _click(_screen)
	_check("floor swapped", _grid.get_floor_id(0, Vector2i(23, 22)) == &"carpet_floor")

	# Rooms use whatever wall and floor were chosen last.
	_tool.select_structure(&"brick_wall")
	_tool.select_tool(BuildTool.Tool.ROOM)
	await _down(_screen_of(19.5, 0.0, 28.5))
	await _move(_screen_of(21.5, 0.0, 29.5))
	await _up(_screen)
	_check("a room takes the last wall and floor", _grid.get_wall_id(0, Vector3i(19, 30, 0)) == &"brick_wall"
			and _grid.get_floor_id(0, Vector2i(20, 29)) == &"carpet_floor")

	# C copies what is under the cursor.
	_tool.select_tool(BuildTool.Tool.NONE)
	await _move(_screen_of(20.0, 0.0, 30.0))
	_tool.copy()
	_check("C copies a wall", _tool.tool == BuildTool.Tool.STRUCTURE and _tool.structure_id == &"brick_wall")
	await _move(_screen_of(23.5, 0.0, 22.5))
	_tool.copy()
	_check("C copies a floor", _tool.structure_id == &"carpet_floor")
	await _move(_screen_of(27.0, 0.0, 26.05))
	_tool.copy()
	_check("C copies a door", _tool.structure_id == &"sliding_door")
	_tool.set_build_mode(false)


func _test_half_and_glass() -> void:
	await _overhead()
	_game.player.teleport(_at(22.5, 22.5), 0.0)
	await _physics(3)
	var view := _game._views[0]
	var half: Array[Vector3i] = [Vector3i(19, 27, 0)]
	var glass: Array[Vector3i] = [Vector3i(21, 27, 0)]
	_world.build.place_walls(0, 0, half, &"half_wall")
	_world.build.place_walls(0, 0, glass, &"glass_wall")
	_game.player.teleport(_at(20.5, 25.5), 0.0)
	await _physics(5)
	await _frames(2)
	view.set_wall_view(GridView.WallView.FULL)
	_check("a half wall stands 1 m", view.wall_height(0, half[0]) == 1.0)
	_check("and blocks up to there", _blocked(19.5, 27.0, 0.5) and not _blocked(19.5, 27.0, 1.3))
	_check("glass blocks walking", _blocked(21.5, 27.0, 0.5) and _blocked(21.5, 27.0, 2.0))
	view.set_wall_view(GridView.WallView.LOW)
	_check("cut away, it doesn't grow", view.wall_height(0, half[0]) == WallMeshes.LOW
			and view.wall_height(0, glass[0]) == WallMeshes.LOW)
	view.set_wall_view(GridView.WallView.AUTO)


func _test_sliding_to_fit() -> void:
	await _overhead()
	_game.player.teleport(_at(16.0, 16.0), 0.0)
	await _physics(3)
	_world.money.earn(1000000, &"test")
	_world.build.bulldoze(0, 0, Rect2i(18, 18, 12, 12))
	var view := _game._views[0]
	view.set_wall_view(GridView.WallView.LOW)
	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 22), Vector2i(26, 22)))
	await _frames(3)
	_tool.select_structure(&"double_door")

	await _aim_at(20.2, 22.05)
	_check("first end of a wall slides in: %s" % _tool.tip, _tool.tip_ok and _preview_first() == 20)
	await _aim_at(25.8, 22.05)
	_check("other end of a wall slides in: %s" % _tool.tip, _tool.tip_ok and _preview_first() == 24)

	# Resting on the middle of an edge, where the centered place changes.
	await _aim_at(22.45, 22.05)
	var seen: Array[int] = [_preview_first()]
	for x: float in [22.52, 22.48, 22.53, 22.47]:
		await _aim_at(x, 22.05)
		seen.append(_preview_first())
	_check("no flicker on a boundary %s" % [seen], seen.min() == seen.max())
	await _aim_at(22.75, 22.05)
	_check("moving on past it does move", _preview_first() == 22)

	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(23, 20), Vector2i(23, 22)))
	await _aim_at(23.1, 22.05)
	_check("beside a side wall, right of it: %s" % _tool.tip, _tool.tip_ok and _preview_first() == 23)
	await _aim_at(22.9, 22.05)
	_check("and left of it", _tool.tip_ok and _preview_first() == 21)
	seen = []
	for x: float in [22.97, 23.03, 22.96, 23.04]:
		await _aim_at(x, 22.05)
		seen.append(_preview_first())
	_check("no flicker at the side wall %s" % [seen], seen.min() == seen.max())

	# Short of money is no reason to move.
	var balance := _world.money.balance
	_world.money.pay(balance - 100, &"test")
	await _aim_at(24.9, 22.05)
	_check("too dear stays where aimed: %s" % _tool.tip, _preview_first() == 24 and _tool.tip.contains("(you have $1)"))
	_world.money.earn(balance - 100, &"test")

	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 24), Vector2i(22, 24)))
	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(22, 24), Vector2i(24, 24)), &"half_wall")
	await _aim_at(21.8, 24.05)
	_check("beside a half wall: %s" % _tool.tip, _tool.tip_ok and _preview_first() == 20)
	await _click(_screen)
	var opening := _grid.get_opening(0, Vector3i(21, 24, 0))
	_check("the click builds what was shown", opening != null and opening.first == Vector3i(20, 24, 0))

	var single: Array[Vector3i] = [Vector3i(27, 24, 0)]
	_world.build.place_walls(0, 0, single)
	await _aim_at(27.5, 24.05)
	_check("a wall 1 m long is still refused: %s" % _tool.tip, not _tool.tip_ok and _tool.tip == Builder.NEEDS_WALL)
	view.set_wall_view(GridView.WallView.AUTO)
	_tool.set_build_mode(false)


func _aim_at(x: float, y: float) -> void:
	await _move(_screen_of(x, 0.0, y))


## The first edge along x of the wall preview.
func _preview_first() -> int:
	var low := INF
	for transform: Transform3D in _tool.preview._transforms:
		low = minf(low, transform.origin.x)
	return floori(low)


const AWAY := Vector2(600, 60)


## A clean start for the menu tests: overhead, build mode, no menu, cursor off the bar.
func _fresh_bar() -> BuildBar:
	await _overhead()
	var bar := _game._hud.bar
	_tool.set_build_mode(false)
	_game.player.teleport(_at(16.0, 16.0), 0.0)
	await _physics(3)
	_world.money.earn(1000000, &"test")
	_tool.set_build_mode(true)
	await _hover(AWAY)
	return bar


## Moves the bar's idea of the cursor, and lets time pass.
func _hover(at: Vector2, frames: int = 15) -> void:
	_game._hud.bar.mouse_override = at
	await _frames(frames)


func _middle(control: Control) -> Vector2:
	return control.get_global_rect().get_center()


func _test_hover_never_changes_keys() -> void:
	var bar := await _fresh_bar()
	var menu := bar.menu(1)
	_tool.select_structure(&"brick_wall")
	await _frames(2)
	await _hover(_middle(bar.tab_button(1)))
	await _hover(_middle(menu.section_button(2)))
	_check("hovering a sub-tab shows it", menu.section == 2)
	await _hover(AWAY, 40)
	await _key(KEY_5)
	await _key(KEY_2)
	_check("after a glance at Doors, 2 still arms what was used (%s)" % _tool.structure_id,
			_tool.structure_id == &"brick_wall" and menu.section == 0)
	bar.close_menu()


func _test_resting_cursor() -> void:
	var bar := await _fresh_bar()
	var menu := bar.menu(1)
	_tool.select_structure(&"brick_wall")
	await _key(KEY_2)
	await _hover(_middle(menu.section_button(1)))
	var seen := PackedStringArray()
	var agree := true
	for i: int in 4:
		await _key(KEY_2)
		await _frames(10)
		seen.append(_tool.structure_id)
		agree = agree and menu.listed_ids().has(_tool.structure_id)
	var kinds: Array = []
	for id: String in seen:
		kinds.append(_world.structures[StringName(id)].kind)
	_check("a cursor resting on a sub-tab doesn't stop 2 stepping %s" % seen, kinds == [StructureDef.Kind.FLOOR,
			StructureDef.Kind.DOOR, StructureDef.Kind.WINDOW, StructureDef.Kind.WALL] and seen[3] == "brick_wall")
	_check("and the menu shows what is armed", agree)
	bar.close_menu()
	await _key(KEY_2)
	await _frames(20)
	_check("a menu opening under a still cursor ignores it", menu.section == 0)
	bar.close_menu()


func _test_camera_drags() -> void:
	var bar := await _fresh_bar()
	bar.mouse_override = null
	var tab := _middle(bar.tab_button(1))
	for button: MouseButton in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		var name := "right" if button == MOUSE_BUTTON_RIGHT else "middle"
		var mask := MOUSE_BUTTON_MASK_RIGHT if button == MOUSE_BUTTON_RIGHT else MOUSE_BUTTON_MASK_MIDDLE
		_game.overhead.frame_on(_game.lot_center(), 20.0, 0.0, 45.0)
		_motion(tab - Vector2(0, 150), Vector2.ZERO, 0)
		_mouse(button, true, tab - Vector2(0, 150))
		for i: int in 16:
			var at := tab - Vector2(0, 150 - i * 10.0)
			bar.mouse_override = at
			_motion(at, Vector2(0, 10), mask)
			await _frames(1)
		await _frames(15)
		_check("a %s drag onto the tabs opens no menu" % name, bar.open_tab == -1)
		bar.press_tab(1, false)
		await _frames(2)
		var before := [_game.overhead._yaw, _game.overhead._target]
		var over := _middle(bar.menu(1))
		bar.mouse_override = over
		for i: int in 8:
			_motion(over + Vector2(i * 12.0, 0.0), Vector2(12, 0), mask)
			await _frames(1)
		_check("a %s drag keeps going over a menu" % name, before != [_game.overhead._yaw, _game.overhead._target])
		_mouse(button, false, over)
		await _frames(2)
		_check("and ends on release over it", not _game.overhead._orbiting and not _game.overhead._panning)
		bar.close_menu()
		bar.mouse_override = null
		_motion(AWAY, Vector2.ZERO, 0)
	await _hover(AWAY)
	_game.overhead.frame_on(_game.lot_center(), 20.0)


func _wall_look() -> Dictionary:
	var view := _game._views[0]
	return _snapshot(view)


## What a view draws: how many of which mesh, per chunk and cutaway group.
func _snapshot(view: GridView) -> Dictionary:
	var out := {}
	for key: Vector3i in view._chunks:
		var chunk: GridView.Chunk = view._chunks[key]
		for node: Node in chunk.walls.get_children() + chunk.floors.get_children():
			var instance := node as MultiMeshInstance3D
			var entry := [key, instance.multimesh.mesh.get_instance_id(), instance.get_meta(&"mask", -1),
					instance.get_meta(&"low", false)]
			out[entry] = out.get(entry, 0) + instance.multimesh.instance_count
	return out


func _test_split_openings() -> void:
	await _fresh_bar()
	_world.build.bulldoze(0, 0, Rect2i(18, 18, 12, 12))
	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 22), Vector2i(26, 22)))
	_world.build.place_opening_type(0, 0, Vector3i(22, 22, 0), &"double_door")
	await _frames(3)
	var plain := _wall_look()
	var half: Array[Vector3i] = [Vector3i(23, 22, 0)]
	_world.build.place_walls(0, 0, half, &"brick_wall")
	await _frames(3)
	_check("swapping the wall around a door's second half shows", _wall_look() != plain)
	var view := _game._views[0]
	var door_depth := view._walls.opening(&"double_door", PackedStringArray(["plaster_wall", "plaster_wall"]), false).get_aabb().size.z
	_check("double door leaves stay at the wall line (%.2f m deep)" % door_depth, door_depth <= 0.24)


func _test_redraw_matches_fresh() -> void:
	await _fresh_bar()
	var view := _game._views[0]
	_world.build.bulldoze(0, 0, Rect2i(18, 18, 12, 12))
	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(22, 22), Vector2i(24, 22)))
	_world.build.place_opening_type(0, 0, Vector3i(22, 22, 0), &"double_door")
	await _frames(2)
	_world.build.place_floor(0, 0, Rect2i(22, 21, 1, 1))
	_check("floor behind a door at a chunk border redraws its post", await _differs_from_fresh(view) == false)

	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ids := _world.structures.keys()
	var bad := 0
	for step: int in 150:
		var x := rng.randi_range(19, 27)
		var y := rng.randi_range(19, 27)
		var def: StructureDef = _world.structures[ids[rng.randi() % ids.size()]]
		if rng.randi() % 6 == 0:
			_world.build.bulldoze(0, 0, Rect2i(x, y, rng.randi_range(1, 2), 1))
		elif def.kind == StructureDef.Kind.WALL:
			var to := Vector2i(x + rng.randi_range(0, 4), y + rng.randi_range(0, 3))
			_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(x, y), to), def.id)
		elif def.kind == StructureDef.Kind.FLOOR:
			_world.build.place_floor(0, 0, Rect2i(x, y, 1, 1), def.id)
		else:
			_world.build.place_opening_type(0, 0, Vector3i(x, y, rng.randi() % 2), def.id)
		if await _differs_from_fresh(view):
			bad += 1
			view.mark_all()
			await _frames(2)
	_check("150 random edits draw like a fresh view (%d differed)" % bad, bad == 0)


func _differs_from_fresh(view: GridView) -> bool:
	await _frames(1)
	var fresh := GridView.new()
	add_child(fresh)
	fresh.setup(_grid, _world.defs, view._walls, view._objects)
	await _frames(1)
	var differs := _snapshot(view) != _snapshot(fresh)
	remove_child(fresh)
	fresh.free()
	return differs


func _test_double_click() -> void:
	var bar := await _fresh_bar()
	_world.build.bulldoze(0, 0, Rect2i(18, 18, 12, 12))
	bar.mouse_override = null
	for pick: Array in [[1, &"half_wall"], [2, &"flower_stand"]]:
		_game.overhead.frame_on(_game.lot_center() + Vector3(0.0, 0.0, -5.0), 14.0)
		bar.press_tab(pick[0], false)
		bar.menu(pick[0]).show_section(0)
		await _frames(3)
		var at := _middle(bar.menu(pick[0]).card(pick[1]))
		_motion(at, Vector2.ZERO, 0)
		_game.aim_override = at
		var money := _world.money.balance
		for i: int in 2:
			_mouse(MOUSE_BUTTON_LEFT, true, at)
			await _frames(2)
			_mouse(MOUSE_BUTTON_LEFT, false, at)
			await _frames(2)
		_check("double-clicking a %s card picks it and buys nothing" % pick[1], bar.open_tab == -1
				and _world.money.balance == money)
		var elsewhere := at + Vector2(90.0, -30.0)
		_motion(elsewhere, Vector2.ZERO, 0)
		_game.aim_override = elsewhere
		await _frames(2)
		if pick[0] == 2:
			_mouse(MOUSE_BUTTON_LEFT, true, elsewhere)
			await _frames(2)
			_mouse(MOUSE_BUTTON_LEFT, false, elsewhere)
			await _frames(2)
			_check("a press elsewhere right after works at once", _world.money.balance < money)
	_motion(AWAY, Vector2.ZERO, 0)
	_game.aim_override = null
	_game.overhead.frame_on(_game.lot_center(), 20.0)

	# First person: the cursor is gone after a pick, so the second click is at the crosshair.
	await _first_person()
	_tool.set_build_mode(true)
	await _stand(22.5, 22.5, Vector3(22.5, 0.0, 24.5))
	_game.aim_override = null
	bar.press_tab(2, false)
	await _frames(3)
	var card := _middle(bar.menu(2).card(&"flower_stand"))
	var before := _world.money.balance
	_mouse(MOUSE_BUTTON_LEFT, true, card)
	await _frames(1)
	_mouse(MOUSE_BUTTON_LEFT, false, card)
	await _frames(2)
	_mouse(MOUSE_BUTTON_LEFT, true, _eye_center())
	await _frames(2)
	_mouse(MOUSE_BUTTON_LEFT, false, _eye_center())
	await _frames(2)
	_check("first person: the second click of a double-click buys nothing", _world.money.balance == before)
	_tool.set_build_mode(false)


func _test_bar_area() -> void:
	var bar := await _fresh_bar()
	bar.mouse_override = null
	for first_person: bool in [false, true]:
		if first_person:
			await _first_person()
			_tool.set_build_mode(true)
			await _stand(22.5, 22.5, Vector3(22.5, 0.0, 24.5))
		_game.aim_override = null
		_tool.select_structure(&"brick_wall")
		var view_name := "first person" if first_person else "overhead"
		bar.press_tab(2, false)
		await _frames(3)
		var left := bar.tab_button(1).get_global_rect()
		var right := bar.tab_button(2).get_global_rect()
		var spots: Array = [["between tabs", Vector2((left.end.x + right.position.x) * 0.5, left.get_center().y)],
				["between menu and tabs", Vector2(right.get_center().x, right.position.y - 1.0)]]
		for spot: Array in spots:
			if bar.open_tab == -1:
				bar.press_tab(2, false)
			await _frames(2)
			_motion(spot[1], Vector2.ZERO, 0)
			_mouse(MOUSE_BUTTON_LEFT, true, spot[1])
			await _frames(1)
			var built := _tool.is_dragging() or bar.open_tab == -1
			_mouse(MOUSE_BUTTON_LEFT, false, spot[1])
			await _frames(2)
			_check("%s: a click %s stays on the bar" % [view_name, spot[0]], not built)
		bar.close_menu()
		bar.mouse_override = AWAY
		await _frames(3)
		await _hover(_middle(bar.tab_button(2)))
		await _hover(spots[0][1], 40)
		_check("%s: hovering a gap keeps the menu" % view_name, bar.open_tab == 2)
		bar.close_menu()
		bar.mouse_override = null
		_motion(AWAY, Vector2.ZERO, 0)
	_tool.set_build_mode(false)


func _test_right_click_on_bar() -> void:
	var bar := await _fresh_bar()
	bar.mouse_override = null
	_tool.select_structure(&"brick_wall")
	for spot: String in ["a tab", "a card", "a sub-tab", "the sort buttons", "the menu's edge"]:
		bar.press_tab(1, false)
		if bar.open_tab == -1:
			bar.press_tab(1, false)
		await _frames(3)
		var menu := bar.menu(1)
		var at := _middle(bar.tab_button(1))
		match spot:
			"a card":
				at = _middle(menu.card(&"brick_wall"))
			"a sub-tab":
				at = _middle(menu.section_button(0))
			"the sort buttons":
				at = _middle(menu.sort_button(ListFilter.Sort.NAME))
			"the menu's edge":
				at = menu.get_global_rect().position + Vector2(2, 2)
		_motion(at, Vector2.ZERO, 0)
		_mouse(MOUSE_BUTTON_RIGHT, true, at)
		await _frames(2)
		_mouse(MOUSE_BUTTON_RIGHT, false, at)
		await _frames(2)
		_check("right-click on %s closes the menu only" % spot,
				bar.open_tab == -1 and _tool.tool == BuildTool.Tool.STRUCTURE)
		bar.close_menu()
	_motion(AWAY, Vector2.ZERO, 0)
	await _hover(AWAY)


func _test_no_pop_after_drag_or_pause() -> void:
	var bar := await _fresh_bar()
	_tool.select_structure(&"brick_wall")
	var tab := _middle(bar.tab_button(1))
	await _down(_screen_of(20.0, 0.0, 28.0))
	bar.mouse_override = tab
	await _move(tab)
	await _frames(5)
	await _up(tab)
	await _frames(20)
	_check("a drag ending over a tab pops nothing", bar.open_tab == -1)
	await _hover(tab + Vector2(6, 2))
	_check("nor does moving about on it", bar.open_tab == -1)
	await _hover(AWAY)
	await _hover(tab)
	_check("arriving anew does", bar.open_tab == 1)
	bar.close_menu()

	await _hover(AWAY)
	_game._open_menu()
	await _frames(2)
	await _hover(tab)
	_game._close_menu()
	await _frames(20)
	_check("closing the pause menu over a tab pops nothing", bar.open_tab == -1)
	await _hover(AWAY)
	_tool.set_build_mode(false)


func _test_tab_click_and_replaces() -> void:
	var bar := await _fresh_bar()
	await _hover(_middle(bar.tab_button(2)))
	await _click_at(_middle(bar.tab_button(2)), MOUSE_BUTTON_LEFT)
	_check("clicking a hovered menu's tab pins it", bar.open_tab == 2 and bar.pinned)
	await _click_at(_middle(bar.tab_button(2)), MOUSE_BUTTON_LEFT)
	_check("clicking it again closes it", bar.open_tab == -1)
	await _hover(AWAY)

	_world.build.bulldoze(0, 0, Rect2i(18, 18, 12, 12))
	_world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 22), Vector2i(26, 22)))
	_world.build.place_opening_type(0, 0, Vector3i(22, 22, 0), &"door")
	_tool.select_structure(&"double_door")
	await _aim_at(22.9, 22.05)
	_check("replacing says what goes: %s" % _tool.tip, _tool.tip == "Double Door: $50, replaces Door")
	_tool.set_build_mode(false)


func _mouse(button: MouseButton, down: bool, at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	event.position = get_viewport().get_final_transform() * at
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _motion(at: Vector2, by: Vector2, mask: int) -> void:
	var event := InputEventMouseMotion.new()
	event.position = get_viewport().get_final_transform() * at
	event.global_position = event.position
	event.relative = get_viewport().get_final_transform().basis_xform(by)
	event.button_mask = mask
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## Full-height posts drawn. Headless keeps no instance transforms, so they can only be counted.
func _posts(view: GridView) -> int:
	var posts: Array[Mesh] = []
	for id: StringName in _world.structures:
		if _world.structures[id].kind == StructureDef.Kind.WALL:
			posts.append(view._walls.post(id, false))
			posts.append(view._walls.post(id, false, true))
	var count := 0
	for node: Node in view.find_children("*", "MultiMeshInstance3D", true, false):
		var multimesh := (node as MultiMeshInstance3D).multimesh
		if posts.has(multimesh.mesh):
			count += multimesh.instance_count
	return count


## Whether something solid stands across a grid line at this point and height.
func _blocked(x: float, y: float, height: float) -> bool:
	var to_world := _grid.get_transform()
	var query := PhysicsRayQueryParameters3D.create(to_world * Vector3(x, height, y - 0.4),
			to_world * Vector3(x, height, y + 0.4), PlayerColliders.LAYER_SOLID)
	query.exclude = [_game.player.get_rid()]
	return not _game.player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(2)


func _click_at(at: Vector2, button: MouseButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = down
		event.position = at
		event.global_position = at
		get_viewport().push_input(event, true)
	await _frames(2)


# --- helpers ---

func _check(what: String, ok: bool) -> void:
	print("PASS " if ok else "FAIL ", what)
	if not ok:
		_failures += 1


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().process_frame


func _physics(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
	await _frames(1)


func _overhead() -> void:
	_game.set_overhead(true)
	_game.overhead.frame_on(_game.lot_center(), 20.0)
	await _frames(3)


func _first_person() -> void:
	_game.set_overhead(false)
	await _frames(3)


## Puts the player on a spot, in grid cells, looking at a point (x, height, y).
func _stand(x: float, y: float, look_at: Vector3) -> void:
	var player := _game.player
	player.teleport(_at(x, y), 0.0)
	await _physics(3)
	var offset := _grid.get_transform() * look_at - player.camera.global_position
	var yaw := atan2(-offset.x, -offset.z)
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	player.teleport(_at(x, y), yaw)
	var per_count := deg_to_rad(player.sensitivity * player.sensitivity_scale * 0.05)
	player.look(Vector2(0.0, -pitch / per_count))
	await _physics(3)
	_screen = _eye_center()


func _eye_center() -> Vector2:
	return get_viewport().get_visible_rect().size * 0.5


func _at(x: float, y: float) -> Vector3:
	return _grid.get_transform() * Vector3(x, 0.02, y)


func _screen_of(x: float, height: float, y: float) -> Vector2:
	return _game.overhead.camera.unproject_position(_grid.get_transform() * Vector3(x, height, y))


func _move(to: Vector2) -> void:
	_screen = to
	_game.aim_override = to
	await _frames(2)


func _button(down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = _screen
	event.global_position = _screen
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await _frames(2)


func _down(at: Vector2) -> void:
	await _move(at)
	await _button(true)


func _up(at: Vector2) -> void:
	await _move(at)
	await _button(false)


func _click(at: Vector2) -> void:
	await _down(at)
	await _up(at)


func _count_edges() -> int:
	var count := 0
	for y: int in range(17, 32):
		for x: int in range(17, 32):
			for side: int in 2:
				if _grid.get_edge(0, Vector3i(x, y, side)) != BuildGrid.EdgeKind.NONE:
					count += 1
	return count


func _count_floors() -> int:
	var count := 0
	for y: int in range(17, 32):
		for x: int in range(17, 32):
			if _grid.get_floor(0, Vector2i(x, y)) != BuildGrid.FloorKind.NONE:
				count += 1
	return count
