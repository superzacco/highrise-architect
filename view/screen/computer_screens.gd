class_name ComputerScreens
extends Node3D
## The computers in the world: a monitor on every desk, all showing one desktop, and sitting down at
## one. Ported from Akuara Nil's screen: a SubViewport on a quad, the mouse passed through to it, and
## a camera that faces it. While one is in use this node takes the mouse before anything else sees it,
## so it has to be added after the other nodes that read input.

signal entered
signal left

const DESK := &"computer_desk"
const GLIDE := 0.25
const FOV := 50.0
## Share of the window's height, or width, that the screen fills.
const FILL := 0.95
## Beyond this many meters an idle screen keeps its last picture.
const WATCH_DISTANCE := 8.0
## The soonest an idle screen is drawn again, however fast things change.
const IDLE_REDRAW_SECONDS := 0.4
## A release out here is over nothing, so it presses nothing.
const NOWHERE := Vector2(-10000, -10000)
const LEAVE_ACTIONS: Array[StringName] = [&"move_forward", &"move_back", &"move_left", &"move_right", &"jump"]
## Keys that would act on the world behind the screen.
const BLOCKED_ACTIONS: Array[StringName] = [&"interact", &"build_mode", &"rotate_item", &"copy_item",
		&"tool_1", &"tool_2", &"tool_3", &"tool_4", &"tool_5"]

var desktop: ComputerDesktop
var viewport: SubViewport
var camera: Camera3D

var _world: World
var _player: Player
var _material: StandardMaterial3D
## By object id.
var _monitors: Dictionary[int, ComputerMonitor] = {}
var _using: ComputerMonitor
var _hidden_object := -1
## 0 at the player's eyes, 1 facing the screen.
var _blend := 0.0
var _start: Transform3D
var _start_fov := 90.0
## Where the camera was when leaving, to fly back from.
var _end: Transform3D
## Mouse buttons whose press reached the desktop. Only their release and drag follow.
var _held: Array[MouseButton] = []
var _idle_seconds := IDLE_REDRAW_SECONDS


func setup(world: World, player: Player) -> void:
	_world = world
	_player = player
	viewport = SubViewport.new()
	viewport.disable_3d = true
	viewport.size = ComputerDesktop.SIZE
	viewport.size_2d_override = ComputerDesktop.SIZE
	viewport.size_2d_override_stretch = true
	viewport.gui_embed_subwindows = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	desktop = ComputerDesktop.new()
	viewport.add_child(desktop)
	desktop.setup(world)

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_texture = viewport.get_texture()
	_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR

	camera = Camera3D.new()
	camera.near = 0.05
	camera.fov = FOV
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	# After the player has placed its own camera for the frame.
	process_priority = 20

	for grid: BuildGrid in world.grids:
		for level: int in ComputerInventory.SCAN_LEVELS:
			for object: PlacedObject in grid.get_objects_in(level, Rect2i(Vector2i.ZERO, grid.size)):
				_on_placed(grid.id, object)
	world.build.object_placed.connect(_on_placed)
	world.build.object_moved.connect(_on_moved)
	world.build.object_removed.connect(_on_removed)


func is_in_use() -> bool:
	return _using != null


func monitor(object_id: int) -> ComputerMonitor:
	return _monitors.get(object_id)


## The desk being carried in build mode, whose monitor goes with it; -1 for none.
func set_hidden_object(object_id: int) -> void:
	_hidden_object = object_id
	for id: int in _monitors:
		_monitors[id].visible = id != object_id


## Sits down at the object if it is a computer. The game calls this from Hands.used.
func try_enter(_grid_id: int, object_id: int) -> bool:
	var found: ComputerMonitor = _monitors.get(object_id)
	if found == null or _using != null or not _player.is_active():
		return false
	var from := get_viewport().get_camera_3d()
	_start = from.global_transform if from != null else _player.camera.global_transform
	_start_fov = from.fov if from != null else _player.camera.fov
	_using = found
	_blend = 0.0
	_held.clear()
	_player.set_active(false)
	camera.cull_mask = _player.camera.cull_mask
	camera.global_transform = _start
	camera.fov = _start_fov
	camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fit_resolution()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.notify_mouse_entered()
	desktop.on_opened()
	desktop.update()
	entered.emit()
	return true


## Stands up. The player has control at once, while the camera is still on its way back.
func leave() -> void:
	if _using == null:
		return
	_release_all()
	_end = camera.global_transform
	_using = null
	viewport.notify_mouse_exited()
	# One more picture, without the hover and the held button.
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_idle_seconds = 0.0
	_player.set_active(true)
	camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	left.emit()


## Where a point of the window lands on the screen in use, in the desktop's coordinates. Also gives
## points outside it, so a drag can leave the screen.
func window_to_screen(point: Vector2) -> Vector2:
	var to_screen := _using.screen.global_transform.affine_inverse()
	var origin := to_screen * camera.project_ray_origin(point)
	var way := to_screen.basis * camera.project_ray_normal(point)
	if is_zero_approx(way.z):
		return -Vector2.ONE
	var hit := origin - way * (origin.z / way.z)
	var size := ComputerMonitor.SCREEN
	return Vector2(hit.x / size.x + 0.5, 0.5 - hit.y / size.y) * Vector2(ComputerDesktop.SIZE)


## The reverse, for tests and screenshots.
func screen_to_window(point: Vector2) -> Vector2:
	var uv := point / Vector2(ComputerDesktop.SIZE) - Vector2(0.5, 0.5)
	var size := ComputerMonitor.SCREEN
	return camera.unproject_position(_using.screen.global_transform * Vector3(uv.x * size.x, -uv.y * size.y, 0.0))


func _notification(what: int) -> void:
	# The release may never come once the window is left.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_all()


func _input(event: InputEvent) -> void:
	if _using == null:
		return
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		_pass_mouse(event as InputEventMouse)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"cancel"):
		leave()
		get_viewport().set_input_as_handled()
		return
	# Not handled: the same press starts the player moving, or switches the view.
	for action: StringName in LEAVE_ACTIONS:
		if event.is_action_pressed(action):
			leave()
			return
	if event.is_action_pressed(&"switch_view"):
		leave()
		return
	for action: StringName in BLOCKED_ACTIONS:
		if event.is_action_pressed(action):
			get_viewport().set_input_as_handled()
			return


## Only a press made once seated counts, and only one button at a time: the first one down.
func _pass_mouse(event: InputEventMouse) -> void:
	var at := window_to_screen(event.position)
	var on_screen := Rect2(Vector2.ZERO, Vector2(ComputerDesktop.SIZE)).has_point(at)
	var seated := _blend >= 1.0
	var click := event as InputEventMouseButton
	if click != null:
		var button := click.button_index
		if button == MOUSE_BUTTON_LEFT or button == MOUSE_BUTTON_RIGHT or button == MOUSE_BUTTON_MIDDLE:
			if not click.pressed:
				if not _held.has(button):
					return
				_held.erase(button)
			else:
				# A second press of a held button means its release got lost.
				if _held.has(button):
					_release_all()
				if not seated or not _held.is_empty():
					return
				if button == MOUSE_BUTTON_RIGHT and not (on_screen and desktop.wants_right_click()):
					leave()
					return
				_held.append(button)
		elif not seated:
			return
	var passed := event.duplicate() as InputEventMouse
	passed.position = at
	passed.global_position = at
	var motion := passed as InputEventMouseMotion
	if motion != null:
		motion.relative = at - window_to_screen(event.position - (event as InputEventMouseMotion).relative)
		var mask := 0
		for button: MouseButton in _held:
			mask |= 1 << (button - 1)
		motion.button_mask = mask
	viewport.push_input(passed, true)


## Lets go of whatever is held on the desktop, without it counting as a click.
func _release_all() -> void:
	for button: MouseButton in _held:
		var release := InputEventMouseButton.new()
		release.button_index = button
		release.canceled = true
		release.position = NOWHERE
		release.global_position = NOWHERE
		viewport.push_input(release, true)
	_held.clear()


func _process(delta: float) -> void:
	if _using != null:
		_blend = minf(_blend + delta / GLIDE, 1.0)
		var t := smoothstep(0.0, 1.0, _blend)
		camera.global_transform = _start.interpolate_with(_facing(), t)
		camera.fov = lerpf(_start_fov, FOV, t)
		_fit_resolution()
		desktop.update()
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		return
	if _blend > 0.0:
		# Something else, like the overhead view, has taken the view meanwhile: it keeps it.
		if get_viewport().get_camera_3d() != camera:
			_blend = 0.0
		else:
			_blend = maxf(_blend - delta / GLIDE, 0.0)
			var t := smoothstep(0.0, 1.0, 1.0 - _blend)
			camera.global_transform = _end.interpolate_with(_player.camera.global_transform, t)
			camera.fov = lerpf(FOV, _player.camera.fov, t)
			if _blend == 0.0:
				_player.camera.make_current()
	_update_idle(delta)


## Draws the desktop again only when it changed, while a screen is in sight and near.
func _update_idle(delta: float) -> void:
	if viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_idle_seconds += delta
	if _idle_seconds < IDLE_REDRAW_SECONDS:
		return
	var eye := get_viewport().get_camera_3d()
	var watched := false
	for id: int in _monitors:
		var each := _monitors[id]
		watched = watched or (eye != null and each.in_view()
				and eye.global_position.distance_to(each.screen.global_position) < WATCH_DISTANCE)
	if watched and desktop.update():
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		_idle_seconds = 0.0


## Straight in front of the screen in use, far enough that it fits the window.
func _facing() -> Transform3D:
	var view := get_viewport().get_visible_rect().size
	var half := tan(deg_to_rad(FOV) * 0.5) * FILL
	var size := ComputerMonitor.SCREEN
	var distance := maxf(size.y * 0.5 / half, size.x * 0.5 / (half * view.x / view.y))
	var at := _using.screen.global_transform
	return Transform3D(at.basis, at.origin + at.basis.z * distance)


## One drawn pixel per window pixel while in use, so text stays sharp.
func _fit_resolution() -> void:
	var window := Vector2(get_tree().root.size)
	var shape := Vector2(ComputerDesktop.SIZE)
	var scale_to := minf(window.x / shape.x, window.y / shape.y) * FILL
	var wanted := Vector2i((shape * clampf(scale_to, 0.5, 2.5)).round())
	if viewport.size != wanted:
		viewport.size = wanted


func _on_placed(grid_id: int, object: PlacedObject) -> void:
	if object.def_id != DESK or _monitors.has(object.id):
		return
	var made := ComputerMonitor.new()
	made.grid_id = grid_id
	made.object_id = object.id
	add_child(made)
	made.setup(_material)
	_monitors[object.id] = made
	_place(made, object)
	# A new screen needs a picture even if nobody is near.
	if viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _on_moved(grid_id: int, object: PlacedObject) -> void:
	var found: ComputerMonitor = _monitors.get(object.id)
	if found != null:
		found.grid_id = grid_id
		_place(found, object)


func _on_removed(_grid_id: int, object: PlacedObject) -> void:
	var found: ComputerMonitor = _monitors.get(object.id)
	if found == null:
		return
	if found == _using:
		leave()
	_monitors.erase(object.id)
	found.queue_free()


func _place(made: ComputerMonitor, object: PlacedObject) -> void:
	var grid := _world.get_grid(made.grid_id)
	made.transform = grid.get_transform() * GridView.object_transform(object.footprint(), object.rotation,
			object.level * BuildGrid.LEVEL_HEIGHT)
	made.visible = object.id != _hidden_object
