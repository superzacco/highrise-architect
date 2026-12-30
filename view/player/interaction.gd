class_name Interaction
extends Node3D
## Crosshair targeting, ported from Akuara Nil: a ray collects several targets, the wheel picks one,
## and corner brackets frame it. Targets are (grid id, object id), not nodes.

## Names along the crosshair, nearest first, and which one is picked (-1 when there are none).
signal targets_changed(names: PackedStringArray, selected: int)
## F pressed, or the left button clicked: released quickly on the target it was pressed on.
signal pressed(grid_id: int, object_id: int)
## Every frame while the left button is held on a target. Seconds scale with the hands speed.
signal hold_progress(grid_id: int, object_id: int, held_seconds: float)

const NOTHING: Vector2i = Vector2i(-1, -1)
const CORNER: Texture2D = preload("res://assets/box_corner.png")
## Height of the base window, which the bracket pixel sizes refer to.
const BASE_VIEW_HEIGHT: float = 648.0

@export var default_reach: float = 3.0
## Reach in meters for particular object ids.
@export var reach_by_def: Dictionary[StringName, float] = {}
@export var max_targets: int = 4
## A left button held longer than this is a hold, and its release is not a click.
@export var click_max_seconds: float = 0.25
@export var color: Color = Color.BLACK
@export var min_bracket_pixels: float = 40.0

## The game turns this off in build mode.
var enabled: bool = true:
	set(value):
		enabled = value
		refresh_live()

var _player: Player
var _targets: Array[Vector2i] = []
var _names: PackedStringArray = PackedStringArray()
var _selected: int = -1
var _primary_down: bool = false
var _press_target: Vector2i = NOTHING
var _press_seconds: float = 0.0
var _hold_target: Vector2i = NOTHING
var _held_seconds: float = 0.0
var _corners: Array[Sprite3D] = []


func _ready() -> void:
	# Order: top left, top right, bottom left, bottom right.
	for i: int in 4:
		var sprite: Sprite3D = Sprite3D.new()
		sprite.texture = CORNER
		sprite.flip_h = i % 2 == 1
		sprite.flip_v = i >= 2
		sprite.offset = Vector2(-8.0 if i % 2 == 1 else 8.0, 8.0 if i >= 2 else -8.0)
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.fixed_size = true
		sprite.no_depth_test = true
		sprite.shaded = false
		sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sprite.render_priority = 10
		sprite.modulate = color
		sprite.top_level = true
		sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		sprite.visible = false
		add_child(sprite)
		_corners.append(sprite)


func setup(player: Player) -> void:
	_player = player


func get_selected() -> Vector2i:
	if _selected < 0 or _selected >= _targets.size():
		return NOTHING
	return _targets[_selected]


## Drops everything when turned off, so no stale target or half-finished hold survives.
func refresh_live() -> void:
	if not _is_live():
		_primary_down = false
		_hold_target = NOTHING
		_held_seconds = 0.0
		_set_targets([], PackedStringArray())
		_hide_brackets()


func _is_live() -> bool:
	return enabled and _player != null and _player.is_active() and _player.world != null


func _unhandled_input(event: InputEvent) -> void:
	if not _is_live():
		return
	if event.is_action_pressed(&"scroll_up") or event.is_action_pressed(&"scroll_down"):
		if _targets.size() > 0:
			_scroll(1 if event.is_action_pressed(&"scroll_up") else -1)
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"interact"):
		var target: Vector2i = get_selected()
		if target != NOTHING:
			pressed.emit(target.x, target.y)
	elif event.is_action_pressed(&"primary"):
		_primary_down = true
		_press_target = get_selected()
		_press_seconds = 0.0
	elif event.is_action_released(&"primary"):
		var released_on: Vector2i = get_selected()
		var clicked: bool = _primary_down and released_on != NOTHING and released_on == _press_target \
				and _press_seconds <= click_max_seconds + 0.001
		_primary_down = false
		if clicked:
			pressed.emit(released_on.x, released_on.y)


func _process(delta: float) -> void:
	if not _is_live():
		return
	_gather()
	_update_hold(delta)
	_update_brackets()


func _scroll(direction: int) -> void:
	_selected = posmod(_selected + direction, _targets.size())
	targets_changed.emit(_names, _selected)


func _gather() -> void:
	var camera: Camera3D = _player.camera
	var from: Vector3 = camera.global_position
	var longest: float = default_reach
	for reach: float in reach_by_def.values():
		longest = maxf(longest, reach)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			from, from - camera.global_basis.z * longest,
			PlayerColliders.LAYER_SOLID | PlayerColliders.LAYER_TARGET)
	var excluded: Array[RID] = [_player.get_rid()]
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var found: Array[Vector2i] = []
	var names: PackedStringArray = PackedStringArray()

	while found.size() < max_targets:
		query.exclude = excluded
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			break
		var body: CollisionObject3D = hit["collider"] as CollisionObject3D
		# A wall or the ground ends the ray.
		if body == null or not body.has_meta(&"object_id"):
			break
		excluded.append(body.get_rid())
		var grid_id: int = body.get_meta(&"grid_id")
		var object_id: int = body.get_meta(&"object_id")
		var grid: BuildGrid = _player.world.get_grid(grid_id)
		var object: PlacedObject = grid.get_object(object_id) if grid != null else null
		if object == null:
			continue
		var at: Vector3 = hit["position"]
		var reach: float = reach_by_def.get(object.def_id, default_reach)
		if from.distance_to(at) > reach:
			continue
		var def: ObjectDef = _player.world.defs.get(object.def_id)
		found.append(Vector2i(grid_id, object_id))
		names.append(def.display_name if def != null else String(object.def_id))

	_set_targets(found, names)


func _set_targets(found: Array[Vector2i], names: PackedStringArray) -> void:
	if found == _targets and names == _names:
		return
	var previous: Vector2i = get_selected()
	_targets = found
	_names = names
	if _targets.is_empty():
		_selected = -1
	else:
		_selected = maxi(_targets.find(previous), 0)
	targets_changed.emit(_names, _selected)


func _update_hold(delta: float) -> void:
	# Real time, not hands speed: how long a click may last does not change with game speed.
	if _primary_down:
		_press_seconds += delta
	if _primary_down and not Input.is_action_pressed(&"primary"):
		_primary_down = false
	var target: Vector2i = get_selected() if _primary_down else NOTHING
	if target != _hold_target:
		_hold_target = target
		_held_seconds = 0.0
	if target == NOTHING:
		return
	_held_seconds += delta * _player.world.clock.hands_speed()
	hold_progress.emit(target.x, target.y, _held_seconds)


func _hide_brackets() -> void:
	for sprite: Sprite3D in _corners:
		sprite.visible = false


## Frames the object's outline as seen on screen.
func _update_brackets() -> void:
	var target: Vector2i = get_selected()
	var grid: BuildGrid = _player.world.get_grid(target.x) if target != NOTHING else null
	var object: PlacedObject = grid.get_object(target.y) if grid != null else null
	var def: ObjectDef = _player.world.defs.get(object.def_id) if object != null else null
	if def == null:
		_hide_brackets()
		return

	var camera: Camera3D = _player.camera
	var eye: Transform3D = camera.global_transform
	var to_view: Transform3D = eye.affine_inverse() * grid.get_transform()
	var cells: Rect2i = object.footprint()
	var box: AABB = AABB(Vector3(cells.position.x, object.level * PlayerColliders.LEVEL_HEIGHT, cells.position.y),
			Vector3(cells.size.x, def.height, cells.size.y))
	var low: Vector2 = Vector2(INF, INF)
	var high: Vector2 = Vector2(-INF, -INF)
	for i: int in 8:
		var corner: Vector3 = to_view * box.get_endpoint(i)
		var seen: Vector2 = Vector2(corner.x, corner.y) / maxf(-corner.z, 0.1)
		low = low.min(seen)
		high = high.max(seen)

	var half_height: float = tan(deg_to_rad(camera.fov) * 0.5)
	var view_size: Vector2 = get_viewport().get_visible_rect().size
	var edge: Vector2 = Vector2(half_height * view_size.x / view_size.y, half_height) * 0.95
	var pixel: float = 2.0 * half_height / BASE_VIEW_HEIGHT
	var smallest: Vector2 = Vector2.ONE * min_bracket_pixels * pixel
	var middle: Vector2 = (low + high) * 0.5
	var size: Vector2 = (high - low).max(smallest)
	low = (middle - size * 0.5).clamp(-edge, edge)
	high = (middle + size * 0.5).clamp(-edge, edge)

	for i: int in 4:
		var at: Vector2 = Vector2(high.x if i % 2 == 1 else low.x, low.y if i >= 2 else high.y)
		var sprite: Sprite3D = _corners[i]
		sprite.pixel_size = pixel
		sprite.global_position = eye * Vector3(at.x, at.y, -1.0)
		sprite.visible = true
