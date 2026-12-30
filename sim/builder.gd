class_name Builder
extends RefCounted
## The only way to change a grid during play.
##
## Every action first makes a plan without touching anything. check_ returns the plan's answer, and
## the real call also carries the plan out, so both always agree and nothing happens halfway.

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
	var opening_edge: Vector3i
	var opening: BuildGrid.EdgeKind = BuildGrid.EdgeKind.NONE
	var new_object: PlacedObject
	var moved: PlacedObject
	var to_level: int = 0
	var to_cell: Vector2i
	var to_rotation: int = 0


var _grids: Array[BuildGrid]
var _money: Money
var _clock: Clock
var _defs: Dictionary[StringName, ObjectDef]
var _next_object_id: int = 1
## Where the owner stands, unknown until set_owner_spot().
var _has_owner_spot: bool = false
var _owner_grid_id: int = 0
var _owner_level: int = 0
var _owner_point: Vector2


func _init(grids: Array[BuildGrid], money: Money, clock: Clock, defs: Dictionary[StringName, ObjectDef]) -> void:
	_grids = grids
	_money = money
	_clock = clock
	_defs = defs


## Floor over the area plus walls around it. Only missing parts are built and charged.
func place_room(grid_id: int, level: int, area: Rect2i) -> BuildCheck:
	return _apply(_plan_area(grid_id, level, area, true))


func check_place_room(grid_id: int, level: int, area: Rect2i) -> BuildCheck:
	return _plan_area(grid_id, level, area, true).result


func place_floor(grid_id: int, level: int, area: Rect2i) -> BuildCheck:
	return _apply(_plan_area(grid_id, level, area, false))


func check_place_floor(grid_id: int, level: int, area: Rect2i) -> BuildCheck:
	return _plan_area(grid_id, level, area, false).result


func place_walls(grid_id: int, level: int, edges: Array[Vector3i]) -> BuildCheck:
	return _apply(_plan_walls(grid_id, level, edges))


func check_place_walls(grid_id: int, level: int, edges: Array[Vector3i]) -> BuildCheck:
	return _plan_walls(grid_id, level, edges).result


## Puts a door or window in a wall. Swapping one for the other refunds the old one.
func place_opening(grid_id: int, level: int, edge: Vector3i, kind: BuildGrid.EdgeKind) -> BuildCheck:
	return _apply(_plan_opening(grid_id, level, edge, kind))


func check_place_opening(grid_id: int, level: int, edge: Vector3i, kind: BuildGrid.EdgeKind) -> BuildCheck:
	return _plan_opening(grid_id, level, edge, kind).result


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


func _plan_area(grid_id: int, level: int, area: Rect2i, with_walls: bool) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	if area.size.x <= 0 or area.size.y <= 0:
		return _refuse(plan, NOTHING_SELECTED)
	if not _owns_area(plan.grid, area):
		return _refuse(plan, NOT_YOURS)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if plan.grid.get_floor(level, Vector2i(x, y)) == BuildGrid.FloorKind.NONE:
				plan.add_floors.append(Vector2i(x, y))
	if with_walls:
		for edge: Vector3i in Edges.border(area):
			if plan.grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
				continue
			if _splits_object(plan.grid, level, edge):
				return _refuse(plan, OBJECT_IN_WAY)
			if _wall_hits_someone(plan.grid, level, edge):
				return _refuse(plan, IN_THE_WAY_YOURSELF)
			plan.add_walls.append(edge)
	return _price(plan, plan.add_floors.size() * BuildPrices.FLOOR + plan.add_walls.size() * BuildPrices.WALL)


func _plan_walls(grid_id: int, level: int, edges: Array[Vector3i]) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	if edges.is_empty():
		return _refuse(plan, NOTHING_SELECTED)
	var seen: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in edges:
		if seen.has(edge):
			continue
		seen[edge] = true
		if not _owns_edge(plan.grid, edge):
			return _refuse(plan, NOT_YOURS)
		if plan.grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
			continue
		if _splits_object(plan.grid, level, edge):
			return _refuse(plan, OBJECT_IN_WAY)
		if _wall_hits_someone(plan.grid, level, edge):
			return _refuse(plan, IN_THE_WAY_YOURSELF)
		plan.add_walls.append(edge)
	return _price(plan, plan.add_walls.size() * BuildPrices.WALL)


func _plan_opening(grid_id: int, level: int, edge: Vector3i, kind: BuildGrid.EdgeKind) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	if kind != BuildGrid.EdgeKind.DOOR and kind != BuildGrid.EdgeKind.WINDOW:
		return _refuse(plan, NOT_AN_OPENING)
	if not _owns_edge(plan.grid, edge):
		return _refuse(plan, NOT_YOURS)
	var current: BuildGrid.EdgeKind = plan.grid.get_edge(level, edge)
	if current == BuildGrid.EdgeKind.NONE:
		return _refuse(plan, NEEDS_WALL)
	if current == kind:
		return plan
	plan.opening_edge = edge
	plan.opening = kind
	var cost: int = _opening_price(kind)
	if current != BuildGrid.EdgeKind.WALL:
		cost -= _refund(_opening_price(current), plan.grid.opening_tick(level, edge))
	return _price(plan, cost)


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
	if _someone_touches(plan.grid.id, level, Rect2(PlacedObject.rect_for(cell, def.size, rotation)), 0.0):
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
	if _someone_touches(plan.grid.id, level, Rect2(target), 0.0):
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
	return _price(plan, -_refund(object.price_paid, object.placed_tick))


func _plan_remove_edges(grid_id: int, level: int, edges: Array[Vector3i]) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	var seen: Dictionary[Vector3i, bool] = {}
	var refund: int = 0
	for edge: Vector3i in edges:
		if seen.has(edge):
			continue
		seen[edge] = true
		if not _owns_edge(plan.grid, edge):
			return _refuse(plan, NOT_YOURS)
		if plan.grid.get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
			continue
		plan.drop_walls.append(edge)
		refund += _edge_refund(plan.grid, level, edge)
	if plan.drop_walls.is_empty():
		return _refuse(plan, NOTHING_TO_REMOVE)
	return _price(plan, -refund)


func _plan_bulldoze(grid_id: int, level: int, area: Rect2i) -> Plan:
	var plan: Plan = _start(grid_id, level)
	if not plan.result.ok:
		return plan
	if area.size.x <= 0 or area.size.y <= 0:
		return _refuse(plan, NOTHING_SELECTED)
	if not _owns_area(plan.grid, area):
		return _refuse(plan, NOT_YOURS)
	var refund: int = 0
	for object: PlacedObject in plan.grid.get_objects_in(level, area):
		plan.drop_objects.append(object)
		refund += _refund(object.price_paid, object.placed_tick)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if plan.grid.get_floor(level, cell) != BuildGrid.FloorKind.NONE:
				plan.drop_floors.append(cell)
				refund += _refund(BuildPrices.FLOOR, plan.grid.floor_tick(level, cell))
	var edges: Array[Vector3i] = Edges.border(area)
	edges.append_array(Edges.inside(area))
	for edge: Vector3i in edges:
		if plan.grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
			plan.drop_walls.append(edge)
			refund += _edge_refund(plan.grid, level, edge)
	if plan.drop_objects.is_empty() and plan.drop_floors.is_empty() and plan.drop_walls.is_empty():
		return _refuse(plan, NOTHING_TO_REMOVE)
	return _price(plan, -refund)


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
		grid.write_floor(level, cell, BuildGrid.FloorKind.BASIC, now)
	for edge: Vector3i in plan.add_walls:
		_touch_edge(dirty, level, edge)
		grid.write_wall(level, edge, BuildGrid.EdgeKind.WALL, now)
	if plan.opening != BuildGrid.EdgeKind.NONE:
		_touch_edge(dirty, level, plan.opening_edge)
		grid.write_opening(level, plan.opening_edge, plan.opening, now)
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
	var line := Rect2(Vector2(edge.x, edge.y), Vector2.ZERO).expand(Vector2(edge.x, edge.y) + along)
	return _someone_touches(grid.id, level, line, SimTuning.WALL_THICKNESS / 2.0)


func _opening_price(kind: BuildGrid.EdgeKind) -> int:
	return BuildPrices.DOOR if kind == BuildGrid.EdgeKind.DOOR else BuildPrices.WINDOW


## Full price up to FULL_REFUND_MINUTES after buying, then a share of it, rounded down.
func _refund(price_paid: int, placed_tick: int) -> int:
	var age_minutes: float = (_clock.ticks - placed_tick) * Clock.MINUTES_PER_TICK
	if age_minutes <= BuildPrices.FULL_REFUND_MINUTES + 0.001:
		return price_paid
	return floori(price_paid * BuildPrices.LATE_REFUND)


## The wall and any opening in it, each by its own age.
func _edge_refund(grid: BuildGrid, level: int, edge: Vector3i) -> int:
	var total: int = _refund(BuildPrices.WALL, grid.wall_tick(level, edge))
	var kind: BuildGrid.EdgeKind = grid.get_edge(level, edge)
	if kind == BuildGrid.EdgeKind.DOOR or kind == BuildGrid.EdgeKind.WINDOW:
		total += _refund(_opening_price(kind), grid.opening_tick(level, edge))
	return total


func _touch(dirty: Dictionary[int, Rect2i], level: int, area: Rect2i) -> void:
	dirty[level] = dirty[level].merge(area) if dirty.has(level) else area


func _touch_edge(dirty: Dictionary[int, Rect2i], level: int, edge: Vector3i) -> void:
	for cell: Vector2i in Edges.cells(edge):
		_touch(dirty, level, Rect2i(cell, Vector2i.ONE))
