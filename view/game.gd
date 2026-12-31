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
	player.teleport(_start_position(), START_FACING)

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
	var level := maxi(floori((local.y + 0.1) / GridView.LEVEL_HEIGHT), 0)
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
	var free := is_overhead or _menu_open or tool.menu_open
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
	_hud.show_tip(text, color, screen, not is_overhead)


func _refresh_ui() -> void:
	player.interaction.enabled = not (tool.build_mode or tool.is_holding())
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
		for y: int in grid.size.y:
			for x: int in grid.size.x:
				if not grid.is_owned(Vector2i(x, y)):
					continue
				for corner: Vector2i in [Vector2i(x, y), Vector2i(x + 1, y), Vector2i(x, y + 1), Vector2i(x + 1, y + 1)]:
					var point := to_world * Vector3(corner.x, 0.0, corner.y)
					if first:
						result = Rect2(point.x, point.z, 0.0, 0.0)
						first = false
					result = result.expand(Vector2(point.x, point.z))
	return result


## A free spot towards the back of the biggest room, so the first look takes in the shop.
func _start_position() -> Vector3:
	var grid := world.grids[0]
	var seen: Dictionary[Vector2i, bool] = {}
	var best: Array[Vector2i] = []
	for y: int in grid.size.y:
		for x: int in grid.size.x:
			var cell := Vector2i(x, y)
			if seen.has(cell) or grid.get_floor(0, cell) == BuildGrid.FloorKind.NONE:
				continue
			var room := _room_from(grid, cell, seen)
			if room.size() > best.size():
				best = room
	if best.is_empty():
		return lot_center()
	var bounds := Rect2(best[0], Vector2.ONE)
	for cell: Vector2i in best:
		bounds = bounds.merge(Rect2(cell, Vector2.ONE))
	var wanted := Vector2(bounds.get_center().x, bounds.position.y + bounds.size.y * 0.35)
	var spot := best[0]
	var spot_distance := INF
	for cell: Vector2i in best:
		var distance := (Vector2(cell) + Vector2(0.5, 0.5)).distance_to(wanted)
		if grid.get_object_at(0, cell) == -1 and distance < spot_distance:
			spot = cell
			spot_distance = distance
	return grid.get_transform() * Vector3(spot.x + 0.5, 0.02, spot.y + 0.5)


## Floored cells reachable from `start` without crossing a wall, door or window.
static func _room_from(grid: BuildGrid, start: Vector2i, seen: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var room: Array[Vector2i] = [start]
	seen[start] = true
	var next := 0
	while next < room.size():
		var cell := room[next]
		next += 1
		var steps: Array[Array] = [
			[Vector2i.UP, Vector3i(cell.x, cell.y, 0)], [Vector2i.DOWN, Vector3i(cell.x, cell.y + 1, 0)],
			[Vector2i.LEFT, Vector3i(cell.x, cell.y, 1)], [Vector2i.RIGHT, Vector3i(cell.x + 1, cell.y, 1)],
		]
		for step: Array in steps:
			var to: Vector2i = cell + step[0]
			if seen.has(to) or grid.get_edge(0, step[1]) != BuildGrid.EdgeKind.NONE \
					or grid.get_floor(0, to) == BuildGrid.FloorKind.NONE:
				continue
			seen[to] = true
			room.append(to)
	return room


static func _load_defs() -> Array[ObjectDef]:
	var defs: Array[ObjectDef] = []
	for file: String in DirAccess.get_files_at(DEFS_DIR):
		# Exported builds list resources with a .remap suffix.
		var path := DEFS_DIR.path_join(file.trim_suffix(".remap"))
		if path.ends_with(".tres"):
			defs.append(load(path) as ObjectDef)
	return defs
