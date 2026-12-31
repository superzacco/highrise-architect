class_name Edges
extends RefCounted
## All edge arithmetic. An edge is Vector3i(x, y, side), and each cell owns its north and west edge.

const NORTH := 0
const WEST := 1


static func north(cell: Vector2i) -> Vector3i:
	return Vector3i(cell.x, cell.y, NORTH)


static func west(cell: Vector2i) -> Vector3i:
	return Vector3i(cell.x, cell.y, WEST)


static func south(cell: Vector2i) -> Vector3i:
	return Vector3i(cell.x, cell.y + 1, NORTH)


static func east(cell: Vector2i) -> Vector3i:
	return Vector3i(cell.x + 1, cell.y, WEST)


static func is_valid(edge: Vector3i) -> bool:
	return edge.z == NORTH or edge.z == WEST


## The two cells an edge separates: the one that owns it first, then the one north or west of it.
static func cells(edge: Vector3i) -> Array[Vector2i]:
	var own := Vector2i(edge.x, edge.y)
	var other: Vector2i = own + (Vector2i(0, -1) if edge.z == NORTH else Vector2i(-1, 0))
	return [own, other]


## The edge between two cells that share a side.
static func between(a: Vector2i, b: Vector2i) -> Vector3i:
	if a.x == b.x:
		return north(Vector2i(a.x, maxi(a.y, b.y)))
	return west(Vector2i(maxi(a.x, b.x), a.y))


## The edges around the outside of a rectangle of cells.
static func border(area: Rect2i) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for x: int in range(area.position.x, area.end.x):
		result.append(north(Vector2i(x, area.position.y)))
		result.append(south(Vector2i(x, area.end.y - 1)))
	for y: int in range(area.position.y, area.end.y):
		result.append(west(Vector2i(area.position.x, y)))
		result.append(east(Vector2i(area.end.x - 1, y)))
	return result


## The edges between two cells that are both inside a rectangle.
static func inside(area: Rect2i) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if y > area.position.y:
				result.append(north(Vector2i(x, y)))
			if x > area.position.x:
				result.append(west(Vector2i(x, y)))
	return result


## Edges in a row from first: north edges toward +x, west edges toward +y.
static func run(first: Vector3i, length: int) -> Array[Vector3i]:
	var step: Vector3i = Vector3i(1, 0, 0) if first.z == NORTH else Vector3i(0, 1, 0)
	var result: Array[Vector3i] = []
	for i: int in length:
		result.append(first + step * i)
	return result


## A straight run of edges between two grid corners, snapped to the longer axis.
static func line(from_corner: Vector2i, to_corner: Vector2i) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	var delta: Vector2i = to_corner - from_corner
	if absi(delta.x) >= absi(delta.y):
		for x: int in range(mini(from_corner.x, to_corner.x), maxi(from_corner.x, to_corner.x)):
			result.append(north(Vector2i(x, from_corner.y)))
	else:
		for y: int in range(mini(from_corner.y, to_corner.y), maxi(from_corner.y, to_corner.y)):
			result.append(west(Vector2i(from_corner.x, y)))
	return result
