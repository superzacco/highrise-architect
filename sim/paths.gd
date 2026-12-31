class_name Paths
extends RefCounted
## Walking routes for people, per grid and level.
##
## Two levels. Each level is split into regions (cells joined without passing a door), and doors are
## links between regions; regions joined by links form a component, which answers can_reach(). Stairs,
## elevators and connectors are later more links. Cell routes come from a distance field per set of
## goals, cached and shared by everyone going there.
##
## A build change updates only the cells around it. Cached fields are repaired when next used, to the
## exact values a fresh search would give, so results never depend on what was cached.

## Walking cost of a step in whole numbers, so that repaired and fresh fields match exactly.
const STRAIGHT := 100000
const DIAGONAL := 141421
const UNREACHED := 0x7fffffff
## Low bits of a queue entry hold the cell, the rest its distance.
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
# Bits of Level.edges.
const NORTH_BLOCKS := 1
const WEST_BLOCKS := 2
const NORTH_DOOR := 4
const WEST_DOOR := 8


class Level:
	extends RefCounted
	var grid: BuildGrid
	var level: int
	var width: int
	var height: int
	var walkable := PackedByteArray()
	## What the north and west edge of each cell do.
	var edges := PackedByteArray()
	## Which of the eight moves out of each cell are allowed.
	var moves := PackedByteArray()
	var centers := PackedVector2Array()
	## Offset in cells for each direction.
	var offsets := PackedInt32Array()
	## Offsets of the straight and the diagonal moves, indexed by the low and high half of a move mask.
	var straight: Array[PackedInt32Array] = []
	var diagonal: Array[PackedInt32Array] = []
	var version: int = 1
	## Changed cells of each of the latest edits. The first one brought serial first_edit to the next.
	var edits: Array[PackedInt32Array] = []
	var first_edit: int = 0
	## Region id of each cell, -1 if not walkable.
	var region := PackedInt32Array()
	var region_cells: Dictionary[int, PackedInt32Array] = {}
	## For each region, the cells on the far side of its doors.
	var region_links: Dictionary[int, PackedInt32Array] = {}
	var component: Dictionary[int, int] = {}
	var next_region: int = 0
	## Cells whose region may be wrong.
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
	## Goal cells in index order, walkable or not.
	var goals := PackedInt32Array()
	var serial: int = 0
	var used: int = 0


## Most distance fields kept at once, over all levels. Each is 5 bytes per cell of its grid.
var max_fields: int = 256
## An old field is searched afresh, not repaired, once more than one cell in this many is affected,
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


func is_walkable(grid_id: int, level: int, cell: Vector2i) -> bool:
	var state: Level = _state(grid_id, level)
	return state != null and _inside(state, cell) and state.walkable[cell.y * state.width + cell.x] != 0


## Staff doors are closed unless staff is true, here and in can_reach() and distance().
## Cell centers in grid-local meters, from the next cell to the nearest reachable goal. Empty when
## already there or unreachable. From a cell that isn't walkable, it first leads to the nearest one
## that is, step by step around walls.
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
		for cell: int in _way_out(parents, at):
			path.append(state.centers[cell])
	if field.dist[at] == UNREACHED:
		return path
	while true:
		var step: int = field.next[at]
		if step == UNKNOWN_STEP:
			step = _choose_step(state, field, at)
		if step == ARRIVED:
			break
		at += state.offsets[step - 1]
		path.append(state.centers[at])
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
		# Each step of the way out is one meter. Through a wall there are no steps, just the gap.
		if parents.has(at):
			extra = _way_out(parents, at).size()
		else:
			extra = state.centers[at].distance_to(state.centers[start])
	var cost: int = field.dist[at]
	return INF if cost == UNREACHED else extra + float(cost) / STRAIGHT


## Walkable cells to use the object from: in front of it, or on any side if the front has none.
## A staff door counts as a wall unless staff is true.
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


func _add_side(state: Level, rect: Rect2i, side: Vector2i, into: Array[Vector2i]) -> void:
	var along: int = rect.size.x if side.x == 0 else rect.size.y
	for i: int in along:
		var inner := Vector2i(rect.position.x + i, rect.end.y - 1 if side.y > 0 else rect.position.y)
		if side.x != 0:
			inner = Vector2i(rect.end.x - 1 if side.x > 0 else rect.position.x, rect.position.y + i)
		var outer: Vector2i = inner + side
		if not _inside(state, outer) or state.walkable[outer.y * state.width + outer.x] == 0:
			continue
		var edge: Vector3i = Edges.between(inner, outer)
		var blocks: int = NORTH_BLOCKS if edge.z == Edges.NORTH else WEST_BLOCKS
		if not state.edges[edge.y * state.width + edge.x] & blocks:
			into.append(outer)


func _inside(state: Level, cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < state.width and cell.y < state.height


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
	state.walkable.resize(count)
	state.edges.resize(count)
	state.moves.resize(count)
	state.region.resize(count)
	state.region.fill(-1)
	state.centers.resize(count)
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
		state.centers[i] = Vector2(cell) + Vector2(0.5, 0.5)
		_read_cell(state, cell)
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
	if open:
		var object_id: int = grid.get_object_at(level, cell)
		if object_id != -1:
			var def: ObjectDef = _defs.get(grid.get_object(object_id).def_id)
			open = def != null and not def.blocks_walking
	var bits: int = 0
	var staff_doors: int = 0
	var north: BuildGrid.EdgeKind = grid.get_edge(level, Edges.north(cell))
	if north == BuildGrid.EdgeKind.DOOR:
		if grid.is_staff_only(level, Edges.north(cell)):
			staff_doors |= NORTH_DOOR
			bits |= NORTH_DOOR if state.staff else NORTH_BLOCKS
		else:
			bits |= NORTH_DOOR
	elif north != BuildGrid.EdgeKind.NONE:
		bits |= NORTH_BLOCKS
	var west: BuildGrid.EdgeKind = grid.get_edge(level, Edges.west(cell))
	if west == BuildGrid.EdgeKind.DOOR:
		if grid.is_staff_only(level, Edges.west(cell)):
			staff_doors |= WEST_DOOR
			bits |= WEST_DOOR if state.staff else WEST_BLOCKS
		else:
			bits |= WEST_DOOR
	elif west != BuildGrid.EdgeKind.NONE:
		bits |= WEST_BLOCKS
	var at: int = cell.y * state.width + cell.x
	if not state.staff:
		if staff_doors == 0:
			state.staff_doors.erase(at)
		else:
			state.staff_doors[at] = staff_doors
	state.walkable[at] = 1 if open else 0
	state.edges[at] = bits


## The straight steps out of a cell. The two masks say which edge bits of Level.edges stop them.
func _straight_moves(state: Level, at: int, north: int, west: int) -> int:
	var w: int = state.width
	var x: int = at % w
	var mask: int = 0
	if state.walkable[at] == 0:
		return mask
	if at >= w and state.walkable[at - w] != 0 and not state.edges[at] & north:
		mask |= N
	if x < w - 1 and state.walkable[at + 1] != 0 and not state.edges[at + 1] & west:
		mask |= E
	if at + w < w * state.height and state.walkable[at + w] != 0 and not state.edges[at + w] & north:
		mask |= S
	if x > 0 and state.walkable[at - 1] != 0 and not state.edges[at] & west:
		mask |= W
	return mask


## Straight steps that use no door.
func _clear_moves(state: Level, at: int) -> int:
	return _straight_moves(state, at, NORTH_BLOCKS | NORTH_DOOR, WEST_BLOCKS | WEST_DOOR)


## A diagonal needs all four straight steps around the corner, so corners are never cut. None of them
## may be a door, as doors have a post at each end.
func _moves_of(state: Level, at: int) -> int:
	var w: int = state.width
	var clear: int = _clear_moves(state, at)
	var mask: int = _straight_moves(state, at, NORTH_BLOCKS, WEST_BLOCKS)
	if clear & N and clear & E and _clear_moves(state, at - w) & E and _clear_moves(state, at + 1) & N:
		mask |= NE
	if clear & S and clear & E and _clear_moves(state, at + w) & E and _clear_moves(state, at + 1) & S:
		mask |= SE
	if clear & S and clear & W and _clear_moves(state, at + w) & W and _clear_moves(state, at - 1) & S:
		mask |= SW
	if clear & N and clear & W and _clear_moves(state, at - w) & W and _clear_moves(state, at - 1) & N:
		mask |= NW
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


## Rereads the cells in the area. True if anything about walking changed.
func _update_level(state: Level, area: Rect2i) -> bool:
	var bounds := Rect2i(0, 0, state.width, state.height)
	var direct: Rect2i = area.intersection(bounds)
	var around: Rect2i = area.grow(1).intersection(bounds)
	var changed: Dictionary[int, bool] = {}
	var regions_changed: Dictionary[int, bool] = {}
	for y: int in range(direct.position.y, direct.end.y):
		for x: int in range(direct.position.x, direct.end.x):
			var at: int = y * state.width + x
			var was_walkable: int = state.walkable[at]
			var was_edges: int = state.edges[at]
			_read_cell(state, Vector2i(x, y))
			if state.walkable[at] != was_walkable:
				changed[at] = true
			if state.edges[at] != was_edges:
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
	if changed.is_empty():
		return false
	state.edits.append(PackedInt32Array(changed.keys()))
	if state.edits.size() > EDIT_LOG:
		state.edits.pop_front()
		state.first_edit += 1
	return true


## Refloods the regions that touch changed cells, then rejoins regions across doors.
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
	for seed_cell: int in loose:
		if state.walkable[seed_cell] == 0 or state.region[seed_cell] >= 0:
			continue
		var id: int = state.next_region
		state.next_region += 1
		var cells := PackedInt32Array([seed_cell])
		var links := PackedInt32Array()
		state.region[seed_cell] = id
		var head: int = 0
		while head < cells.size():
			var at: int = cells[head]
			head += 1
			for offset: int in state.straight[state.moves[at] & 15]:
				var near: int = at + offset
				# The edge between two cells belongs to the one with the higher index.
				var door: int = WEST_DOOR if absi(offset) == 1 else NORTH_DOOR
				if state.edges[maxi(at, near)] & door:
					links.append(near)
				elif state.region[near] < 0:
					state.region[near] = id
					cells.append(near)
		state.region_cells[id] = cells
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
			for cell: int in state.region_links[id]:
				var other: int = state.region[cell]
				if not state.component.has(other):
					state.component[other] = first
					open.append(other)


## Where someone on a cell that isn't walkable could step to: the closest cells, going round walls,
## from which a goal can be reached. Empty if there are none. Fills parents with the cell before each
## one searched (-1 for the start), for _way_out. If there is no way round the walls, the result is
## the closest such cell through them, which has no parent.
func _escape(state: Level, from: Vector2i, goals: Array[Vector2i], parents: Dictionary[int, int]) -> PackedInt32Array:
	_update_regions(state)
	var w: int = state.width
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
		if at >= w and not state.edges[at] & NORTH_BLOCKS:
			near.append(at - w)
		if x < w - 1 and not state.edges[at + 1] & WEST_BLOCKS:
			near.append(at + 1)
		if at + w < w * state.height and not state.edges[at + w] & NORTH_BLOCKS:
			near.append(at + w)
		if x > 0 and not state.edges[at] & WEST_BLOCKS:
			near.append(at - 1)
		for next_cell: int in near:
			if not parents.has(next_cell):
				parents[next_cell] = at
				queue.append(next_cell)
	if not found.is_empty():
		return found
	# Walled in on every side: take the closest one through the wall.
	var best: int = -1
	var best_distance: float = INF
	for at: int in w * state.height:
		if state.region[at] >= 0 and wanted.has(state.component[state.region[at]]):
			var gap: float = state.centers[at].distance_squared_to(state.centers[start])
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
## by themselves, so no heap is needed.
func _spread(state: Level, field: Field, seeds: PackedInt64Array) -> void:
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
	field.next.fill(UNKNOWN_STEP)
	_spread(state, field, seeds)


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
