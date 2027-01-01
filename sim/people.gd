class_name People
extends RefCounted
## Bodies that walk. One row per person in packed arrays; rows are used again, ids never are.
## Standing still costs nothing: each tick only looks at walkers and at the few waiting for a path.

signal added(id: int)
signal removed(id: int)

enum Kind { CUSTOMER, STAFF }
## IDLE stands, WAITING has asked for a path, WALKING follows one, STUCK found none.
enum Move { IDLE, WAITING, WALKING, STUCK }

const NOT_QUEUED := 0
const QUEUED_NEW := 1
const QUEUED_AGAIN := 2

var ids := PackedInt32Array()
var kinds := PackedByteArray()
## Grid space, meters, this tick.
var spots := PackedVector2Array()
## One tick ago; the view blends between them.
var last_spots := PackedVector2Array()
## Radians around the vertical axis, 0 toward +y of the grid (+Z).
var facings := PackedFloat32Array()
var grid_ids := PackedInt32Array()
var levels := PackedInt32Array()
## A random number the view turns into colors.
var looks := PackedInt32Array()

## Ids of those who got where they were going, found no way there, or moved into another square
## meter, during the last step(). For Shop.
var arrived: Array[int] = []
var got_stuck: Array[int] = []
var crossed: Array[int] = []

var _paths: Paths
var _clock: Clock
var _rng: RandomNumberGenerator
var _grids: Array[BuildGrid]

var _move_state := PackedByteArray()
## Meters per tick.
var _stride := PackedFloat32Array()
var _goals: Array[Array] = []
var _route: Array[PackedVector2Array] = []
## Next point of the route.
var _at := PackedInt32Array()
## The floor changed since the route was found.
var _stale := PackedByteArray()
var _queued := PackedByteArray()
var _trap_tick := PackedInt32Array()
var _square := PackedInt32Array()
## Meters left of the straight stretch being walked, and its direction. 0 left: look again.
var _left := PackedFloat32Array()
var _heading := PackedVector2Array()
var _row_slot := PackedInt32Array()
var _walk_slot := PackedInt32Array()

var _row_of: Dictionary[int, int] = {}
var _used := PackedInt32Array()
var _free := PackedInt32Array()
var _walkers := PackedInt32Array()
var _stopped := PackedInt32Array()
var _new_requests: Array[int] = []
var _again_requests: Array[int] = []
## Ids by the tick at which a walled-in person may step out.
var _trapped: Dictionary[int, Array] = {}
## Their time is up, oldest first; a few are let out each tick.
var _escaping: Array[int] = []
## Paths version seen, by Vector2i(grid id, level).
var _floors: Dictionary[Vector2i, int] = {}
## Per floor, the version at which routes to each set of goals were last worked out.
var _fresh: Dictionary[Vector2i, Dictionary] = {}
var _next_id: int = 1


## Without the grids, nobody built over can be moved aside.
func _init(paths: Paths, clock: Clock, rng: RandomNumberGenerator, grids: Array[BuildGrid] = []) -> void:
	_paths = paths
	_clock = clock
	_rng = rng
	_grids = grids


func count() -> int:
	return _used.size()


## Rows in use. Their order changes when people are removed.
func rows() -> PackedInt32Array:
	return _used


## The row of this person, or -1.
func row_of(id: int) -> int:
	return _row_of.get(id, -1)


## speed is in meters per real second at 1x.
func add(kind: Kind, grid_id: int, level: int, corner: Vector2i, speed: float) -> int:
	var row: int
	if _free.is_empty():
		row = ids.size()
		_grow()
	else:
		row = _free[_free.size() - 1]
		_free.remove_at(_free.size() - 1)
	var id: int = _next_id
	_next_id += 1
	ids[row] = id
	kinds[row] = kind
	grid_ids[row] = grid_id
	levels[row] = level
	spots[row] = BuildGrid.corner(corner)
	last_spots[row] = spots[row]
	facings[row] = 0.0
	looks[row] = _rng.randi() & 0x7fffffff
	_stride[row] = maxf(speed, 0.0) / Clock.TICKS_PER_SECOND
	_move_state[row] = Move.IDLE
	_goals[row] = []
	_route[row] = PackedVector2Array()
	_at[row] = 0
	_stale[row] = 0
	_queued[row] = NOT_QUEUED
	_trap_tick[row] = 0
	_square[row] = -1
	_walk_slot[row] = -1
	_row_slot[row] = _used.size()
	_used.append(row)
	_row_of[id] = row
	var key := Vector2i(grid_id, level)
	if not _floors.has(key):
		_floors[key] = _paths.version(grid_id, level)
		_fresh[key] = {}
	added.emit(id)
	return id


func remove(id: int) -> void:
	var row: int = row_of(id)
	if row < 0:
		return
	_stop_walking(row)
	var slot: int = _row_slot[row]
	var last_row: int = _used[_used.size() - 1]
	_used[slot] = last_row
	_row_slot[last_row] = slot
	_used.remove_at(_used.size() - 1)
	_move_state[row] = Move.IDLE
	_queued[row] = NOT_QUEUED
	_goals[row] = []
	_route[row] = PackedVector2Array()
	ids[row] = 0
	_row_of.erase(id)
	_free.append(row)
	removed.emit(id)


## Walks to the nearest of these corners. The array is kept, not copied: hand the same one to everyone
## going to the same place and they share the routes. Never change it afterwards.
func walk_to(id: int, goals: Array[Vector2i]) -> void:
	var row: int = row_of(id)
	if row < 0:
		return
	_stop_walking(row)
	_goals[row] = goals
	_move_state[row] = Move.WAITING
	_stale[row] = 0
	_trap_tick[row] = 0
	if _queued[row] != QUEUED_NEW:
		_queued[row] = QUEUED_NEW
		_new_requests.append(id)


## Walks these points in a straight line each, without looking for a way, after whatever it is already
## following. For short moves between neighbouring corners, such as moving up in a queue.
func follow(id: int, points: PackedVector2Array) -> void:
	var row: int = row_of(id)
	if row < 0 or points.is_empty():
		return
	var route := PackedVector2Array()
	if _move_state[row] == Move.WALKING and _goals[row].is_empty():
		route = _route[row].slice(_at[row])
	route.append_array(points)
	_goals[row] = []
	_queued[row] = NOT_QUEUED
	_trap_tick[row] = 0
	_stale[row] = 0
	_route[row] = route
	_left[row] = 0.0
	_at[row] = 0
	_move_state[row] = Move.WALKING
	_start_walking(row)


## True from walk_to() until they arrive or find there is no way.
func is_walking(id: int) -> bool:
	var row: int = row_of(id)
	return row >= 0 and (_move_state[row] == Move.WALKING or _move_state[row] == Move.WAITING)


## Asked for a path and there is none.
func is_stuck(id: int) -> bool:
	var row: int = row_of(id)
	return row >= 0 and _move_state[row] == Move.STUCK


## Turns someone standing still to look at a point in grid space.
func face(id: int, point: Vector2) -> void:
	var row: int = row_of(id)
	if row < 0 or is_walking(id) or point.is_equal_approx(spots[row]):
		return
	facings[row] = atan2(point.x - spots[row].x, point.y - spots[row].y)


## The corner nearest to where this person is.
func corner_of(id: int) -> Vector2i:
	var row: int = row_of(id)
	return Vector2i.ZERO if row < 0 else _corner(spots[row])


## One tick. World calls this.
func step() -> void:
	arrived.clear()
	got_stuck.clear()
	crossed.clear()
	for row: int in _stopped:
		last_spots[row] = spots[row]
	_stopped.clear()
	_check_floors()
	_free_trapped()
	_find_routes()
	_move()


func _grow() -> void:
	ids.append(0)
	kinds.append(0)
	grid_ids.append(0)
	levels.append(0)
	spots.append(Vector2.ZERO)
	last_spots.append(Vector2.ZERO)
	facings.append(0.0)
	looks.append(0)
	_stride.append(0.0)
	_move_state.append(Move.IDLE)
	_goals.append([])
	_route.append(PackedVector2Array())
	_at.append(0)
	_stale.append(0)
	_queued.append(NOT_QUEUED)
	_trap_tick.append(0)
	_square.append(0)
	_left.append(0.0)
	_heading.append(Vector2.ZERO)
	_row_slot.append(0)
	_walk_slot.append(-1)


func _start_walking(row: int) -> void:
	if _walk_slot[row] < 0:
		_walk_slot[row] = _walkers.size()
		_walkers.append(row)


func _stop_walking(row: int) -> void:
	var slot: int = _walk_slot[row]
	if slot < 0:
		return
	var last_row: int = _walkers[_walkers.size() - 1]
	_walkers[slot] = last_row
	_walk_slot[last_row] = slot
	_walkers.remove_at(_walkers.size() - 1)
	_walk_slot[row] = -1
	_stopped.append(row)


## Queues everyone on a changed floor who is on the way somewhere, in id order.
func _check_floors() -> void:
	for key: Vector2i in _floors:
		var version: int = _paths.version(key.x, key.y)
		if version == _floors[key]:
			continue
		_floors[key] = version
		var found: Array[int] = []
		for row: int in _used:
			if grid_ids[row] != key.x or levels[row] != key.y or _goals[row].is_empty():
				continue
			if _move_state[row] == Move.WALKING:
				_stale[row] = 1
				_left[row] = 0.0
			if _queued[row] == NOT_QUEUED:
				_queued[row] = QUEUED_AGAIN
				found.append(ids[row])
		if not found.is_empty():
			_again_requests.append_array(found)
			_again_requests.sort()


## New requests first, then those whose floor changed. Both within the same limits.
func _find_routes() -> void:
	var budget := Vector2i(CustomerTuning.REPATHS_PER_TICK, CustomerTuning.ROUTES_PER_TICK)
	if not _new_requests.is_empty():
		var rest: Array[int] = []
		budget = _serve_requests(_new_requests, QUEUED_NEW, budget, rest)
		_new_requests = rest
	if not _again_requests.is_empty():
		var rest: Array[int] = []
		budget.x = mini(budget.x, CustomerTuning.CHANGED_PER_TICK)
		_serve_requests(_again_requests, QUEUED_AGAIN, budget, rest)
		_again_requests = rest


## Takes requests from the front while the budget (people, fresh routes) lasts, and leaves the others
## in `rest` in their order. Returns what is left of the budget.
func _serve_requests(requests: Array[int], mark: int, budget: Vector2i, rest: Array[int]) -> Vector2i:
	var i: int = 0
	var looked: int = 0
	var size: int = requests.size()
	while i < size and budget.x > 0 and looked < CustomerTuning.REPATHS_PER_TICK * 4:
		var id: int = requests[i]
		i += 1
		looked += 1
		var row: int = _row_of.get(id, -1)
		if row < 0 or _queued[row] != mark:
			continue
		var key := Vector2i(grid_ids[row], levels[row])
		var fresh: Dictionary = _fresh[key]
		var goals: Array = _goals[row]
		if fresh.get(goals, -1) != _floors[key]:
			if budget.y <= 0:
				rest.append(id)
				continue
			budget.y -= 1
			fresh[goals] = _floors[key]
		budget.x -= 1
		_queued[row] = NOT_QUEUED
		_solve(row)
	if i < size:
		rest.append_array(requests.slice(i))
	return budget


func _solve(row: int) -> void:
	var goals: Array[Vector2i] = []
	goals = _goals[row]
	var grid_id: int = grid_ids[row]
	var level: int = levels[row]
	var from: Vector2i = _corner(spots[row])
	var route := PackedVector2Array()
	# Finish the step already begun, so that nobody turns back or cuts a corner.
	if _move_state[row] == Move.WALKING and _at[row] < _route[row].size():
		var corner: Vector2i = _next_corner(spots[row], _route[row][_at[row]])
		var ahead: Vector2 = BuildGrid.corner(corner)
		if ahead.distance_to(spots[row]) <= BuildGrid.CELL * 1.5 and _paths.is_walkable(grid_id, level, corner):
			from = corner
			route.append(ahead)
	# From a corner that got built over, Paths would go through a wall if there is no way round. So they
	# step aside first and ask from there; walled in, they wait like anyone else.
	if not _paths.is_walkable(grid_id, level, from):
		route = _aside(row, from)
		if route.is_empty():
			_stick(row)
			return
		_stale[row] = 0
		_route[row] = _straightened(route)
		_left[row] = 0.0
		_at[row] = 0
		_move_state[row] = Move.WALKING
		_start_walking(row)
		return
	var found: PackedVector2Array = _paths.find_path(grid_id, level, from, goals, kinds[row] == Kind.STAFF)
	_stale[row] = 0
	if found.is_empty() and not goals.has(from):
		_stick(row)
		return
	_trap_tick[row] = 0
	route.append_array(found)
	if route.is_empty():
		_stop_walking(row)
		_move_state[row] = Move.IDLE
		arrived.append(ids[row])
		return
	_route[row] = _straightened(route)
	_left[row] = 0.0
	_at[row] = 0
	_move_state[row] = Move.WALKING
	_start_walking(row)


func _stick(row: int) -> void:
	_stop_walking(row)
	_move_state[row] = Move.STUCK
	got_stuck.append(ids[row])
	if _trap_tick[row] == 0:
		_schedule_escape(row)


func _schedule_escape(row: int) -> void:
	var due: int = _clock.ticks + ceili(CustomerTuning.TRAPPED_MINUTES / Clock.MINUTES_PER_TICK)
	_trap_tick[row] = due
	if not _trapped.has(due):
		_trapped[due] = []
	_trapped[due].append(ids[row])


## Steps those who have waited long enough out to the nearest corner that leads to their goal.
func _free_trapped() -> void:
	var due: int = _clock.ticks
	if _trapped.has(due):
		_escaping.append_array(_trapped[due])
		_trapped.erase(due)
	var done: int = 0
	while not _escaping.is_empty() and done < CustomerTuning.ESCAPES_PER_TICK:
		var id: int = _escaping.pop_front()
		var row: int = _row_of.get(id, -1)
		if row < 0 or _trap_tick[row] == 0 or _trap_tick[row] > due:
			continue
		if _move_state[row] != Move.STUCK:
			# On the move again, perhaps only a step aside; if they stick again they wait afresh.
			_trap_tick[row] = 0
			continue
		done += 1
		var out: Vector2i = _way_out(row)
		if out == Vector2i.MIN:
			_schedule_escape(row)
			continue
		_trap_tick[row] = 0
		_route[row] = PackedVector2Array([BuildGrid.corner(out)])
		_left[row] = 0.0
		_at[row] = 0
		_move_state[row] = Move.WALKING
		_start_walking(row)


## The corner where this person is if they can be there, else the nearest free one on their side of
## the walls. Vector2i.MIN if there is none.
func free_corner(id: int) -> Vector2i:
	var row: int = row_of(id)
	if row < 0:
		return Vector2i.MIN
	var from: Vector2i = _corner(spots[row])
	if _paths.is_walkable(grid_ids[row], levels[row], from):
		return from
	var aside: PackedVector2Array = _aside(row, from)
	return Vector2i.MIN if aside.is_empty() else _corner(aside[-1])


## The way off a corner that got built over: to the nearest free one, never stepping onto a wall, so
## never through one. Empty if there is none.
func _aside(row: int, from: Vector2i) -> PackedVector2Array:
	var grid: BuildGrid = GridList.by_id(_grids, grid_ids[row])
	var result := PackedVector2Array()
	if grid == null:
		return result
	var level: int = levels[row]
	var queue: Array[Vector2i] = [from]
	var parents: Dictionary[Vector2i, Vector2i] = {from: from}
	var depths: Dictionary[Vector2i, int] = {from: 0}
	var head: int = 0
	while head < queue.size():
		var at: Vector2i = queue[head]
		head += 1
		if depths[at] >= CustomerTuning.NUDGE_STEPS:
			continue
		for way: Vector2i in [Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT]:
			var next: Vector2i = at + way
			if parents.has(next) or _walled(grid, level, next, kinds[row] == Kind.STAFF):
				continue
			parents[next] = at
			depths[next] = depths[at] + 1
			if _paths.is_walkable(grid_ids[row], level, next):
				while next != from:
					result.append(BuildGrid.corner(next))
					next = parents[next]
				result.reverse()
				return result
			queue.append(next)
	return result


## Whether a wall, a window or a closed door ends at or passes through the corner.
func _walled(grid: BuildGrid, level: int, corner: Vector2i, staff: bool) -> bool:
	for edge: Vector3i in [Edges.west(corner), Edges.west(corner + Vector2i(0, -1)), Edges.north(corner),
			Edges.north(corner + Vector2i(-1, 0))]:
		var kind: BuildGrid.EdgeKind = grid.get_edge(level, edge)
		if kind == BuildGrid.EdgeKind.WALL or kind == BuildGrid.EdgeKind.WINDOW:
			return true
		if kind == BuildGrid.EdgeKind.DOOR and not staff and grid.is_staff_only(level, edge):
			return true
	return false


func _way_out(row: int) -> Vector2i:
	var goals: Array[Vector2i] = []
	goals = _goals[row]
	var grid_id: int = grid_ids[row]
	var level: int = levels[row]
	var open: bool = false
	for goal: Vector2i in goals:
		open = open or _paths.is_walkable(grid_id, level, goal)
	if not open:
		return Vector2i.MIN
	var staff: bool = kinds[row] == Kind.STAFF
	var from: Vector2i = _corner(spots[row])
	for radius: int in range(1, 200):
		var best := Vector2i.MIN
		var best_distance: int = 0x7fffffff
		for i: int in range(-radius, radius + 1):
			for corner: Vector2i in [from + Vector2i(i, -radius), from + Vector2i(i, radius),
					from + Vector2i(-radius, i), from + Vector2i(radius, i)]:
				var distance: int = (corner - from).length_squared()
				if (distance < best_distance and _paths.is_walkable(grid_id, level, corner)
						and _paths.can_reach(grid_id, level, corner, goals, staff)):
					best = corner
					best_distance = distance
		if best != Vector2i.MIN:
			return best
	return Vector2i.MIN


func _move() -> void:
	# Backwards, as stopping swaps the last walker into the gap.
	var slot: int = _walkers.size() - 1
	while slot >= 0:
		var row: int = _walkers[slot]
		slot -= 1
		var pos: Vector2 = spots[row]
		last_spots[row] = pos
		var stride: float = _stride[row]
		var left: float = _left[row]
		var ended: bool = false
		# Most ticks are simply one more stride along the same straight stretch.
		if left > stride:
			pos += _heading[row] * stride
			_left[row] = left - stride
		else:
			pos = _turn(row, pos, stride)
			ended = _at[row] >= _route[row].size()
		spots[row] = pos
		var square: int = int(pos.x) | int(pos.y) << 16
		if square != _square[row]:
			_square[row] = square
			crossed.append(ids[row])
		if not ended:
			continue
		_stop_walking(row)
		if _goals[row].is_empty() or _goals[row].has(_corner(pos)):
			_move_state[row] = Move.IDLE
			arrived.append(ids[row])
		else:
			_move_state[row] = Move.WAITING
			if _queued[row] == NOT_QUEUED:
				_queued[row] = QUEUED_NEW
				_new_requests.append(ids[row])


## A tick that reaches the end of a stretch, starts one, or has to look where it is going. Returns where
## they end up.
func _turn(row: int, pos: Vector2, stride: float) -> Vector2:
	var at: int = _at[row]
	var size: int = _route[row].size()
	var stale: bool = _stale[row] != 0
	_left[row] = 0.0
	while at < size:
		var to: Vector2 = _route[row][at]
		# The old route is followed until a new one arrives, unless it is blocked right ahead.
		var ahead: Vector2 = to
		if stale:
			var corner: Vector2i = _next_corner(pos, to)
			if not _paths.is_walkable(grid_ids[row], levels[row], corner):
				break
			ahead = BuildGrid.corner(corner)
		var gap: float = pos.distance_to(to)
		if gap > 0.0:
			_heading[row] = (to - pos) / gap
			facings[row] = atan2(to.x - pos.x, to.y - pos.y)
		if gap > stride:
			# On an old route only as far as the corner just checked goes by without another look.
			if not stale:
				_left[row] = gap - stride
			elif gap > 0.0:
				_left[row] = maxf(pos.distance_to(ahead) - stride, 0.0)
			pos += _heading[row] * stride
			break
		stride -= gap
		pos = to
		at += 1
	_at[row] = at
	return pos


## The next corner on the way from here to a point further along a straight or diagonal stretch.
static func _next_corner(pos: Vector2, to: Vector2) -> Vector2i:
	var way: Vector2 = to - pos
	var step := Vector2(0.0 if absf(way.x) < 0.001 else signf(way.x), 0.0 if absf(way.y) < 0.001 else signf(way.y))
	var whole: int = floori(maxf(absf(way.x), absf(way.y)) / BuildGrid.CELL + 0.001)
	if step.x != 0.0 and step.y != 0.0 and absf(absf(way.x) - absf(way.y)) > 0.001:
		return _corner(to)
	return _corner(to - step * BuildGrid.CELL * maxi(whole - 1, 0))


## Leaves out the points in the middle of straight stretches.
static func _straightened(route: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	var last: int = route.size() - 1
	for i: int in route.size():
		if i == 0 or i == last or route[i + 1] - route[i] != route[i] - route[i - 1]:
			result.append(route[i])
	return result


static func _corner(point: Vector2) -> Vector2i:
	return Vector2i((point / BuildGrid.CELL).round())
