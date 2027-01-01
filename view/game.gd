class_name GameRoot
extends Node3D
## Starts the sim and the two views, switches between them and owns the mouse.
## Drawing is in GridView, building in BuildTool, menus in Hud.

const PLAYER_SCENE := preload("res://view/player/player.tscn")
const DEFS_DIR := "res://data/objects"
const WALL_VIEW_NAMES: PackedStringArray = ["Walls: automatic cutaway", "Walls: all low", "Walls: all full"]
## Facing +Z, towards the street.
const START_FACING := PI

var world: World
var player: Player
var overhead: OverheadCamera
var tool: BuildTool
var target: ActiveGrid
var is_overhead := false
## Screen position to aim at instead of the mouse or crosshair. Used for screenshots.
var aim_override: Variant = null
## Where options are kept. Tests set their own before adding the scene.
var settings_path := UserSettings.DEFAULT_PATH

var _settings: UserSettings
var _computers: ComputerScreens
var _hands: Hands
var _stock_views: Array[StockView] = []
var _people_view: PeopleView
var _till_view: TillView
var _till_work: TillWork

var _glide: CameraGlide
var _hud: Hud
var _views: Array[GridView] = []
var _menu_open := false
var _paused_before_menu := false
var _taking_shots := false


func _ready() -> void:
	InputSetup.register()
	var defs := _load_defs()
	world = World.new(defs, randi())
	world.start_shop()

	var scenery := Scenery.new()
	add_child(scenery)
	scenery.setup(_lot_rect())

	var walls := WallMeshes.new(world.structures)
	var objects := ObjectMeshes.new()
	for grid: BuildGrid in world.grids:
		var view := GridView.new()
		add_child(view)
		view.setup(grid, world.defs, walls, objects)
		_views.append(view)
		var goods := StockView.new()
		add_child(goods)
		goods.setup(world, grid)
		_stock_views.append(goods)

	var preview := BuildPreview.new()
	add_child(preview)
	preview.setup(world.defs, objects)

	overhead = OverheadCamera.new()
	add_child(overhead)
	overhead.frame_on(lot_center() + Vector3(0.0, 0.0, 1.5), 22.0)
	overhead.right_clicked.connect(_on_right_clicked)
	_glide = CameraGlide.new()
	add_child(_glide)

	player = PLAYER_SCENE.instantiate()
	add_child(player)
	player.setup(world)
	_place_player()

	target = ActiveGrid.new()
	target.world = world
	target.grid_id = world.grids[0].id
	target.view = _views[0]

	tool = BuildTool.new()
	tool.target = target
	tool.preview = preview
	add_child(tool)
	_report_owner_spot()

	_hud = Hud.new()
	add_child(_hud)
	_hud.setup(world, defs, _structure_list())
	_hud.build_toggled.connect(func() -> void: tool.set_build_mode(not tool.build_mode))
	_hud.tool_wanted.connect(func(wanted: int, id: StringName) -> void: tool.arm(wanted as BuildTool.Tool, id))
	_hud.menu_changed.connect(_refresh_ui)
	_hud.back_wanted.connect(tool.cancel)
	tool.tab_pressed.connect(func(tab: int) -> void: _hud.bar.press_tab(tab, true))
	tool.menu_close_wanted.connect(func() -> void: _hud.bar.close_menu())
	_hud.resumed.connect(_close_menu)
	_hud.quit_chosen.connect(get_tree().quit)
	_setup_settings()
	_hands = Hands.new()
	add_child(_hands)
	_hands.setup(world, player, _hud.hands)
	_hands.hint_changed.connect(_refresh_ui)
	_people_view = PeopleView.new()
	add_child(_people_view)
	_people_view.setup(world)
	_till_view = TillView.new()
	add_child(_till_view)
	_till_view.setup(world)
	# After the hands, so that the till hears clicks first.
	_till_work = TillWork.new()
	add_child(_till_work)
	_till_work.setup(world, player, tool, _till_view)
	_till_work.hint_changed.connect(_refresh_ui)
	# Added after everything else that reads input, so that a screen in use gets the mouse first.
	_computers = ComputerScreens.new()
	add_child(_computers)
	_computers.setup(world, player)
	_computers.entered.connect(_on_computer.bind(true))
	_computers.left.connect(_on_computer.bind(false))
	_hands.used.connect(func(object_id: int) -> void: _computers.try_enter(target.grid_id, object_id))
	world.stock.delivered.connect(_on_delivered)
	player.interaction.targets_changed.connect(_hud.set_targets)
	tool.state_changed.connect(_refresh_ui)
	_refresh_ui()

	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--shots="):
			_taking_shots = true
			var shots := ShotRunner.new()
			shots.game = self
			shots.folder = argument.trim_prefix("--shots=")
			add_child(shots)


# Covers quitting from the menu; closing the window also sends the notification below.
func _exit_tree() -> void:
	_settings.save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _settings != null:
		_settings.save()


func _setup_settings() -> void:
	var path := settings_path
	# Headless tests and screenshot runs must leave the real file alone.
	var automated := DisplayServer.get_name() == "headless"
	for argument: String in OS.get_cmdline_user_args():
		automated = automated or argument.begins_with("--shots=")
	if automated and path == UserSettings.DEFAULT_PATH:
		path = ""
	_settings = UserSettings.new(path)
	_settings.load_file()
	player.sensitivity_scale = _settings.mouse_sensitivity
	_hud.set_sensitivity(_settings.mouse_sensitivity)
	_hud.sensitivity_changed.connect(_on_sensitivity_changed)


func _on_sensitivity_changed(value: float) -> void:
	_settings.mouse_sensitivity = value
	player.sensitivity_scale = _settings.mouse_sensitivity


func _process(delta: float) -> void:
	world.advance(delta)
	for view: GridView in _views:
		view.set_viewer(player.global_position)
	_update_mouse_mode()
	if is_overhead:
		for view: GridView in _views:
			view.update_camera(overhead.camera)
	_update_aim()


# The sim refuses to build into the player, so it has to know where the body is.
func _physics_process(_delta: float) -> void:
	_report_owner_spot()


func _report_owner_spot() -> void:
	var local := target.grid().get_transform().affine_inverse() * player.global_position
	var level := maxi(floori((local.y + 0.1) / BuildGrid.LEVEL_HEIGHT), 0)
	world.set_owner_spot(target.grid_id, level, Vector2(local.x, local.z))


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"cancel"):
		if _menu_open:
			_close_menu()
		elif not tool.back():
			_open_menu()
	elif _menu_open:
		return
	elif event.is_action_pressed(&"switch_view"):
		set_overhead(not is_overhead)
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _menu_open:
		return
	var clock := world.clock
	if event.is_action_pressed(&"pause_time"):
		clock.toggle_pause()
	elif event.is_action_pressed(&"faster"):
		_step_speed(1)
	elif event.is_action_pressed(&"slower"):
		_step_speed(-1)
	elif event.is_action_pressed(&"wall_view"):
		_cycle_wall_view()


func set_overhead(value: bool) -> void:
	if value == is_overhead:
		return
	var from := get_viewport().get_camera_3d()
	_hud.bar.close_menu()
	is_overhead = value
	player.set_active(not value)
	overhead.active = value
	tool.view_is_overhead = value
	tool.stop_drag()
	for view: GridView in _views:
		view.set_force_full(not value)
		if value:
			view.update_camera(overhead.camera)
	_glide.fly(from, overhead.camera if value else player.camera)
	_refresh_ui()


## Middle of the owned land, in world space.
func lot_center() -> Vector3:
	var center := _lot_rect().get_center()
	return Vector3(center.x, world.grids[0].origin.y, center.y)


func _step_speed(step: int) -> void:
	var index := Clock.SPEEDS.find(world.clock.speed)
	# While paused, the first press just resumes.
	if not world.clock.paused:
		index = clampi(index + step, 0, Clock.SPEEDS.size() - 1)
	world.clock.set_speed(Clock.SPEEDS[index])


func _cycle_wall_view() -> void:
	var next := (_views[0].wall_view + 1) % WALL_VIEW_NAMES.size()
	for view: GridView in _views:
		view.set_wall_view(next as GridView.WallView)
	var note := "" if is_overhead else " (overhead view)"
	_hud.toast(WALL_VIEW_NAMES[next] + note)


func _on_right_clicked() -> void:
	if not _menu_open:
		tool.cancel()


func _open_menu() -> void:
	_menu_open = true
	_hud.bar.suspended = true
	_paused_before_menu = world.clock.paused
	if not world.clock.paused:
		world.clock.toggle_pause()
	tool.stop_drag()
	tool.enabled = false
	overhead.active = false
	player.set_active(false)
	if not is_overhead:
		player.camera.make_current()
	_hud.set_paused_menu(true)


func _close_menu() -> void:
	_menu_open = false
	_hud.bar.suspended = false
	_settings.save()
	if not _paused_before_menu:
		world.clock.toggle_pause()
	tool.enabled = true
	overhead.active = is_overhead
	player.set_active(not is_overhead)
	_hud.set_paused_menu(false)
	_refresh_ui()


func _update_mouse_mode() -> void:
	if _taking_shots:
		return
	var free := is_overhead or _menu_open or tool.menu_open or _computers.is_in_use()
	var wanted := Input.MOUSE_MODE_VISIBLE if free else Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != wanted:
		Input.mouse_mode = wanted


func _update_aim() -> void:
	var viewport := get_viewport()
	var center := viewport.get_visible_rect().size * 0.5
	var screen := viewport.get_mouse_position() if is_overhead else center
	var over_menu := is_overhead and not tool.is_dragging() and viewport.gui_get_hovered_control() != null
	if aim_override != null:
		screen = aim_override
		over_menu = false
	var aim: ActiveGrid.Aim = null
	var building := is_overhead or tool.build_mode or tool.is_holding()
	if building and not over_menu and not _menu_open:
		aim = target.aim(overhead.camera if is_overhead else player.camera, screen, tool.held_object)
	tool.update_aim(aim)
	var text := tool.tip
	var color := UiStyle.GOOD if tool.tip_ok else UiStyle.BAD
	if tool.tip_neutral:
		color = UiStyle.TEXT
	if aim == null and tool.build_mode and tool.tool != BuildTool.Tool.NONE and not is_overhead \
			and not tool.menu_open and not _menu_open:
		text = "Aim at the floor"
		color = UiStyle.BAD
	if text == "" and not is_overhead:
		text = _hands.tip
		color = UiStyle.BAD
	_hud.show_tip(text, color, screen, not is_overhead)


func _on_computer(in_use: bool) -> void:
	# In the empty middle of the desktop's top bar, once the screen fills the window.
	var view := get_viewport().get_visible_rect().size
	var size := Vector2(ComputerDesktop.SIZE)
	var drawn := minf(view.x / size.x, view.y / size.y) * ComputerScreens.FILL
	var bar_middle := (view.y - size.y * drawn) * 0.5 + ComputerDesktop.TOP * 0.5 * drawn
	_hud.set_screen_mode(in_use, bar_middle)
	_till_work.set_screen_mode(in_use)
	tool.enabled = not in_use
	if not in_use:
		_refresh_ui()


func _on_delivered(boxes: int) -> void:
	_hud.toast("Delivery: %d %s" % [boxes, "box" if boxes == 1 else "boxes"])


func _refresh_ui() -> void:
	_computers.set_hidden_object(tool.held_object)
	_till_view.set_hidden_object(tool.held_object)
	for goods: StockView in _stock_views:
		goods.set_hidden_object(tool.held_object)
	player.interaction.enabled = not (tool.build_mode or tool.is_holding())
	_hands.enabled = player.interaction.enabled
	tool.menu_open = _hud.bar.open_tab != -1
	_hud.set_tool_state(tool.build_mode, is_overhead)
	_hud.bar.note_armed(tool.tool, tool.structure_id, tool.def_id)
	_hud.set_first_person(not is_overhead)
	_hud.set_hint(_hint())


func _hint() -> String:
	var view_key := "Tab first person" if is_overhead else "Tab overhead"
	if tool.is_holding():
		return "Click to place    R rotate    C copy    Del sell    Right-click put it back"
	var away := "Right-click cancel"
	match tool.tool:
		BuildTool.Tool.ROOM:
			return "Drag out a room: %s, %s    %s    %s" % [_structure_name(tool.last_wall),
					_structure_name(tool.last_floor), away, view_key]
		BuildTool.Tool.STRUCTURE:
			var def := world.structures[tool.structure_id]
			var how := "Click near a wall"
			if def.kind == StructureDef.Kind.WALL:
				how = "Drag along grid lines, or click one edge"
			elif def.kind == StructureDef.Kind.FLOOR:
				how = "Drag out a floor"
			return "%s: %s    C copy    %s    %s" % [def.display_name, how, away, view_key]
		BuildTool.Tool.FURNITURE:
			return "%s: click to place, drag for a row    R rotate    %s    %s" % [
					world.defs[tool.def_id].display_name, away, view_key]
		BuildTool.Tool.BULLDOZE:
			return "Click one thing, or drag an area    " + away + "    " + view_key
	if tool.build_mode:
		return "1-5 tabs    Click furniture to move it    C copy    Del sell    B done    " + view_key
	if is_overhead:
		return "WASD or middle-drag pan    Right-drag rotate    Wheel zoom    V walls    Click furniture to move it    B build    " + view_key
	if _till_work.hint != "":
		return _till_work.hint + "    B build    Tab overhead"
	if _hands.hint != "":
		return _hands.hint + "    B build    Tab overhead"
	return "WASD move    Shift sprint    Space jump    Ctrl crouch    B build    Tab overhead    Esc menu"


func _structure_name(id: StringName) -> String:
	return world.structures[id].display_name


func _structure_list() -> Array[StructureDef]:
	var list: Array[StructureDef] = []
	list.assign(world.structures.values())
	return list


## Owned land as a world rectangle on the ground (x and z).
func _lot_rect() -> Rect2:
	var result := Rect2()
	var first := true
	for grid: BuildGrid in world.grids:
		var to_world := grid.get_transform()
		for lot: Rect2i in grid.owned:
			var area := BuildGrid.rect_of(lot)
			for corner: Vector2 in [area.position, Vector2(area.end.x, area.position.y), area.end,
					Vector2(area.position.x, area.end.y)]:
				var point := to_world * Vector3(corner.x, 0.0, corner.y)
				if first:
					result = Rect2(point.x, point.z, 0.0, 0.0)
					first = false
				result = result.expand(Vector2(point.x, point.z))
	return result


## Stands the player in front of the shop's first shelf, facing it, as far back as there is room.
func _place_player() -> void:
	var grid := world.grids[0]
	var to_world := grid.get_transform()
	for object: PlacedObject in grid.get_objects_in(0, Rect2i(Vector2i.ZERO, grid.size)):
		if world.defs[object.def_id].category != &"display":
			continue
		var shelf := BuildGrid.rect_of(object.footprint()).get_center()
		var front := Vector2(0.0, 1.0).rotated(object.rotation * PI * 0.5)
		# The front first, then the other sides.
		for turn: int in [0, 1, 3, 2]:
			var way := front.rotated(turn * PI * 0.5)
			for distance: float in [2.5, 2.0, 1.5, 1.0]:
				var spot := shelf + way * distance
				if _is_free(grid, spot) and _no_wall_between(grid, spot, shelf):
					var from := to_world * Vector3(spot.x, 0.02, spot.y)
					var ahead := to_world * Vector3(shelf.x, 0.02, shelf.y) - from
					player.teleport(from, atan2(-ahead.x, -ahead.z))
					return
	player.teleport(lot_center(), START_FACING)


## Floor to stand on, with no furniture or wall in the way of the body.
func _is_free(grid: BuildGrid, spot: Vector2) -> bool:
	var reach := Vector2.ONE * (player.radius + 0.05)
	var low := BuildGrid.cell_at(spot - reach)
	var high := BuildGrid.cell_at(spot + reach)
	for y: int in range(low.y, high.y + 1):
		for x: int in range(low.x, high.x + 1):
			var cell := Vector2i(x, y)
			if grid.get_floor(0, cell) == BuildGrid.FloorKind.NONE or grid.get_object_at(0, cell) != -1:
				return false
			if (x > low.x and grid.get_edge(0, Edges.west(cell)) != BuildGrid.EdgeKind.NONE) \
					or (y > low.y and grid.get_edge(0, Edges.north(cell)) != BuildGrid.EdgeKind.NONE):
				return false
	return true


static func _no_wall_between(grid: BuildGrid, from: Vector2, to: Vector2) -> bool:
	var steps := ceili(from.distance_to(to) / (BuildGrid.CELL * 0.25))
	var last := BuildGrid.cell_at(from)
	for i: int in range(1, steps + 1):
		var cell := BuildGrid.cell_at(from.lerp(to, float(i) / steps))
		if cell != last and (cell.x == last.x or cell.y == last.y) \
				and grid.get_edge(0, Edges.between(last, cell)) != BuildGrid.EdgeKind.NONE:
			return false
		last = cell
	return true


static func _load_defs() -> Array[ObjectDef]:
	var defs: Array[ObjectDef] = []
	for file: String in DirAccess.get_files_at(DEFS_DIR):
		# Exported builds list resources with a .remap suffix.
		var path := DEFS_DIR.path_join(file.trim_suffix(".remap"))
		if path.ends_with(".tres"):
			defs.append(load(path) as ObjectDef)
	return defs
