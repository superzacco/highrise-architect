class_name Builder
extends RefCounted
## The only way to change a grid during play.
##
## Every action first makes a plan without touching anything. check_ returns the plan's answer, and
## the real call also carries the plan out, so both always agree and nothing happens halfway.

## Sent once the grid is changed, before money moves and before the grid's own `changed`. For the
## sim's other parts, so that what they keep about objects is right whoever asks.
signal object_placed(grid_id: int, object: PlacedObject)
signal object_moved(grid_id: int, object: PlacedObject)
signal object_removed(grid_id: int, object: PlacedObject)

## placed_tick for things the shop starts with, old enough to refund at the late rate.
const OLD_TICK := -1000000000

const NOT_YOURS := "That isn't your land"
const OCCUPIED := "Something is already there"
const WALL_IN_WAY := "A wall is in the way"
const OBJECT_IN_WAY := "Something is in the way"
const NO_MONEY := "Not enough money"
const NEEDS_WALL := "Needs a wall first"
const NOT_AN_OPENING := "Pick a door or a window"
const NOTHING_TO_REMOVE := "Nothing to remove"
const NOTHING_SELECTED := "Nothing selected"
const GONE := "That's gone"
const UNKNOWN_ITEM := "Unknown item"
const NO_GRID := "No such grid"
const IN_THE_WAY_YOURSELF := "You're standing there"
const BELOW_GROUND := "Can't build below ground"
const NO_OPENINGS_HERE := "That wall can't hold a door or window"
const DEFAULT_WALL := StructureDef.DEFAULT_WALL
const DEFAULT_FLOOR := StructureDef.DEFAULT_FLOOR


class Plan:
	extends RefCounted
	var result := BuildCheck.new()
	var grid: BuildGrid
	var level: int = 0
	var add_floors: Array[Vector2i] = []
	var add_walls: Array[Vector3i] = []
	var drop_floors: Array[Vector2i] = []
	var drop_walls: Array[Vector3i] = []
	var drop_objects: Array[PlacedObject] = []
	## Prices paid for what gets money back, summed by the share that comes back.
	var full_refunds: int = 0
	var late_refunds: int = 0
	## Types of the floors in add_floors, and of the walls in add_walls and swap_walls.
	var floor_id: StringName
	var wall_id: StringName
	## Existing walls that change type.
	var swap_walls: Array[Vector3i] = []
	## Edges of replaced openings, which turn back into plain wall before the new one goes in.
	var clear_openings: Array[Vector3i] = []
	var opening_edges: Array[Vector3i] = []
	var opening: StructureDef
	var new_object: PlacedObject
	var moved: PlacedObject
	var to_level: int = 0
	var to_cell: Vector2i
	var to_rotation: int = 0


var _grids: Array[BuildGrid]
var _money: Money
var _clock: Clock
var _defs: Dictionary[StringName, ObjectDef]
var _structures: Dictionary[StringName, StructureDef]
var _next_object_id: int = 1
## Where the owner stands, unknown until set_owner_spot().
var _has_owner_spot: bool = false
var _owner_grid_id: int = 0
var _owner_level: int = 0
var _owner_point: Vector2


func _init(grids: Array[BuildGrid], money: Money, clock: Clock, defs: Dictionary[StringName, ObjectDef],
		structures: Dictionary[StringName, StructureDef]) -> void:
	_structures = structures
	_grids = grids
	_money = money
	_clock = clock
	_defs = defs


## Floor over the area plus walls around it. Only missing parts are built and charged; nothing that
## exists changes type.
func place_room(grid_id: int, level: int, area: Rect2i, wall_id: StringName = DEFAULT_WALL,
		floor_id: StringName = DEFAULT_FLOOR) -> BuildCheck:
	return _apply(_plan_area(grid_id, level, area, true, wall_id, floor_id))


func check_place_room(grid_id: int, level: int, area: Rect2i, wall_id: StringName = DEFAULT_WALL,
		floor_id: StringName = DEFAULT_FLOOR) -> BuildCheck:
	return _plan_area(grid_id, level, area, true, wall_id, floor_id).result


## Floor of this type over the area. Floor of another type is swapped, refunding the old.
func place_floor(grid_id: int, level: int, area: Rect2i, floor_id: StringName = DEFAULT_FLOOR) -> BuildCheck:
	return _apply(_plan_area(grid_id, level, area, false, DEFAULT_WALL, floor_id))


func check_place_floor(grid_id: int, level: int, area: Rect2i, floor_id: StringName = DEFAULT_FLOOR) -> BuildCheck:
	return _plan_area(grid_id, level, area, false, DEFAULT_WALL, floor_id).result


## Walls of this type along the edges. Walls of another type are swapped, keeping their doors and
## windows; ones with an opening the new type can't hold are left as they are.
func place_walls(grid_id: int, level: int, edges: Array[Vector3i], wall_id: StringName = DEFAULT_WALL) -> BuildCheck:
	return _apply(_plan_walls(grid_id, level, edges, wall_id))


func check_place_walls(grid_id: int, level: int, edges: Array[Vector3i],
		wall_id: StringName = DEFAULT_WALL) -> BuildCheck:
	return _plan_walls(grid_id, level, edges, wall_id).result


## Puts a door or window of this type in existing wall, starting at first and running toward +x or +y.
## Doors and windows it touches are replaced whole and refunded.
func place_opening_type(grid_id: int, level: int, first: Vector3i, def_id: StringName) -> BuildCheck:
	return _apply(_plan_opening(grid_id, level, first, def_id))


func check_place_opening_type(grid_id: int, level: int, first: Vector3i, def_id: StringName) -> BuildCheck:
	return _plan_opening(grid_id, level, first, def_id).result


## The plain door or window.
func place_opening(grid_id: int, level: int, edge: Vector3i, kind: BuildGrid.EdgeKind) -> BuildCheck:
	return _apply(_plan_opening(grid_id, level, edge, _plain_opening(kind)))


func check_place_opening(grid_id: int, level: int, edge: Vector3i, kind: BuildGrid.EdgeKind) -> BuildCheck:
	return _plan_opening(grid_id, level, edge, _plain_opening(kind)).result


## The edges an opening of this width would cover.
static func opening_edges(first: Vector3i, width: int) -> Array[Vector3i]:
	return Edges.run(first, width)


func place_object(grid_id: int, level: int, def_id: StringName, cell: Vector2i, rotation: int) -> BuildCheck:
	return _apply(_plan_object(grid_id, level, def_id, cell, rotation))


func check_place_object(grid_id: int, level: int, def_id: StringName, cell: Vector2i, rotation: int) -> BuildCheck:
	return _plan_object(grid_id, level, def_id, cell, rotation).result


func move_object(grid_id: int, object_id: int, level: int, cell: Vector2i, rotation: int) -> BuildCheck:
	return _apply(_plan_move(grid_id, object_id, level, cell, rotation))


func check_move_object(grid_id: int, object_id: int, level: int, cell: Vector2i, rotation: int) -> BuildCheck:
	return _plan_move(grid_id, object_id, level, cell, rotation).result


func remove_object(grid_id: int, object_id: int) -> BuildCheck:
	return _apply(_plan_remove_object(grid_id, object_id))


func check_remove_object(grid_id: int, object_id: int) -> BuildCheck:
	return _plan_remove_object(grid_id, object_id).result


## Takes out walls, along with any door or window in them.
func remove_edges(grid_id: int, level: int, edges: Array[Vector3i]) -> BuildCheck:
	return _apply(_plan_remove_edges(grid_id, level, edges))


func check_remove_edges(grid_id: int, level: int, edges: Array[Vector3i]) -> BuildCheck:
	return _plan_remove_edges(grid_id, level, edges).result


## Everything touching the area, including the walls on its border.
func bulldoze(grid_id: int, level: int, area: Rect2i) -> BuildCheck:
	return _apply(_plan_bulldoze(grid_id, level, area))


func check_bulldoze(grid_id: int, level: int, area: Rect2i) -> BuildCheck:
	return _plan_bulldoze(grid_id, level, area).result


static func line_edges(from_corner: Vector2i, to_corner: Vector2i) -> Array[Vector3i]:
	return Edges.line(from_corner, to_corner)


## Where the owner stands, in grid space. Nothing solid can then be built into them.
func set_owner_spot(grid_id: int, level: int, point: Vector2) -> void:
	_has_owner_spot = true
	_owner_grid_id = grid_id
	_owner_level = level
	_owner_point = point


## Free object that counts as old, for the starting shop. Skipped if unknown or it doesn't fit.
func add_starting_object(grid_id: int, level: int, def_id: StringName, cell: Vector2i, rotation: int) -> void:
	var grid: BuildGrid = _grid(grid_id)
	var def: ObjectDef = _defs.get(def_id)
	if grid == null or def == null:
		return
	if _placement_problem(grid, level, PlacedObject.rect_for(cell, def.size, rotation), -1) != "":
		return
	var object: PlacedObject = _make_object(grid, level, def, cell, rotation)
	object.id = _next_object_id
	_next_object_id += 1
	object.placed_tick = OLD_TICK
	grid.write_object(object)
	object_placed.emit(grid.id, object)


func _plan_area(grid_id: int, level: int, area: Rect2i, with_walls: bool, wall_id: StringName,
		floor_id: StringName) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var floor_def: StructureDef = _structure(floor_id, StructureDef.Kind.FLOOR)
	var wall_def: StructureDef = _structure(wall_id, StructureDef.Kind.WALL)
	if floor_def == null or (with_walls and wall_def == null):
		return _refuse(plan, UNKNOWN_ITEM)
	if area.size.x <= 0 or area.size.y <= 0:
		return _refuse(plan, NOTHING_SELECTED)
	if not _owns_area(plan.grid, area):
		return _refuse(plan, NOT_YOURS)
	plan.floor_id = floor_id
	plan.wall_id = wall_id
	var cost: int = 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			var there: StringName = plan.grid.get_floor_id(level, cell)
			# A room only fills in what is missing.
			if there == floor_id or (with_walls and there != &""):
				continue
			plan.add_floors.append(cell)
			cost += floor_def.unit_price()
			if there != &"":
				_refund(plan, _structures[there].unit_price(), plan.grid.floor_tick(level, cell))
	if with_walls:
		for edge: Vector3i in Edges.border(area):
			if plan.grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
				continue
			var problem: String = _new_wall_problem(plan.grid, level, edge)
			if problem != "":
				return _refuse(plan, problem)
			plan.add_walls.append(edge)
		cost += plan.add_walls.size() * wall_def.unit_price()
	return _price(plan, cost - _refunded(plan))


func _plan_walls(grid_id: int, level: int, edges: Array[Vector3i], wall_id: StringName) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var wall_def: StructureDef = _structure(wall_id, StructureDef.Kind.WALL)
	if wall_def == null:
		return _refuse(plan, UNKNOWN_ITEM)
	if edges.is_empty():
		return _refuse(plan, NOTHING_SELECTED)
	plan.wall_id = wall_id
	var cost: int = 0
	var seen: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in edges:
		if seen.has(edge):
			continue
		seen[edge] = true
		if not _owns_edge(plan.grid, edge):
			return _refuse(plan, NOT_YOURS)
		var there: StringName = plan.grid.get_wall_id(level, edge)
		if there == wall_id:
			continue
		if there == &"":
			var problem: String = _new_wall_problem(plan.grid, level, edge)
			if problem != "":
				return _refuse(plan, problem)
			plan.add_walls.append(edge)
			cost += wall_def.unit_price()
			continue
		if not wall_def.holds_openings and plan.grid.get_opening(level, edge) != null:
			continue
		plan.swap_walls.append(edge)
		cost += wall_def.unit_price()
		_refund(plan, _structures[there].unit_price(), plan.grid.wall_tick(level, edge))
	return _price(plan, cost - _refunded(plan))


func _plan_opening(grid_id: int, level: int, first: Vector3i, def_id: StringName) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var def: StructureDef = _structures.get(def_id)
	if def == null or (def.kind != StructureDef.Kind.DOOR and def.kind != StructureDef.Kind.WINDOW):
		return _refuse(plan, NOT_AN_OPENING)
	var edges: Array[Vector3i] = Edges.run(first, def.width)
	for edge: Vector3i in edges:
		if not _owns_edge(plan.grid, edge):
			return _refuse(plan, NOT_YOURS)
	for edge: Vector3i in edges:
		var wall: StringName = plan.grid.get_wall_id(level, edge)
		if wall == &"":
			return _refuse(plan, NEEDS_WALL)
		if not _structures[wall].holds_openings:
			return _refuse(plan, NO_OPENINGS_HERE)
	var there: GridOpening = plan.grid.get_opening(level, first)
	if there != null and there.def_id == def_id and there.first == first:
		return plan
	if _side_wall_between(plan.grid, level, edges):
		return _refuse(plan, WALL_IN_WAY)

	var cost: int = def.unit_price()
	var replaced: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in edges:
		var old: GridOpening = plan.grid.get_opening(level, edge)
		if old == null or replaced.has(old.first):
			continue
		replaced[old.first] = true
		_refund(plan, _structures[old.def_id].unit_price(), plan.grid.opening_tick(level, old.first))
		plan.clear_openings.append_array(old.edges())
	# A doorway that turns into wall or window must not close on the owner.
	for edge: Vector3i in plan.clear_openings:
		var stays_open: bool = def.kind == StructureDef.Kind.DOOR and edges.has(edge)
		if (not stays_open and plan.grid.get_edge(level, edge) == BuildGrid.EdgeKind.DOOR
				and _wall_hits_someone(plan.grid, level, edge)):
			return _refuse(plan, IN_THE_WAY_YOURSELF)
	plan.opening_edges = edges
	plan.opening = def
	return _price(plan, cost - _refunded(plan))


func _plan_object(grid_id: int, level: int, def_id: StringName, cell: Vector2i, rotation: int) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var def: ObjectDef = _defs.get(def_id)
	if def == null:
		return _refuse(plan, UNKNOWN_ITEM)
	var problem: String = _placement_problem(plan.grid, level, PlacedObject.rect_for(cell, def.size, rotation), -1)
	if problem != "":
		return _refuse(plan, problem)
	if _someone_touches(plan.grid.id, level, BuildGrid.rect_of(PlacedObject.rect_for(cell, def.size, rotation)), 0.0):
		return _refuse(plan, IN_THE_WAY_YOURSELF)
	plan.new_object = _make_object(plan.grid, level, def, cell, rotation)
	return _price(plan, def.price)


func _plan_move(grid_id: int, object_id: int, level: int, cell: Vector2i, rotation: int) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var object: PlacedObject = plan.grid.get_object(object_id)
	if object == null:
		return _refuse(plan, GONE)
	if not _owns_area(plan.grid, object.footprint()):
		return _refuse(plan, NOT_YOURS)
	var target: Rect2i = PlacedObject.rect_for(cell, object.size, rotation)
	var problem: String = _placement_problem(plan.grid, level, target, object_id)
	if problem != "":
		return _refuse(plan, problem)
	if _someone_touches(plan.grid.id, level, BuildGrid.rect_of(target), 0.0):
		return _refuse(plan, IN_THE_WAY_YOURSELF)
	plan.moved = object
	plan.to_level = level
	plan.to_cell = cell
	plan.to_rotation = posmod(rotation, 4)
	plan.result.object_id = object_id
	return plan


func _plan_remove_object(grid_id: int, object_id: int) -> Plan:
	var plan: Plan = _start(grid_id, 0)
	if not plan.result.ok:
		return plan
	var object: PlacedObject = plan.grid.get_object(object_id)
	if object == null:
		return _refuse(plan, GONE)
	if not _owns_area(plan.grid, object.footprint()):
		return _refuse(plan, NOT_YOURS)
	plan.level = object.level
	plan.drop_objects.append(object)
	plan.result.object_id = object_id
	_refund(plan, object.price_paid, object.placed_tick)
	return _price(plan, -_refunded(plan))


func _plan_remove_edges(grid_id: int, level: int, edges: Array[Vector3i]) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var seen: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in edges:
		if not _owns_edge(plan.grid, edge):
			return _refuse(plan, NOT_YOURS)
		_take_wall(plan, edge, seen)
	if plan.drop_walls.is_empty():
		return _refuse(plan, NOTHING_TO_REMOVE)
	return _price(plan, -_refunded(plan))


func _plan_bulldoze(grid_id: int, level: int, area: Rect2i) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	if area.size.x <= 0 or area.size.y <= 0:
		return _refuse(plan, NOTHING_SELECTED)
	if not _owns_area(plan.grid, area):
		return _refuse(plan, NOT_YOURS)
	for object: PlacedObject in plan.grid.get_objects_in(level, area):
		plan.drop_objects.append(object)
		_refund(plan, object.price_paid, object.placed_tick)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			var there: StringName = plan.grid.get_floor_id(level, cell)
			if there != &"":
				plan.drop_floors.append(cell)
				_refund(plan, _structures[there].unit_price(), plan.grid.floor_tick(level, cell))
	var edges: Array[Vector3i] = Edges.border(area)
	edges.append_array(Edges.inside(area))
	var seen: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in edges:
		_take_wall(plan, edge, seen)
	if plan.drop_objects.is_empty() and plan.drop_floors.is_empty() and plan.drop_walls.is_empty():
		return _refuse(plan, NOTHING_TO_REMOVE)
	return _price(plan, -_refunded(plan))


## Plans the removal of the wall here, with the whole of any opening in it, and counts their refunds.
## The wall and the opening are each refunded by their own age.
func _take_wall(plan: Plan, edge: Vector3i, seen: Dictionary[Vector3i, bool]) -> void:
	if seen.has(edge) or plan.grid.get_edge(plan.level, edge) == BuildGrid.EdgeKind.NONE:
		return
	var edges: Array[Vector3i] = [edge]
	var opening: GridOpening = plan.grid.get_opening(plan.level, edge)
	if opening != null:
		edges = opening.edges()
		_refund(plan, _structures[opening.def_id].unit_price(), plan.grid.opening_tick(plan.level, opening.first))
	for part: Vector3i in edges:
		seen[part] = true
		plan.drop_walls.append(part)
		var wall: StructureDef = _structures[plan.grid.get_wall_id(plan.level, part)]
		_refund(plan, wall.unit_price(), plan.grid.wall_tick(plan.level, part))


## Carries out an accepted plan, settles the money, then reports what changed.
func _apply(plan: Plan) -> BuildCheck:
	if not plan.result.ok:
		return plan.result
	var grid: BuildGrid = plan.grid
	var level: int = plan.level
	var now: int = _clock.ticks
	var dirty: Dictionary[int, Rect2i] = {}

	for object: PlacedObject in plan.drop_objects:
		_touch(dirty, object.level, object.footprint())
		grid.erase_object(object)
	for edge: Vector3i in plan.drop_walls:
		_touch_edge(dirty, level, edge)
		grid.write_wall(level, edge, BuildGrid.EdgeKind.NONE, 0)
	for cell: Vector2i in plan.drop_floors:
		_touch(dirty, level, Rect2i(cell, Vector2i.ONE))
		grid.write_floor(level, cell, BuildGrid.FloorKind.NONE, 0)
	for cell: Vector2i in plan.add_floors:
		_touch(dirty, level, Rect2i(cell, Vector2i.ONE))
		grid.write_floor(level, cell, BuildGrid.FloorKind.BASIC, now, plan.floor_id)
	for edge: Vector3i in plan.add_walls:
		_touch_edge(dirty, level, edge)
		grid.write_wall(level, edge, BuildGrid.EdgeKind.WALL, now, plan.wall_id)
	for edge: Vector3i in plan.swap_walls:
		_touch_edge(dirty, level, edge)
		grid.write_wall_type(level, edge, plan.wall_id, now)
	for edge: Vector3i in plan.clear_openings:
		_touch_edge(dirty, level, edge)
		grid.write_opening(level, edge, BuildGrid.EdgeKind.WALL, now)
	if plan.opening != null:
		var kind: BuildGrid.EdgeKind = (BuildGrid.EdgeKind.DOOR if plan.opening.kind == StructureDef.Kind.DOOR
				else BuildGrid.EdgeKind.WINDOW)
		for i: int in plan.opening_edges.size():
			_touch_edge(dirty, level, plan.opening_edges[i])
			grid.write_opening(level, plan.opening_edges[i], kind, now, plan.opening.id, i)
	if plan.new_object != null:
		plan.new_object.id = _next_object_id
		_next_object_id += 1
		plan.new_object.placed_tick = now
		plan.result.object_id = plan.new_object.id
		_touch(dirty, level, plan.new_object.footprint())
		grid.write_object(plan.new_object)
	if plan.moved != null:
		var object: PlacedObject = plan.moved
		_touch(dirty, object.level, object.footprint())
		grid.erase_object(object)
		object.level = plan.to_level
		object.cell = plan.to_cell
		object.rotation = plan.to_rotation
		grid.write_object(object)
		_touch(dirty, object.level, object.footprint())

	# Before the money moves, as its listeners may already ask about the new layout.
	for changed_level: int in dirty:
		grid.changed_first.emit(changed_level, dirty[changed_level])
	for object: PlacedObject in plan.drop_objects:
		object_removed.emit(grid.id, object)
	if plan.new_object != null:
		object_placed.emit(grid.id, plan.new_object)
	if plan.moved != null:
		object_moved.emit(grid.id, plan.moved)
	if plan.result.cost > 0:
		_money.pay(plan.result.cost, &"building")
	else:
		_money.earn(-plan.result.cost, &"refund")
	for changed_level: int in dirty:
		grid.changed.emit(changed_level, dirty[changed_level])
	return plan.result


func _start(grid_id: int, level: int) -> Plan:
	var plan := Plan.new()
	plan.grid = _grid(grid_id)
	plan.level = level
	if plan.grid == null:
		return _refuse(plan, NO_GRID)
	if level < 0:
		return _refuse(plan, BELOW_GROUND)
	return plan


func _refuse(plan: Plan, why: String) -> Plan:
	plan.result = BuildCheck.refused(why)
	return plan


func _price(plan: Plan, cost: int) -> Plan:
	plan.result.cost = cost
	if cost > 0 and not _money.can_pay(cost):
		plan.result = BuildCheck.refused(NO_MONEY, cost)
	return plan


func _grid(grid_id: int) -> BuildGrid:
	for grid: BuildGrid in _grids:
		if grid.id == grid_id:
			return grid
	return null


func _make_object(grid: BuildGrid, level: int, def: ObjectDef, cell: Vector2i, rotation: int) -> PlacedObject:
	var object := PlacedObject.new()
	object.def_id = def.id
	object.grid_id = grid.id
	object.level = level
	object.cell = cell
	object.rotation = posmod(rotation, 4)
	object.size = def.size
	object.price_paid = def.price
	return object


func _owns_area(grid: BuildGrid, area: Rect2i) -> bool:
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if not grid.is_owned(Vector2i(x, y)):
				return false
	return true


## An edge is yours if the land on either side of it is, so border walls are allowed.
func _owns_edge(grid: BuildGrid, edge: Vector3i) -> bool:
	if not Edges.is_valid(edge):
		return false
	var sides: Array[Vector2i] = Edges.cells(edge)
	return grid.is_owned(sides[0]) or grid.is_owned(sides[1])


## True if a wall here would run through the middle of an object.
func _splits_object(grid: BuildGrid, level: int, edge: Vector3i) -> bool:
	var sides: Array[Vector2i] = Edges.cells(edge)
	var first: int = grid.get_object_at(level, sides[0])
	return first != -1 and first == grid.get_object_at(level, sides[1])


## Why an object can't stand on these cells, or "" if it can. ignore_id is the object being moved.
func _placement_problem(grid: BuildGrid, level: int, rect: Rect2i, ignore_id: int) -> String:
	if level < 0:
		return BELOW_GROUND
	if not _owns_area(grid, rect):
		return NOT_YOURS
	for y: int in range(rect.position.y, rect.end.y):
		for x: int in range(rect.position.x, rect.end.x):
			var there: int = grid.get_object_at(level, Vector2i(x, y))
			if there != -1 and there != ignore_id:
				return OCCUPIED
	for edge: Vector3i in Edges.inside(rect):
		if grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
			return WALL_IN_WAY
	return ""


## Whether anyone's body overlaps this area of grid space, grown by margin. Only the owner for now.
## Merely touching its side doesn't count, so standing flush against a spot leaves it free.
func _someone_touches(grid_id: int, level: int, area: Rect2, margin: float) -> bool:
	if not _has_owner_spot or grid_id != _owner_grid_id or level != _owner_level:
		return false
	var nearest: Vector2 = _owner_point.clamp(area.position, area.end)
	return _owner_point.distance_to(nearest) < SimTuning.OWNER_RADIUS + margin - SimTuning.BODY_SLACK


func _wall_hits_someone(grid: BuildGrid, level: int, edge: Vector3i) -> bool:
	var along: Vector2 = Vector2.RIGHT if edge.z == Edges.NORTH else Vector2.DOWN
	var start: Vector2 = BuildGrid.corner(Vector2i(edge.x, edge.y))
	var line := Rect2(start, Vector2.ZERO).expand(start + along * BuildGrid.CELL)
	return _someone_touches(grid.id, level, line, SimTuning.WALL_THICKNESS / 2.0)


## The type with this id, or null if there is none of that kind.
func _structure(def_id: StringName, kind: StructureDef.Kind) -> StructureDef:
	var def: StructureDef = _structures.get(def_id)
	return def if def != null and def.kind == kind else null


func _plain_opening(kind: BuildGrid.EdgeKind) -> StringName:
	match kind:
		BuildGrid.EdgeKind.DOOR:
			return &"door"
		BuildGrid.EdgeKind.WINDOW:
			return &"window"
	return &""


## Why a wall can't go on this empty edge, or "".
func _new_wall_problem(grid: BuildGrid, level: int, edge: Vector3i) -> String:
	if _splits_object(grid, level, edge):
		return OBJECT_IN_WAY
	if _wall_hits_someone(grid, level, edge):
		return IN_THE_WAY_YOURSELF
	if _meets_wide_opening(grid, level, edge):
		return WALL_IN_WAY
	return ""


## True if a wall here would end on a wide opening, between two of its edges.
func _meets_wide_opening(grid: BuildGrid, level: int, edge: Vector3i) -> bool:
	var other: int = Edges.WEST if edge.z == Edges.NORTH else Edges.NORTH
	for end: Vector3i in Edges.run(edge, 2):
		if grid.opening_offset(level, Vector3i(end.x, end.y, other)) > 0:
			return true
	return false


## True if a wall meets an opening over these edges between two of them.
func _side_wall_between(grid: BuildGrid, level: int, edges: Array[Vector3i]) -> bool:
	var other: int = Edges.WEST if edges[0].z == Edges.NORTH else Edges.NORTH
	# One edge further along the side wall's own direction.
	var across: Vector3i = Vector3i(0, 1, 0) if other == Edges.WEST else Vector3i(1, 0, 0)
	for i: int in range(1, edges.size()):
		var after := Vector3i(edges[i].x, edges[i].y, other)
		if (grid.get_edge(level, after) != BuildGrid.EdgeKind.NONE
				or grid.get_edge(level, after - across) != BuildGrid.EdgeKind.NONE):
			return true
	return false


## Counts one thing that gets money back.
func _refund(plan: Plan, price_paid: int, placed_tick: int) -> void:
	var age_minutes: float = (_clock.ticks - placed_tick) * Clock.MINUTES_PER_TICK
	if age_minutes <= BuildPrices.FULL_REFUND_MINUTES + 0.001:
		plan.full_refunds += price_paid
	else:
		plan.late_refunds += price_paid


## What the whole action gets back: the full price up to FULL_REFUND_MINUTES after buying, then a share
## of it. Rounded down once, on the total, so that whole meters give exact amounts.
func _refunded(plan: Plan) -> int:
	return plan.full_refunds + floori(plan.late_refunds * BuildPrices.LATE_REFUND)


func _touch(dirty: Dictionary[int, Rect2i], level: int, area: Rect2i) -> void:
	dirty[level] = dirty[level].merge(area) if dirty.has(level) else area


func _touch_edge(dirty: Dictionary[int, Rect2i], level: int, edge: Vector3i) -> void:
	for cell: Vector2i in Edges.cells(edge):
		_touch(dirty, level, Rect2i(cell, Vector2i.ONE))
