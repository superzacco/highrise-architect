class_name BuildTool
extends Node
## Build mode in both views: tool choice, drags, carrying furniture. The game tells it where the
## player is aiming; it never cares which view that came from.

signal state_changed

enum Tool { NONE, ROOM, WALL, FLOOR, DOOR, WINDOW, FURNITURE, BULLDOZE }

const TOOL_NAMES: PackedStringArray = ["", "Room", "Wall", "Floor", "Door", "Window", "Furniture", "Bulldoze"]
const WALL_SNAP := 1.2
## Screen pixels the aim may wander between press and release and still be a click. In first
## person the same distance is the matching angle of view.
const CLICK_SLOP := 8.0
## Furthest the grabbed point may be from what was grabbed, in meters.
const MAX_GRAB := 2.0

var target: ActiveGrid
var preview: BuildPreview
var view_is_overhead := false
## Off while a menu that blocks building is open.
var enabled := true

var build_mode := false
var tool := Tool.NONE
var def_id: StringName = &""
var turns := 0
var cards_open := false
var held_object := -1
## Price or refusal to show at the cursor. Empty hides it.
var tip := ""
var tip_ok := true
var tip_neutral := false

var _dragging := false
var _drag_start: ActiveGrid.Aim
var _aim: ActiveGrid.Aim
var _plan: BuildPlan
## Carrying: the aim that picked the item up, and where it was held, from its middle.
var _grab: ActiveGrid.Aim
var _grab_offset := Vector2.ZERO
var _grab_turns := 0


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event.is_action_pressed(&"build_mode"):
		set_build_mode(not build_mode)
	elif build_mode and _tool_key(event) != Tool.NONE:
		select_tool(_tool_key(event))
	elif event.is_action_pressed(&"rotate_item"):
		rotate_item()
	elif event.is_action_pressed(&"copy_item") and (build_mode or view_is_overhead):
		copy()
	elif _is_delete(event):
		sell()
	elif event.is_action_pressed(&"primary") and (build_mode or view_is_overhead or is_holding()):
		press()
	elif event.is_action_pressed(&"secondary") and not view_is_overhead:
		# Overhead right clicks arrive from the camera, which also uses the button to rotate.
		if not cancel():
			return
	else:
		return
	get_viewport().set_input_as_handled()


# Releases are read before the GUI, so a drag that ends over a menu still ends.
func _input(event: InputEvent) -> void:
	if _dragging and event.is_action_released(&"primary"):
		release()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		stop_drag()


static func _tool_key(event: InputEvent) -> Tool:
	for i: int in range(1, TOOL_NAMES.size()):
		if event.is_action_pressed(StringName("tool_%d" % i)):
			return i as Tool
	return Tool.NONE


static func _is_delete(event: InputEvent) -> bool:
	var key := event as InputEventKey
	return key != null and key.pressed and not key.echo and key.keycode == KEY_DELETE


func set_build_mode(value: bool) -> void:
	if value == build_mode:
		return
	build_mode = value
	if not value:
		_put_away()
	target.view.set_land_visible(value)
	state_changed.emit()


func select_tool(value: Tool) -> void:
	set_build_mode(true)
	_release_held()
	_dragging = false
	tool = value
	cards_open = value == Tool.FURNITURE
	state_changed.emit()


func select_furniture(id: StringName) -> void:
	set_build_mode(true)
	_release_held()
	_dragging = false
	tool = Tool.FURNITURE
	def_id = id
	cards_open = false
	state_changed.emit()


func is_holding() -> bool:
	return held_object != -1


func is_dragging() -> bool:
	return _dragging


## Right click: drop the drag, then the carried item, then the tool.
func cancel() -> bool:
	if _dragging:
		_dragging = false
	elif is_holding():
		_release_held()
	elif tool != Tool.NONE:
		tool = Tool.NONE
		cards_open = false
	else:
		return false
	state_changed.emit()
	return true


## Abandons a drag without building: the aim it started from no longer means anything.
func stop_drag() -> void:
	_dragging = false


## Esc: one level further out than a right click.
func back() -> bool:
	if cancel():
		return true
	if build_mode:
		set_build_mode(false)
		return true
	return false


func rotate_item() -> void:
	turns = (turns + 1) % 4


## Called every frame with what the player is aiming at, or null.
func update_aim(aim: ActiveGrid.Aim) -> void:
	_aim = aim
	_plan = null
	tip = ""
	tip_neutral = false
	preview.transform = target.grid().get_transform()
	preview.begin()
	if is_holding() and target.grid().get_object(held_object) == null:
		_release_held()
	# A release can go missing, for instance when another window takes the mouse.
	if _dragging and not Input.is_action_pressed(&"primary"):
		_dragging = false
	if enabled and aim != null and not cards_open:
		_plan = _make_plan(aim)
	if _plan != null:
		tip = _plan.text
		tip_ok = _plan.ok
		tip_neutral = _plan.neutral
	preview.finish()


func press() -> void:
	if not enabled or _aim == null or cards_open:
		return
	if not (build_mode or view_is_overhead or is_holding()):
		return
	if is_holding():
		if _plan != null and _plan.ok:
			_plan.apply()
			_release_held()
			state_changed.emit()
	elif tool == Tool.NONE:
		_pick_up(_aim)
	elif tool == Tool.DOOR or tool == Tool.WINDOW:
		if _plan != null:
			_plan.apply()
	else:
		_dragging = true
		_drag_start = _aim


func release() -> void:
	if not _dragging:
		return
	_dragging = false
	if _plan != null:
		_plan.apply()


## Delete key: sells what is carried, or what is under the cursor.
func sell() -> void:
	var object_id := held_object
	if object_id == -1 and _aim != null and (build_mode or view_is_overhead):
		object_id = _aim.object_id
	if object_id == -1:
		return
	var check := target.world.build.remove_object(target.grid_id, object_id)
	if check.ok:
		_release_held()
		state_changed.emit()


## C: take up the tool for whatever furniture is under the cursor.
func copy() -> void:
	var object_id := held_object
	if object_id == -1 and _aim != null:
		object_id = _aim.object_id
	var object := target.grid().get_object(object_id) if object_id != -1 else null
	if object == null:
		return
	turns = object.rotation
	select_furniture(object.def_id)


## Remembers where the item was held, so that putting it down without moving leaves it where it was.
func _pick_up(aim: ActiveGrid.Aim) -> void:
	var object_id := aim.object_id
	var object := target.grid().get_object(object_id) if object_id != -1 else null
	if object == null:
		return
	held_object = object_id
	turns = object.rotation
	_grab = aim
	_grab_turns = turns
	var footprint := object.footprint()
	var middle := Vector2(footprint.position) + Vector2(footprint.size) * 0.5
	if aim.grounded and aim.point.distance_to(aim.object_point) <= MAX_GRAB:
		_grab_offset = aim.point - middle
	else:
		# Grabbed at a shallow angle: the floor behind is no use as a handle.
		var half := Vector2(footprint.size) * 0.5
		_grab_offset = (aim.object_point - middle).clamp(-half, half)
	target.view.set_hidden_object(object_id)
	state_changed.emit()


func _release_held() -> void:
	held_object = -1
	target.view.set_hidden_object(-1)


func _put_away() -> void:
	_release_held()
	_dragging = false
	tool = Tool.NONE
	cards_open = false


func _wall_preview_height() -> float:
	return BuildPlan.WALL_PREVIEW_OVERHEAD if view_is_overhead else WallMeshes.HEIGHT


func _make_plan(aim: ActiveGrid.Aim) -> BuildPlan:
	var start := _drag_start if _dragging else aim
	# Inside the slop a drag is still a click on what was pressed, whatever lines it crossed.
	var clicked := not _dragging or _within_slop(_drag_start, aim)
	if clicked and tool != Tool.BULLDOZE:
		aim = start
	if is_holding():
		var object := target.grid().get_object(held_object)
		var def := target.world.defs[object.def_id]
		return BuildPlan.move(target, held_object, def, _carry_cell(object, def, aim), turns, preview)
	match tool:
		Tool.NONE:
			return _hover_object(aim)
		Tool.ROOM:
			return BuildPlan.room(target, _area(start.cell(), aim.cell()), preview, _wall_preview_height())
		Tool.FLOOR:
			return BuildPlan.floor_area(target, _area(start.cell(), aim.cell()), preview)
		Tool.WALL:
			return BuildPlan.walls(target, _wall_line(start, aim), preview, _wall_preview_height())
		Tool.DOOR, Tool.WINDOW:
			var edge := aim.wall if aim.wall.z >= 0 else target.nearest_wall(aim.point, WALL_SNAP)
			var kind := BuildGrid.EdgeKind.DOOR if tool == Tool.DOOR else BuildGrid.EdgeKind.WINDOW
			return BuildPlan.opening(target, edge, kind, preview, _wall_preview_height())
		Tool.FURNITURE:
			if not target.world.defs.has(def_id):
				return null
			var def := target.world.defs[def_id]
			return BuildPlan.furniture(target, def, _row(def, start, aim), turns, preview)
		Tool.BULLDOZE:
			# Releasing on the same piece of furniture is a click too.
			if not clicked and start.object_id != -1 and aim.object_id == start.object_id:
				clicked = true
			return _bulldoze_plan(start, aim, clicked)
	return null


## With no tool, outline what a click would pick up.
func _hover_object(aim: ActiveGrid.Aim) -> BuildPlan:
	if aim.object_id == -1 or not (build_mode or view_is_overhead):
		return null
	var object := target.grid().get_object(aim.object_id)
	var footprint := object.footprint()
	var center := Vector2(footprint.position) + Vector2(footprint.size) * 0.5
	preview.add_box(Vector3(center.x, target.base() + 0.03, center.y),
			Vector3(footprint.size.x + 0.1, 0.03, footprint.size.y + 0.1), true)
	var plan := BuildPlan.new()
	plan.ok = true
	plan.text = "Click to move " + target.world.defs[object.def_id].display_name
	return plan


func _wall_line(start: ActiveGrid.Aim, aim: ActiveGrid.Aim) -> Array[Vector3i]:
	if start.corner() != aim.corner():
		return Builder.line_edges(start.corner(), aim.corner())
	# A plain click builds the one edge nearest the cursor.
	var single: Array[Vector3i] = [ActiveGrid.nearest_edge(aim.point)]
	return single


func _within_slop(press: ActiveGrid.Aim, aim: ActiveGrid.Aim) -> bool:
	if press.camera != aim.camera or aim.camera.is_position_behind(press.touch):
		return false
	return aim.camera.unproject_position(press.touch).distance_to(aim.screen) <= CLICK_SLOP


func _carry_cell(object: PlacedObject, def: ObjectDef, aim: ActiveGrid.Aim) -> Vector2i:
	var footprint := object.footprint()
	var middle := Vector2(footprint.position) + Vector2(footprint.size) * 0.5
	if not _within_slop(_grab, aim):
		# The handle turns with the item: clockwise from above, x goes to y.
		var offset := _grab_offset
		for i: int in posmod(turns - _grab_turns, 4):
			offset = Vector2(-offset.y, offset.x)
		middle = aim.point - offset
	return BuildPlan.cell_for(def, middle, turns)


## A click takes just the thing that was pressed; a drag takes the whole area.
func _bulldoze_plan(start: ActiveGrid.Aim, aim: ActiveGrid.Aim, clicked: bool) -> BuildPlan:
	if clicked:
		if start.object_id != -1 and target.grid().get_object(start.object_id) != null:
			return BuildPlan.sell(target, target.grid().get_object(start.object_id), preview)
		var edge := start.wall
		if edge.z < 0:
			var near := ActiveGrid.nearest_edge(start.point)
			var middle := Vector2(near.x + 0.5, near.y) if near.z == 0 else Vector2(near.x, near.y + 0.5)
			var across := absf(start.point.y - middle.y) if near.z == 0 else absf(start.point.x - middle.x)
			if across < 0.2:
				edge = near
		if edge.z >= 0 and target.grid().get_edge(target.level, edge) != BuildGrid.EdgeKind.NONE:
			return BuildPlan.remove_wall(target, edge, preview)
		aim = start
	return BuildPlan.bulldoze(target, _owned_part(_area(start.cell(), aim.cell())), preview)


## Copies of the furniture side by side from where the drag started, along the longer direction.
func _row(def: ObjectDef, start: ActiveGrid.Aim, aim: ActiveGrid.Aim) -> Array[Vector2i]:
	var first := BuildPlan.cell_for(def, start.point, turns)
	var cells: Array[Vector2i] = [first]
	var drag := aim.point - start.point
	var size := BuildPlan.rotated_size(def, turns)
	var along_x := absf(drag.x) >= absf(drag.y)
	var length := drag.x if along_x else drag.y
	var spacing := size.x if along_x else size.y
	var step := Vector2i(spacing, 0) if along_x else Vector2i(0, spacing)
	var count := mini(int((absf(length) + 0.5) / spacing), 30)
	for i: int in range(1, count + 1):
		cells.append(first + step * i * int(signf(length)))
	return cells


static func _area(a: Vector2i, b: Vector2i) -> Rect2i:
	return Rect2i(a.min(b), (a - b).abs() + Vector2i.ONE)


## The owned part of a dragged area, so a sloppy drag over the edge of the lot still works.
## Land that isn't yours at all is passed through, to be refused with the reason.
func _owned_part(area: Rect2i) -> Rect2i:
	var low := Vector2i.MAX
	var high := Vector2i.MIN
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if target.grid().is_owned(Vector2i(x, y)):
				low = low.min(Vector2i(x, y))
				high = high.max(Vector2i(x, y))
	return area if high.x < low.x else _area(low, high)
