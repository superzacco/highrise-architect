class_name BuildTool
extends Node
## Build mode in both views: tool choice, drags, carrying furniture. The game tells it where the
## player is aiming; it never cares which view that came from.

signal state_changed
## A tool key, as a BuildBar.Tab.
signal tab_pressed(tab: int)
signal menu_close_wanted

enum Tool { NONE, ROOM, STRUCTURE, FURNITURE, BULLDOZE }

const WALL_SNAP := 1.2
## Screen pixels the aim may wander between press and release and still be a click. In first
## person the same distance is the matching angle of view.
const CLICK_SLOP := 8.0
## Furthest the grabbed point may be from what was grabbed, in meters.
const MAX_GRAB := 2.0
## How far past a boundary the aim has to go, in meters, before a wide opening moves over.
const OPENING_STICK := 0.08

var target: ActiveGrid
var preview: BuildPreview
var view_is_overhead := false
## Off while a menu that blocks building is open.
var enabled := true

var build_mode := false
var tool := Tool.NONE
var def_id: StringName = &""
## The wall, floor, door or window the structure tool builds.
var structure_id: StringName = StructureDef.DEFAULT_WALL
## What rooms are made of: whatever was chosen last.
var last_wall: StringName = StructureDef.DEFAULT_WALL
var last_floor: StringName = StructureDef.DEFAULT_FLOOR
var turns := 0
## A build menu is up. The next click in the world closes it and builds.
var menu_open := false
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
## The last wide opening shown: what and on which line, the edge pointed at, and where it went.
var _wide_key: Array = []
var _wide_pointed := 0
var _wide_first := 0


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event.is_action_pressed(&"build_mode"):
		set_build_mode(not build_mode)
	elif build_mode and _tab_key(event) != -1:
		tab_pressed.emit(_tab_key(event))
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


static func _tab_key(event: InputEvent) -> int:
	for i: int in BuildBar.TITLES.size():
		if event.is_action_pressed(StringName("tool_%d" % (i + 1))):
			return i
	return -1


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
	arm(value)


func select_structure(id: StringName) -> void:
	arm(Tool.STRUCTURE, id)


func select_furniture(id: StringName) -> void:
	arm(Tool.FURNITURE, id)


## Takes up a tool, with the thing it builds if one is given.
func arm(value: Tool, id: StringName = &"") -> void:
	set_build_mode(true)
	_release_held()
	_dragging = false
	tool = value
	if value == Tool.FURNITURE and id != &"":
		def_id = id
	elif value == Tool.STRUCTURE and target.world.structures.has(id):
		structure_id = id
		var kind := target.world.structures[id].kind
		if kind == StructureDef.Kind.WALL:
			last_wall = id
		elif kind == StructureDef.Kind.FLOOR:
			last_floor = id
	state_changed.emit()


func is_holding() -> bool:
	return held_object != -1


func is_dragging() -> bool:
	return _dragging


## Right click: drop the drag, then the menu, then the carried item, then the tool.
func cancel() -> bool:
	if _dragging:
		_dragging = false
	elif menu_open:
		menu_close_wanted.emit()
		return true
	elif is_holding():
		_release_held()
	elif tool != Tool.NONE:
		tool = Tool.NONE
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
	if enabled and aim != null:
		_plan = _make_plan(aim)
	if _plan != null:
		tip = _plan.text
		tip_ok = _plan.ok
		tip_neutral = _plan.neutral
	preview.finish()


func press() -> void:
	if not enabled or _aim == null:
		return
	if not (build_mode or view_is_overhead or is_holding()):
		return
	if menu_open:
		menu_close_wanted.emit()
	if is_holding():
		if _plan != null and _plan.ok:
			_plan.apply()
			_release_held()
			state_changed.emit()
	elif tool == Tool.NONE:
		_pick_up(_aim)
	elif tool == Tool.STRUCTURE and _is_opening(structure_id):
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


## C: take up the tool for whatever is under the cursor: furniture, else a door, window, wall or floor.
func copy() -> void:
	var object_id := held_object
	if object_id == -1 and _aim != null:
		object_id = _aim.object_id
	var object := target.grid().get_object(object_id) if object_id != -1 else null
	if object != null:
		turns = object.rotation
		select_furniture(object.def_id)
		return
	if _aim == null:
		return
	var edge := _aimed_edge(_aim)
	var id: StringName = &""
	if edge.z >= 0:
		var opening := target.grid().get_opening(target.level, edge)
		id = opening.def_id if opening != null else target.grid().get_wall_id(target.level, edge)
	if id == &"":
		id = target.grid().get_floor_id(target.level, _aim.cell())
	if id != &"":
		select_structure(id)


## The wall under the cursor, or one the aimed floor point is right beside, else (0, 0, -1).
func _aimed_edge(aim: ActiveGrid.Aim) -> Vector3i:
	if aim.wall.z >= 0:
		return aim.wall
	var near := ActiveGrid.nearest_edge(aim.point)
	var across := absf(aim.point.y - near.y) if near.z == Edges.NORTH else absf(aim.point.x - near.x)
	if across < 0.2 and target.grid().get_edge(target.level, near) != BuildGrid.EdgeKind.NONE:
		return near
	return Vector3i(0, 0, -1)


func _is_opening(id: StringName) -> bool:
	var def: StructureDef = target.world.structures.get(id)
	return def != null and (def.kind == StructureDef.Kind.DOOR or def.kind == StructureDef.Kind.WINDOW)


## Where an opening goes. The aimed point is its middle, and the pointed-at wall is always part of
## it. A wide one that can't go there slides to the nearest place along that wall where it can.
func _opening_first(def: StructureDef, aim: ActiveGrid.Aim) -> Vector3i:
	var edge := aim.wall if aim.wall.z >= 0 else target.nearest_wall(aim.point, WALL_SNAP)
	if def.width == 1:
		return edge
	var north := edge.z == Edges.NORTH
	var pointed := edge.x if north else edge.y
	var line := edge.y if north else edge.x
	var along := aim.point.x if north else aim.point.y
	var key: Array = [def.id, target.grid_id, target.level, edge.z, line]
	var resting := key == _wide_key
	# The edge pointed at holds on too, or resting on a corner could swap sides.
	if resting and along > _wide_pointed - OPENING_STICK and along < _wide_pointed + 1 + OPENING_STICK:
		pointed = _wide_pointed

	# Every place that covers the pointed edge, nearest to the aim first.
	var wanted := along - def.width * 0.5
	var centered := clampi(roundi(wanted), pointed - def.width + 1, pointed)
	var places: Array[int] = []
	for first: int in range(pointed - def.width + 1, pointed + 1):
		if first != centered:
			places.append(first)
	places.sort_custom(func(a: int, b: int) -> bool: return absf(a - wanted) < absf(b - wanted))
	places.push_front(centered)

	var chosen := centered
	for first: int in places:
		if _opening_fits(def, edge, first):
			chosen = first
			break
	if resting and places.has(_wide_first) and absf(_wide_first - wanted) <= absf(chosen - wanted) + OPENING_STICK * 2.0 \
			and _opening_fits(def, edge, _wide_first) == _opening_fits(def, edge, chosen):
		chosen = _wide_first
	_wide_key = key
	_wide_pointed = pointed
	_wide_first = chosen
	return _along_line(edge, chosen)


## Whether the wall takes it there. Money doesn't count: being short of it moves nothing.
func _opening_fits(def: StructureDef, edge: Vector3i, first: int) -> bool:
	var check := target.world.build.check_place_opening_type(target.grid_id, target.level,
			_along_line(edge, first), def.id)
	return check.ok or check.reason == Builder.NO_MONEY


## The edge at `first` on the same line as this one.
static func _along_line(edge: Vector3i, first: int) -> Vector3i:
	if edge.z == Edges.NORTH:
		return Vector3i(first, edge.y, edge.z)
	return Vector3i(edge.x, first, edge.z)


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
	if menu_open:
		menu_close_wanted.emit()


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
			var structures := target.world.structures
			return BuildPlan.room(target, _area(start.cell(), aim.cell()), preview, _wall_preview_height(),
					structures[last_wall], structures[last_floor])
		Tool.STRUCTURE:
			return _structure_plan(start, aim)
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


func _structure_plan(start: ActiveGrid.Aim, aim: ActiveGrid.Aim) -> BuildPlan:
	var def: StructureDef = target.world.structures.get(structure_id)
	if def == null:
		return null
	match def.kind:
		StructureDef.Kind.WALL:
			return BuildPlan.walls(target, _wall_line(start, aim), preview, _wall_preview_height(), def)
		StructureDef.Kind.FLOOR:
			return BuildPlan.floor_area(target, _area(start.cell(), aim.cell()), preview, def)
	return BuildPlan.opening(target, _opening_first(def, aim), def, preview, _wall_preview_height())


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
