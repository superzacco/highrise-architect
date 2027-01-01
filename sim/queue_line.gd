class_name QueueLine
extends RefCounted
## Where a till's queue stands: a chain of neighbouring corners running from the till's front into free
## space, and which of them are places. Built from walkable corners only, so it never crosses a wall.
## The same floor always gives the same line.
##
## A line stays indoors (on floor, if the till is) for as long as there is any place left there. In
## order of importance it then keeps doorways free, the side of every till its server stands on and
## the way round to it, and the room around displays. Among equals a short walk from the last place
## beats a long one.

## How good a place is, the best first.
const OPEN := 0
const BY_DISPLAY := 1
const BY_SERVER := 2
const BY_DOOR := 3
const IN_DOORWAY := 4


## What the choice of places depends on.
class Room:
	extends RefCounted
	var paths: Paths
	var grid: BuildGrid
	var level: int
	## Corners in and around doorways, and close to displays: only which are in them matters.
	var doors: Dictionary
	var displays: Dictionary
	## Behind and beside each till, in corners.
	var servers: Array[Rect2i] = []
	## Places of all lines; each line adds its own.
	var taken: Dictionary[Vector2i, bool]
	## The till stands on floor, so the line keeps to floor.
	var indoors: bool = false
	## Around every corner looked at.
	var seen := Rect2i()


## Every corner along the line, from the front.
var chain: Array[Vector2i] = []
## Index in chain of each place, the front first.
var places := PackedInt32Array()
## The corners of the first places: where someone joining walks to, and from there along the chain.
## Only the front ones, so that nobody starts at the far end of a winding line. One array, one route.
var goals: Array[Vector2i] = []
## Every corner looked at to build it, as far as that goes: a change elsewhere leaves it as it is.
var bounds := Rect2i()


## head is the corner at the till and forward the way the till's front faces.
static func build(room: Room, head: Vector2i, forward: Vector2i) -> QueueLine:
	var line := QueueLine.new()
	room.seen = Rect2i(head, Vector2i.ZERO)
	line._add_place(head, room.taken)
	room.indoors = _floored(room, head)
	var direction: Vector2i = forward
	while line.places.size() < CustomerTuning.QUEUE_PLACES:
		var from: Vector2i = line.chain[-1]
		var leg: Array[Vector2i] = _straight(room, from, direction)
		if leg.is_empty():
			leg = _search(room, from, direction, room.indoors)
		# Only once there is nowhere left inside.
		if leg.is_empty() and room.indoors:
			leg = _search(room, from, direction, false)
		if leg.is_empty():
			break
		direction = leg[-1] - (leg[-2] if leg.size() > 1 else from)
		for i: int in leg.size() - 1:
			line.chain.append(leg[i])
		line._add_place(leg[-1], room.taken)
	line.bounds = room.seen
	return line


## The points to walk from one place in the chain to another, without the starting one.
func points(from: int, to: int) -> PackedVector2Array:
	var result := PackedVector2Array()
	var step: int = 1 if to > from else -1
	var at: int = from
	while at != to:
		at += step
		result.append(BuildGrid.corner(chain[at]))
	return result


func same_as(other: QueueLine) -> bool:
	return other != null and chain == other.chain and places == other.places


func _add_place(corner: Vector2i, taken: Dictionary[Vector2i, bool]) -> void:
	places.append(chain.size())
	chain.append(corner)
	if goals.size() < CustomerTuning.QUEUE_JOIN_PLACES:
		goals.append(corner)
	taken[corner] = true


## Two corners straight on, else to the side with more room, where nothing at all is in the way.
static func _straight(room: Room, from: Vector2i, direction: Vector2i) -> Array[Vector2i]:
	var left := Vector2i(direction.y, -direction.x)
	var sides: Array[Vector2i] = [left, -left]
	if _run(room, from, -left) > _run(room, from, left):
		sides = [-left, left]
	for way: Vector2i in [direction, sides[0], sides[1]]:
		var middle: Vector2i = from + way
		var end: Vector2i = from + way * 2
		if (_enterable(room, middle, room.indoors) and _enterable(room, end, room.indoors)
				and _is_free(end, room.taken) and _rank(room, end, way) == OPEN):
			return [middle, end]
	return []


## How many corners are open in a straight line this way.
static func _run(room: Room, from: Vector2i, way: Vector2i) -> int:
	var count: int = 0
	while count < CustomerTuning.QUEUE_SEARCH_LIMIT:
		var next: Vector2i = from + way * (count + 1)
		if (not _enterable(room, next, room.indoors) or room.doors.has(next) or room.displays.has(next)
				or _by_server(room, next)):
			break
		count += 1
	return count


## The best free corner reached by straight steps: the nearest good one within a short walk, else the
## nearest good one anywhere, else one by a door.
static func _search(room: Room, from: Vector2i, direction: Vector2i, indoors: bool) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [from]
	var parents: Dictionary[Vector2i, Vector2i] = {from: from}
	var depths: Dictionary[Vector2i, int] = {from: 0}
	var ways: Array[Vector2i] = [direction, Vector2i(direction.y, -direction.x), Vector2i(-direction.y, direction.x),
			-direction]
	var best := Vector2i.MIN
	var best_score: int = 100
	var head: int = 0
	while head < queue.size() and head < CustomerTuning.QUEUE_SEARCH_LIMIT and best_score > OPEN:
		var at: Vector2i = queue[head]
		head += 1
		var depth: int = depths[at] + 1
		# Nothing further off can beat a good place already found.
		if depth > CustomerTuning.QUEUE_SHORT_STEPS and best_score < BY_SERVER * 2:
			break
		for way: Vector2i in ways:
			var next: Vector2i = at + way
			if parents.has(next) or not _enterable(room, next, indoors):
				continue
			parents[next] = at
			depths[next] = depth
			queue.append(next)
			if not _is_free(next, room.taken):
				continue
			var rank: int = _rank(room, next, way)
			var far: bool = depth > CustomerTuning.QUEUE_SHORT_STEPS
			# A clear place or one by a display is worth walking further for than to stand where a server or a
			# door needs the room.
			var score: int = rank + (2 if far else 0) if rank <= BY_DISPLAY else rank * 2 + (1 if far else 0)
			if score < best_score:
				best = next
				best_score = score
	var leg: Array[Vector2i] = []
	if best == Vector2i.MIN:
		return leg
	while best != from:
		leg.append(best)
		best = parents[best]
	leg.reverse()
	return leg


## A dead end counts like a place by a display: getting past it means walking back.
static func _rank(room: Room, corner: Vector2i, way: Vector2i) -> int:
	if room.doors.has(corner):
		return IN_DOORWAY if _in_doorway(room, corner) else BY_DOOR
	if _by_server(room, corner):
		return BY_SERVER
	if room.displays.has(corner) or not _leads_on(room, corner, way):
		return BY_DISPLAY
	return OPEN


static func _by_server(room: Room, corner: Vector2i) -> bool:
	for area: Rect2i in room.servers:
		if area.has_point(corner):
			return true
	return false


static func _in_doorway(room: Room, corner: Vector2i) -> bool:
	for edge: Vector3i in [Edges.west(corner), Edges.west(corner + Vector2i(0, -1)), Edges.north(corner),
			Edges.north(corner + Vector2i(-1, 0))]:
		if room.grid.get_edge(room.level, edge) == BuildGrid.EdgeKind.DOOR:
			return true
	return false


static func _enterable(room: Room, corner: Vector2i, indoors: bool) -> bool:
	room.seen = room.seen.expand(corner)
	return room.paths.is_walkable(room.grid.id, room.level, corner) and (not indoors or _floored(room, corner))


## Floor under all four cells around the corner.
static func _floored(room: Room, corner: Vector2i) -> bool:
	for y: int in range(-1, 1):
		for x: int in range(-1, 1):
			if room.grid.get_floor(room.level, corner + Vector2i(x, y)) == BuildGrid.FloorKind.NONE:
				return false
	return true


## Whether a line arriving this way can go on.
static func _leads_on(room: Room, at: Vector2i, way: Vector2i) -> bool:
	for next: Vector2i in [at + way, at + Vector2i(way.y, -way.x), at + Vector2i(-way.y, way.x)]:
		if room.paths.is_walkable(room.grid.id, room.level, next):
			return true
	return false


## Places keep two corners apart, so that people don't stand in each other.
static func _is_free(corner: Vector2i, taken: Dictionary[Vector2i, bool]) -> bool:
	for y: int in range(-1, 2):
		for x: int in range(-1, 2):
			if taken.has(corner + Vector2i(x, y)):
				return false
	return true
