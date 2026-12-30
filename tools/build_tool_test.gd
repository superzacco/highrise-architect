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
	get_tree().create_timer(60.0, true, false, true).timeout.connect(get_tree().quit.bind(1))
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
	_tool.select_tool(BuildTool.Tool.DOOR)
	# The shop's street door.
	await _move(_screen_of(24.5, 0.0, 26.0))
	_check("door on a door: %s" % _tool.tip, _tool.tip == "Already a door" and _tool.tip_neutral)
	_tool.select_tool(BuildTool.Tool.WALL)
	await _down(_screen_of(23.0, 0.0, 26.0))
	await _move(_screen_of(27.0, 0.0, 26.0))
	_check("wall where walls are: %s" % _tool.tip, _tool.tip == "Already a wall" and _tool.tip_neutral)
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
	view.setup(small, _world.defs, WallMeshes.new(), ObjectMeshes.new())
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
