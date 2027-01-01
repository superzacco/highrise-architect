class_name Paths
extends RefCounted
## Walking routes for people, per grid and level.
##
## People are 1 m wide, two cells, so routes run over cell corners: every Vector2i here is a corner, at
## BuildGrid.corner() of it. Someone can be at a corner if its four cells are free and no wall or closed
## edge runs between them. A step to a neighboring corner is then clear all the way, and a diagonal one
## is when all four corners of its square are. A doorway is a corner inside a door, between two edges
## of the same door.
##
## Two levels. Each level is split into regions (corners joined without entering or leaving a
## doorway), and regions that touch are linked; linked regions form a component, which answers
## can_reach(). Doorways are regions of their own, so a room's region ends at its doors. Stairs,
## elevators and connectors are later more links. Routes come from a distance field per set of goals,
## cached and shared by everyone going there.
##
## A build change updates only the corners around it. Cached fields are repaired when next used, to the
## exact values a fresh search would give, so results never depend on what was cached.

## Walking cost of a step in whole numbers, so that repaired and fresh fields match exactly.
const STRAIGHT := 100000
const DIAGONAL := 141421
const UNREACHED := 0x7fffffff
## Low bits of a queue entry hold the corner, the rest its distance.
const CELL_BITS := 20
const CELL_MASK := (1 << CELL_BITS) - 1
## Edits remembered per level. A field further behind than this is searched afresh.
const EDIT_LOG := 32

# Directions, in bit order: north, east, south, west, then north-east, south-east, south-west, north-west.
const N := 1
const E := 2
const S := 4
const W := 8
const NE := 16
const SE := 32
const SW := 64
const NW := 128
# Next-step codes besides 1 to 8 for a direction.
const UNKNOWN_STEP := 0
const ARRIVED := 9
# Bits of Level.edges. CONTINUES means the edge is part of the same door as the one before it.
const NORTH_BLOCKS := 1
const WEST_BLOCKS := 2
const NORTH_DOOR := 4
const WEST_DOOR := 8
const NORTH_CONTINUES := 16
const WEST_CONTINUES := 32


class Level:
	extends RefCounted
	var grid: BuildGrid
	var level: int
	var width: int
	var height: int
	## Per cell: whether it is free to stand over, and what its north and west edge do.
	var free := PackedByteArray()
	var edges := PackedByteArray()
	## Per cell: which object stands there and how it is turned, 0 for none. Only for version().
	var objects := PackedInt32Array()
	## Per corner, numbered like the cell it is the low corner of. Row and column 0 are never walkable.
	var walkable := PackedByteArray()
	## Whether a wall or closed edge ends at or passes through the corner.
	var walled := PackedByteArray()
	var doorway := PackedByteArray()
	## Which of the eight moves out of each corner are allowed.
	var moves := PackedByteArray()
	var points := PackedVector2Array()
	## Offset in corners for each direction.
	var offsets := PackedInt32Array()
	## Offsets of the straight and the diagonal moves, indexed by the low and high half of a move mask.
	var straight: Array[PackedInt32Array] = []
	var diagonal: Array[PackedInt32Array] = []
	var version: int = 1
	## Changed corners of each of the latest edits. The first one brought serial first_edit to the next.
	var edits: Array[PackedInt32Array] = []
	var first_edit: int = 0
	## Region id of each corner, -1 if not walkable.
	var region := PackedInt32Array()
	var region_cells: Dictionary[int, PackedInt32Array] = {}
	## For each region, the corners next to it that belong to another.
	var region_links: Dictionary[int, PackedInt32Array] = {}
	var component: Dictionary[int, int] = {}
	var next_region: int = 0
	## Corners whose region may be wrong.
	var relabel: Dictionary[int, bool] = {}
	var fields: Dictionary[Array, Field] = {}
	## Whether staff doors are open in this copy of the level.
	var staff: bool = false
	## Cells with a staff door on their north or west edge, as door bits. Kept by the public copy only.
	var staff_doors: Dictionary[int, int] = {}


class Field:
	extends RefCounted
	## Walking cost to the nearest goal.
	var dist := PackedInt32Array()
	## Next step towards it, filled in as paths are asked for.
	var next := PackedByteArray()
	## Goal corners in index order, walkable or not.
	var goals := PackedInt32Array()
	var serial: int = 0
	var used: int = 0


## Most distance fields kept at once, over all levels. Each is 5 bytes per cell of its grid.
var max_fields: int = 256
## An old field is searched afresh, not repaired, once more than one corner in this many is affected,
## which is where repairing stops being the quicker of the two.
var repair_limit: int = 16

var _grids: Array[BuildGrid]
var _defs: Dictionary[StringName, ObjectDef]
## Keyed by grid id, level and 1 for staff. A level with a staff door has a second copy for staff,
## made when first asked; without one, everyone shares the public copy.
var _levels: Dictionary[Vector3i, Level] = {}
var _field_count: int = 0
var _use_counter: int = 0
## For each move mask, its directions in the order a path prefers them.
var _preferred: Array[PackedByteArray] = []


func _init(world_grids: Array[BuildGrid], object_defs: Dictionary[StringName, ObjectDef]) -> void:
	_grids = world_grids
	_defs = object_defs
	for mask: int in 256:
		var list := PackedByteArray()
		for direction: int in [4, 5, 6, 7, 0, 1, 2, 3]:
			if mask & (1 << direction):
				list.append(direction)
		_preferred.append(list)


## Whether someone can be at this corner. Staff doors are closed.
func is_walkable(grid_id: int, level: int, corner: Vector2i) -> bool:
	var state: Level = _state(grid_id, level)
	return state != null and _inside(state, corner) and state.walkable[corner.y * state.width + corner.x] != 0


## Staff doors are closed unless staff is true, here and in can_reach() and distance().
## Corners in grid-local meters, from the next one to the nearest reachable goal. Empty when already
## there or unreachable. From a corner that isn't walkable, it first leads to the nearest one that is,
## step by step around walls.
func find_path(grid_id: int, level: int, from: Vector2i, goals: Array[Vector2i],
		staff: bool = false) -> PackedVector2Array:
	var path := PackedVector2Array()
	var state: Level = _state(grid_id, level, staff)
	if state == null or not _inside(state, from):
		return path
	var field: Field = _field(state, goals)
	var at: int = from.y * state.width + from.x
	if state.walkable[at] == 0:
		var parents: Dictionary[int, int] = {}
		at = _closest(field, _escape(state, from, goals, parents))
		if at < 0:
			return path
		for corner: int in _way_out(parents, at):
			path.append(state.points[corner])
	if field.dist[at] == UNREACHED:
		return path
	# Locals are quicker to read than members. field.next is written below, so it stays where it is.
	var offsets: PackedInt32Array = state.offsets
	var points: PackedVector2Array = state.points
	var step: int = field.next[at]
	while step != ARRIVED:
		if step == UNKNOWN_STEP:
			step = _choose_step(state, field, at)
		else:
			at += offsets[step - 1]
			path.append(points[at])
			step = field.next[at]
	return path


## Whether any goal can be walked to. Much cheaper than find_path, as it only compares components.
func can_reach(grid_id: int, level: int, from: Vector2i, goals: Array[Vector2i], staff: bool = false) -> bool:
	var state: Level = _state(grid_id, level, staff)
	if state == null or not _inside(state, from):
		return false
	var at: int = from.y * state.width + from.x
	if state.walkable[at] == 0:
		var parents: Dictionary[int, int] = {}
		return not _escape(state, from, goals, parents).is_empty()
	_update_regions(state)
	var own: int = state.component[state.region[at]]
	for goal: Vector2i in goals:
		if not _inside(state, goal):
			continue
		var found: int = state.region[goal.y * state.width + goal.x]
		if found >= 0 and state.component[found] == own:
			return true
	return false


## Walking meters to the nearest goal, INF when unreachable.
func distance(grid_id: int, level: int, from: Vector2i, goals: Array[Vector2i], staff: bool = false) -> float:
	var state: Level = _state(grid_id, level, staff)
	if state == null or not _inside(state, from):
		return INF
	var field: Field = _field(state, goals)
	var at: int = from.y * state.width + from.x
	var extra: float = 0.0
	if state.walkable[at] == 0:
		var start: int = at
		var parents: Dictionary[int, int] = {}
		at = _closest(field, _escape(state, from, goals, parents))
		if at < 0:
			return INF
		# Each step of the way out is one cell long. Through a wall there are no steps, just the gap.
		if parents.has(at):
			extra = _way_out(parents, at).size() * BuildGrid.CELL
		else:
			extra = state.points[at].distance_to(state.points[start])
	var cost: int = field.dist[at]
	return INF if cost == UNREACHED else extra + float(cost) / STRAIGHT * BuildGrid.CELL


## Walkable corners from which to use the object, facing it with the body against it: in front of it,
## or on any side if the front has none. A staff door counts as a wall unless staff is true.
func stand_cells(grid_id: int, object: PlacedObject, staff: bool = false) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var state: Level = _state(grid_id, object.level, staff)
	if state == null:
		return result
	# Quarter turns are clockwise from above, and the unturned front faces +Z, which is +y here.
	var sides: Array[Vector2i] = [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0)]
	var front: int = posmod(object.rotation, 4)
	_add_side(state, object.footprint(), sides[front], result)
	if result.is_empty():
		for turn: int in range(1, 4):
			_add_side(state, object.footprint(), sides[(front + turn) % 4], result)
	return result


## Goes up with any change that can affect walking on this level. A path taken at an older version
## may run into something, so its holder should ask again. One number for staff and public alike.
func version(grid_id: int, level: int) -> int:
	var state: Level = _state(grid_id, level)
	return 0 if state == null else state.version


## The corners along one side of a footprint, one body half-width out, whose middle is in front of it.
func _add_side(state: Level, rect: Rect2i, side: Vector2i, into: Array[Vector2i]) -> void:
	var along: int = rect.size.x if side.x == 0 else rect.size.y
	for i: int in along + 1:
		var corner := Vector2i(rect.position.x + i, rect.end.y + 1 if side.y > 0 else rect.position.y - 1)
		if side.x != 0:
			corner = Vector2i(rect.end.x + 1 if side.x > 0 else rect.position.x - 1, rect.position.y + i)
		if not _inside(state, corner) or state.walkable[corner.y * state.width + corner.x] == 0:
			continue
		if _face_open(state, rect, side, i):
			into.append(corner)


## Whether no wall lies along the part of the object's side that someone at place i along it faces.
func _face_open(state: Level, rect: Rect2i, side: Vector2i, i: int) -> bool:
	var along: int = rect.size.x if side.x == 0 else rect.size.y
	for k: int in range(maxi(i - 1, 0), mini(i + 1, along)):
		var edge: Vector3i
		if side.x == 0:
			var cell := Vector2i(rect.position.x + k, rect.end.y - 1 if side.y > 0 else rect.position.y)
			edge = Edges.between(cell, cell + side)
		else:
			var cell := Vector2i(rect.end.x - 1 if side.x > 0 else rect.position.x, rect.position.y + k)
			edge = Edges.between(cell, cell + side)
		var blocks: int = NORTH_BLOCKS if edge.z == Edges.NORTH else WEST_BLOCKS
		if state.edges[edge.y * state.width + edge.x] & blocks:
			return false
	return true


func _inside(state: Level, corner: Vector2i) -> bool:
	return corner.x >= 0 and corner.y >= 0 and corner.x < state.width and corner.y < state.height


func _state(grid_id: int, level: int, staff: bool = false) -> Level:
	var state: Level = _levels.get(Vector3i(grid_id, level, 0))
	if state == null:
		if level < 0:
			return null
		for grid: BuildGrid in _grids:
			if grid.id == grid_id:
				state = _make_level(grid, level, false)
				break
	if not staff or state == null or state.staff_doors.is_empty():
		return state
	var own: Level = _levels.get(Vector3i(grid_id, level, 1))
	return own if own != null else _make_level(state.grid, level, true)


func _make_level(grid: BuildGrid, level: int, staff: bool) -> Level:
	var listener: Callable = _on_grid_changed.bind(grid.id)
	if not grid.changed_first.is_connected(listener):
		grid.changed_first.connect(listener)
	var state := Level.new()
	state.grid = grid
	state.level = level
	state.staff = staff
	state.width = grid.size.x
	state.height = grid.size.y
	var count: int = state.width * state.height
	state.free.resize(count)
	state.edges.resize(count)
	state.objects.resize(count)
	state.walkable.resize(count)
	state.walled.resize(count)
	state.doorway.resize(count)
	state.moves.resize(count)
	state.region.resize(count)
	state.region.fill(-1)
	state.points.resize(count)
	var w: int = state.width
	state.offsets = PackedInt32Array([-w, 1, w, -1, -w + 1, w + 1, w - 1, -w - 1])
	for half: int in 16:
		var straight := PackedInt32Array()
		var diagonal := PackedInt32Array()
		for direction: int in 4:
			if half & (1 << direction):
				straight.append(state.offsets[direction])
				diagonal.append(state.offsets[direction + 4])
		state.straight.append(straight)
		state.diagonal.append(diagonal)
	for i: int in count:
		@warning_ignore("integer_division")
		var cell := Vector2i(i % w, i / w)
		state.points[i] = BuildGrid.corner(cell)
		_read_cell(state, cell)
	for i: int in count:
		_read_corner(state, i)
		state.relabel[i] = true
	for i: int in count:
		state.moves[i] = _moves_of(state, i)
	_levels[Vector3i(grid.id, level, int(staff))] = state
	return state


## Copies what matters for walking out of the grid.
func _read_cell(state: Level, cell: Vector2i) -> void:
	var grid: BuildGrid = state.grid
	var level: int = state.level
	var open: bool = level == 0 or grid.get_floor(level, cell) != BuildGrid.FloorKind.NONE
	var stands: int = 0
	var object_id: int = grid.get_object_at(level, cell)
	if object_id != -1:
		var object: PlacedObject = grid.get_object(object_id)
		stands = object_id * 4 + object.rotation
		var def: ObjectDef = _defs.get(object.def_id)
		open = open and def != null and not def.blocks_walking
	var bits: int = 0
	var staff_doors: int = 0
	for side: int in 2:
		var edge := Vector3i(cell.x, cell.y, side)
		var kind: BuildGrid.EdgeKind = grid.get_edge(level, edge)
		if kind == BuildGrid.EdgeKind.NONE:
			continue
		var door: int = NORTH_DOOR if side == Edges.NORTH else WEST_DOOR
		var staff_only: bool = kind == BuildGrid.EdgeKind.DOOR and grid.is_staff_only(level, edge)
		if staff_only:
			staff_doors |= door
		if kind != BuildGrid.EdgeKind.DOOR or (staff_only and not state.staff):
			bits |= NORTH_BLOCKS if side == Edges.NORTH else WEST_BLOCKS
			continue
		bits |= door
		if grid.opening_offset(level, edge) > 0:
			bits |= NORTH_CONTINUES if side == Edges.NORTH else WEST_CONTINUES
	var at: int = cell.y * state.width + cell.x
	if not state.staff:
		if staff_doors == 0:
			state.staff_doors.erase(at)
		else:
			state.staff_doors[at] = staff_doors
	state.free[at] = 1 if open else 0
	state.edges[at] = bits
	state.objects[at] = stands


## Works out a corner from the four cells and four edges around it.
func _read_corner(state: Level, at: int) -> void:
	var w: int = state.width
	var x: int = at % w
	var has_west: bool = x > 0
	var has_north: bool = at >= w
	# The edges leaving the corner: up and down are west edges, left and right north edges.
	var up: int = state.edges[at - w] if has_north else 0
	var left: int = state.edges[at - 1] if has_west else 0
	var here: int = state.edges[at]
	var walled: bool = (up | here) & WEST_BLOCKS != 0 or (left | here) & NORTH_BLOCKS != 0
	var open: bool = (not walled and has_west and has_north and state.free[at] != 0 and state.free[at - 1] != 0
			and state.free[at - w] != 0 and state.free[at - w - 1] != 0)
	var door: bool = false
	if open:
		var upright: int = (up | here) & WEST_DOOR
		var across: int = (left | here) & NORTH_DOOR
		if upright or across:
			door = true
			# Only in the middle of one door. Anywhere else there is a post.
			if upright:
				open = not across and up & WEST_DOOR != 0 and here & WEST_CONTINUES != 0
			else:
				open = left & NORTH_DOOR != 0 and here & NORTH_CONTINUES != 0
	state.walkable[at] = 1 if open else 0
	state.walled[at] = 1 if walled else 0
	state.doorway[at] = 1 if open and door else 0


## A diagonal needs all four corners of its square. Row and column 0 are never walkable, so only the
## far sides need a bounds check.
func _moves_of(state: Level, at: int) -> int:
	var walkable: PackedByteArray = state.walkable
	if walkable[at] == 0:
		return 0
	var w: int = state.width
	var count: int = w * state.height
	var north: bool = walkable[at - w] != 0
	var west: bool = walkable[at - 1] != 0
	var east: bool = at + 1 < count and walkable[at + 1] != 0
	var south: bool = at + w < count and walkable[at + w] != 0
	var mask: int = 0
	if north:
		mask |= N
		if east and walkable[at - w + 1] != 0:
			mask |= NE
		if west and walkable[at - w - 1] != 0:
			mask |= NW
	if south:
		mask |= S
		if east and at + w + 1 < count and walkable[at + w + 1] != 0:
			mask |= SE
		if west and walkable[at + w - 1] != 0:
			mask |= SW
	if east:
		mask |= E
	if west:
		mask |= W
	return mask


func _on_grid_changed(level: int, area: Rect2i, grid_id: int) -> void:
	var public: Level = _levels.get(Vector3i(grid_id, level, 0))
	if public == null:
		return
	var doors_before: Dictionary[int, int] = public.staff_doors.duplicate()
	var changed: bool = _update_level(public, area)
	# A staff door looks like a wall to the public, so its coming and going only shows here.
	if public.staff_doors != doors_before:
		changed = true
	var key := Vector3i(grid_id, level, 1)
	var own: Level = _levels.get(key)
	if own != null:
		if public.staff_doors.is_empty():
			_field_count -= own.fields.size()
			_levels.erase(key)
		elif _update_level(own, area):
			changed = true
	if changed:
		public.version += 1


## Rereads the cells in the area. True if anything that an answer is worked out from changed. That can be
## so with every corner as it was: a wall can take away a place to stand at an object, and turning one
## moves its front.
func _update_level(state: Level, area: Rect2i) -> bool:
	var bounds := Rect2i(0, 0, state.width, state.height)
	var direct: Rect2i = area.intersection(bounds)
	var cells_changed: bool = false
	for y: int in range(direct.position.y, direct.end.y):
		for x: int in range(direct.position.x, direct.end.x):
			var at: int = y * state.width + x
			var was_free: int = state.free[at]
			var was_edges: int = state.edges[at]
			var was_object: int = state.objects[at]
			_read_cell(state, Vector2i(x, y))
			if state.free[at] != was_free or state.edges[at] != was_edges or state.objects[at] != was_object:
				cells_changed = true
	# A cell touches the corners on its far sides too, and a corner's moves depend on its neighbors.
	var corners: Rect2i = Rect2i(area.position, area.size + Vector2i.ONE).intersection(bounds)
	var around: Rect2i = Rect2i(area.position, area.size + Vector2i.ONE).grow(1).intersection(bounds)
	var changed: Dictionary[int, bool] = {}
	var regions_changed: Dictionary[int, bool] = {}
	for y: int in range(corners.position.y, corners.end.y):
		for x: int in range(corners.position.x, corners.end.x):
			var at: int = y * state.width + x
			var was_walkable: int = state.walkable[at]
			var was_doorway: int = state.doorway[at]
			_read_corner(state, at)
			if state.walkable[at] != was_walkable:
				changed[at] = true
			if state.doorway[at] != was_doorway:
				regions_changed[at] = true
	for y: int in range(around.position.y, around.end.y):
		for x: int in range(around.position.x, around.end.x):
			var at: int = y * state.width + x
			var mask: int = _moves_of(state, at)
			if state.moves[at] != mask:
				state.moves[at] = mask
				changed[at] = true
	for at: int in changed:
		regions_changed[at] = true
	state.relabel.merge(regions_changed)
	if not changed.is_empty():
		state.edits.append(PackedInt32Array(changed.keys()))
		if state.edits.size() > EDIT_LOG:
			state.edits.pop_front()
			state.first_edit += 1
	return cells_changed


## Refloods the regions that touch changed corners, then rejoins them across doorways.
func _update_regions(state: Level) -> void:
	if state.relabel.is_empty():
		return
	var w: int = state.width
	var count: int = w * state.height
	var stale: Dictionary[int, bool] = {}
	var loose := PackedInt32Array(state.relabel.keys())
	for at: int in state.relabel:
		for near: int in [at, at - w, at + w, at - 1, at + 1]:
			if near >= 0 and near < count and state.region[near] >= 0:
				stale[state.region[near]] = true
	for id: int in stale:
		loose.append_array(state.region_cells[id])
		state.region_cells.erase(id)
		state.region_links.erase(id)
	for at: int in loose:
		state.region[at] = -1
	for seed_corner: int in loose:
		if state.walkable[seed_corner] == 0 or state.region[seed_corner] >= 0:
			continue
		var id: int = state.next_region
		state.next_region += 1
		var corners := PackedInt32Array([seed_corner])
		var links := PackedInt32Array()
		var doorway: int = state.doorway[seed_corner]
		state.region[seed_corner] = id
		var head: int = 0
		while head < corners.size():
			var at: int = corners[head]
			head += 1
			for offset: int in state.straight[state.moves[at] & 15]:
				var near: int = at + offset
				if state.doorway[near] != doorway:
					links.append(near)
				elif state.region[near] < 0:
					state.region[near] = id
					corners.append(near)
		state.region_cells[id] = corners
		state.region_links[id] = links
	state.relabel.clear()
	_join_regions(state)


func _join_regions(state: Level) -> void:
	state.component.clear()
	for first: int in state.region_cells:
		if state.component.has(first):
			continue
		state.component[first] = first
		var open: Array[int] = [first]
		while not open.is_empty():
			var id: int = open.pop_back()
			for corner: int in state.region_links[id]:
				var other: int = state.region[corner]
				if not state.component.has(other):
					state.component[other] = first
					open.append(other)


## Where someone on a corner that isn't walkable could step to: the closest corners, going round walls,
## from which a goal can be reached. Empty if there are none. A way round walls never steps onto a
## corner with a wall at it, so it can't cross one. Fills parents with the corner before each one
## searched (-1 for the start), for _way_out. If there is no way round the walls, the result is the
## closest such corner through them, which has no parent.
func _escape(state: Level, from: Vector2i, goals: Array[Vector2i], parents: Dictionary[int, int]) -> PackedInt32Array:
	_update_regions(state)
	var w: int = state.width
	var count: int = w * state.height
	var wanted: Dictionary[int, bool] = {}
	for goal: Vector2i in goals:
		if _inside(state, goal) and state.region[goal.y * w + goal.x] >= 0:
			wanted[state.component[state.region[goal.y * w + goal.x]]] = true
	if wanted.is_empty():
		return PackedInt32Array()
	var start: int = from.y * w + from.x
	var queue := PackedInt32Array([start])
	parents[start] = -1
	var head: int = 0
	# The search goes one ring at a time, and stops after the first ring with a way out.
	var ring_end: int = 1
	var found := PackedInt32Array()
	while head < queue.size():
		if head == ring_end:
			if not found.is_empty():
				return found
			ring_end = queue.size()
		var at: int = queue[head]
		head += 1
		if state.region[at] >= 0 and wanted.has(state.component[state.region[at]]):
			found.append(at)
		var x: int = at % w
		var near := PackedInt32Array()
		if at >= w:
			near.append(at - w)
		if x < w - 1:
			near.append(at + 1)
		if at + w < count:
			near.append(at + w)
		if x > 0:
			near.append(at - 1)
		for next_corner: int in near:
			if state.walled[next_corner] == 0 and not parents.has(next_corner):
				parents[next_corner] = at
				queue.append(next_corner)
	if not found.is_empty():
		return found
	# Walled in on every side: take the closest one through the wall.
	var best: int = -1
	var best_distance: float = INF
	for at: int in count:
		if state.region[at] >= 0 and wanted.has(state.component[state.region[at]]):
			var gap: float = state.points[at].distance_squared_to(state.points[start])
			if gap < best_distance:
				best = at
				best_distance = gap
	return PackedInt32Array() if best < 0 else PackedInt32Array([best])


## The cells to walk from the start of the search to this one, without the start. Just the cell itself
## if the search never got there.
func _way_out(parents: Dictionary[int, int], to: int) -> PackedInt32Array:
	if not parents.has(to):
		return PackedInt32Array([to])
	var cells := PackedInt32Array()
	var at: int = to
	while parents[at] >= 0:
		cells.append(at)
		at = parents[at]
	cells.reverse()
	return cells


## The one of these cells with the shortest walk to a goal, or -1 if there are none.
func _closest(field: Field, cells: PackedInt32Array) -> int:
	var best: int = -1
	for at: int in cells:
		if best < 0 or field.dist[at] < field.dist[best]:
			best = at
	return best


## The distance field for these goals, up to date.
func _field(state: Level, goals: Array[Vector2i]) -> Field:
	var serial: int = state.first_edit + state.edits.size()
	var field: Field = state.fields.get(goals)
	if field == null:
		if _field_count >= max_fields:
			_drop_oldest_field()
		field = Field.new()
		var cells: Array[int] = []
		for goal: Vector2i in goals:
			if _inside(state, goal):
				cells.append(goal.y * state.width + goal.x)
		cells.sort()
		field.goals = PackedInt32Array(cells)
		_search(state, field)
		field.serial = serial
		state.fields[goals.duplicate()] = field
		_field_count += 1
	elif field.serial != serial:
		_repair(state, field)
		field.serial = serial
	_use_counter += 1
	field.used = _use_counter
	return field


func _drop_oldest_field() -> void:
	var oldest_level: Level = null
	var oldest_key: Array = []
	var oldest: int = _use_counter + 1
	for state: Level in _levels.values():
		for key: Array in state.fields:
			if state.fields[key].used < oldest:
				oldest = state.fields[key].used
				oldest_key = key
				oldest_level = state
	if oldest_level != null:
		oldest_level.fields.erase(oldest_key)
		_field_count -= 1


func _search(state: Level, field: Field) -> void:
	var count: int = state.width * state.height
	field.dist.resize(count)
	field.dist.fill(UNREACHED)
	field.next.resize(count)
	field.next.fill(UNKNOWN_STEP)
	var seeds := PackedInt64Array()
	for goal: int in field.goals:
		if state.walkable[goal] != 0:
			field.dist[goal] = 0
			seeds.append(goal)
	_spread(state, field, seeds)


## Dijkstra from the seeds, which are sorted. With only two step costs, two plain queues stay sorted
## by themselves, so no heap is needed. Every corner settled is added to settled, if one is given.
func _spread(state: Level, field: Field, seeds: PackedInt64Array, settled: Dictionary[int, bool] = {},
		record: bool = false) -> void:
	var dist: PackedInt32Array = field.dist
	# Locals are quicker to read than members, and this loop is where the time goes.
	var moves: PackedByteArray = state.moves
	var straight: Array[PackedInt32Array] = state.straight
	var diagonal: Array[PackedInt32Array] = state.diagonal
	var straight_queue := PackedInt64Array()
	var diagonal_queue := PackedInt64Array()
	var seed_at: int = 0
	var straight_at: int = 0
	var diagonal_at: int = 0
	while true:
		var entry: int = 0x7fffffffffffffff
		var source: int = -1
		if seed_at < seeds.size():
			entry = seeds[seed_at]
			source = 0
		if straight_at < straight_queue.size() and straight_queue[straight_at] < entry:
			entry = straight_queue[straight_at]
			source = 1
		if diagonal_at < diagonal_queue.size() and diagonal_queue[diagonal_at] < entry:
			entry = diagonal_queue[diagonal_at]
			source = 2
		if source < 0:
			break
		if source == 0:
			seed_at += 1
		elif source == 1:
			straight_at += 1
		else:
			diagonal_at += 1
		var at: int = entry & CELL_MASK
		var cost: int = entry >> CELL_BITS
		if dist[at] != cost:
			continue
		if record:
			settled[at] = true
		var mask: int = moves[at]
		var reached: int = cost + STRAIGHT
		for offset: int in straight[mask & 15]:
			if reached < dist[at + offset]:
				dist[at + offset] = reached
				straight_queue.append(reached << CELL_BITS | (at + offset))
		reached = cost + DIAGONAL
		for offset: int in diagonal[mask >> 4]:
			if reached < dist[at + offset]:
				dist[at + offset] = reached
				diagonal_queue.append(reached << CELL_BITS | (at + offset))
	field.dist = dist


## Updates a field after edits: first forgets every distance that no longer has a way to back it up,
## then searches again from the edge of what was forgotten.
func _repair(state: Level, field: Field) -> void:
	var count: int = state.width * state.height
	if field.serial < state.first_edit:
		_search(state, field)
		return
	var changed: Dictionary[int, bool] = {}
	for i: int in range(field.serial - state.first_edit, state.edits.size()):
		for at: int in state.edits[i]:
			changed[at] = true
	@warning_ignore("integer_division")
	var too_many: int = count / repair_limit
	if changed.size() > too_many:
		_search(state, field)
		return

	var dist: PackedInt32Array = field.dist
	var seeds := PackedInt64Array()
	for at: int in changed:
		if dist[at] != UNREACHED:
			seeds.append(dist[at] << CELL_BITS | at)
	seeds.sort()
	var straight_queue := PackedInt64Array()
	var diagonal_queue := PackedInt64Array()
	var forgotten := PackedInt32Array()
	var seed_at: int = 0
	var straight_at: int = 0
	var diagonal_at: int = 0
	while true:
		var entry: int = 0x7fffffffffffffff
		var source: int = -1
		if seed_at < seeds.size():
			entry = seeds[seed_at]
			source = 0
		if straight_at < straight_queue.size() and straight_queue[straight_at] < entry:
			entry = straight_queue[straight_at]
			source = 1
		if diagonal_at < diagonal_queue.size() and diagonal_queue[diagonal_at] < entry:
			entry = diagonal_queue[diagonal_at]
			source = 2
		if source < 0:
			break
		if source == 0:
			seed_at += 1
		elif source == 1:
			straight_at += 1
		else:
			diagonal_at += 1
		var at: int = entry & CELL_MASK
		var cost: int = entry >> CELL_BITS
		if dist[at] != cost or _supported(state, dist, field.goals, at):
			continue
		dist[at] = UNREACHED
		forgotten.append(at)
		if forgotten.size() > too_many:
			_search(state, field)
			return
		var mask: int = state.moves[at]
		for offset: int in state.straight[mask & 15]:
			if dist[at + offset] == cost + STRAIGHT:
				straight_queue.append((cost + STRAIGHT) << CELL_BITS | (at + offset))
		for offset: int in state.diagonal[mask >> 4]:
			if dist[at + offset] == cost + DIAGONAL:
				diagonal_queue.append((cost + DIAGONAL) << CELL_BITS | (at + offset))

	for at: int in forgotten:
		changed[at] = true
	seeds = PackedInt64Array()
	for at: int in changed:
		if state.walkable[at] == 0:
			continue
		var best: int = dist[at]
		if field.goals.has(at):
			best = 0
		else:
			var mask: int = state.moves[at]
			for offset: int in state.straight[mask & 15]:
				if dist[at + offset] != UNREACHED:
					best = mini(best, dist[at + offset] + STRAIGHT)
			for offset: int in state.diagonal[mask >> 4]:
				if dist[at + offset] != UNREACHED:
					best = mini(best, dist[at + offset] + DIAGONAL)
		if best < dist[at]:
			dist[at] = best
			seeds.append(best << CELL_BITS | at)
	seeds.sort()
	field.dist = dist
	# changed now holds every corner whose moves or distance may differ, once spreading adds its own.
	_spread(state, field, seeds, changed, true)
	_forget_steps(state, field, changed, too_many)


## A next step follows from a corner's moves and the distances around it, so only those at or beside a
## changed corner are chosen again.
func _forget_steps(state: Level, field: Field, changed: Dictionary[int, bool], too_many: int) -> void:
	if changed.size() > too_many:
		field.next.fill(UNKNOWN_STEP)
		return
	var count: int = state.width * state.height
	for at: int in changed:
		field.next[at] = UNKNOWN_STEP
		for offset: int in state.offsets:
			var near: int = at + offset
			if near >= 0 and near < count:
				field.next[near] = UNKNOWN_STEP


## Whether a cell's distance still follows from a goal or a neighbor.
func _supported(state: Level, dist: PackedInt32Array, goals: PackedInt32Array, at: int) -> bool:
	if dist[at] == 0:
		return state.walkable[at] != 0 and goals.has(at)
	var mask: int = state.moves[at]
	for offset: int in state.straight[mask & 15]:
		if dist[at + offset] == dist[at] - STRAIGHT:
			return true
	for offset: int in state.diagonal[mask >> 4]:
		if dist[at + offset] == dist[at] - DIAGONAL:
			return true
	return false


func _choose_step(state: Level, field: Field, at: int) -> int:
	var cost: int = field.dist[at]
	var step: int = ARRIVED
	if cost > 0:
		for direction: int in _preferred[state.moves[at]]:
			var step_cost: int = STRAIGHT if direction < 4 else DIAGONAL
			if field.dist[at + state.offsets[direction]] == cost - step_cost:
				step = direction + 1
				break
	field.next[at] = step
	return step
