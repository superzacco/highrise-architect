class_name BuildGrid
extends RefCounted
## A grid of cells and edges on any number of levels, stored in chunks so empty space costs nothing.
## Read it freely. Only Builder and World call the write_ methods.

## Sent for every level a change touched, before the first `changed`. Only for data derived inside the
## sim (Paths), so that it is up to date whoever asks it from a `changed` listener.
signal changed_first(level: int, area: Rect2i)
signal changed(level: int, area: Rect2i)

enum EdgeKind { NONE, WALL, DOOR, WINDOW }
enum FloorKind { NONE, BASIC }

const CHUNK := 16
const LEVEL_HEIGHT := 3.0


class Chunk:
	extends RefCounted
	var floors := PackedByteArray()
	var floor_ticks := PackedInt32Array()
	var edges := PackedByteArray()
	var wall_ticks := PackedInt32Array()
	var opening_ticks := PackedInt32Array()
	## Object id per cell, 0 for none.
	var objects := PackedInt32Array()

	func _init() -> void:
		floors.resize(CHUNK * CHUNK)
		floor_ticks.resize(CHUNK * CHUNK)
		edges.resize(CHUNK * CHUNK * 2)
		wall_ticks.resize(CHUNK * CHUNK * 2)
		opening_ticks.resize(CHUNK * CHUNK * 2)
		objects.resize(CHUNK * CHUNK)


var id: int = 0
var origin: Vector3 = Vector3.ZERO
## Radians around the vertical axis.
var yaw: float = 0.0
var size: Vector2i
## Land the player owns, as rectangles of cells. It applies to every level.
var owned: Array[Rect2i] = []

var _chunks: Dictionary[Vector3i, Chunk] = {}
var _objects: Dictionary[int, PlacedObject] = {}


func _init(grid_id: int, cell_size: Vector2i, grid_origin: Vector3 = Vector3.ZERO, grid_yaw: float = 0.0) -> void:
	id = grid_id
	size = cell_size
	origin = grid_origin
	yaw = grid_yaw


func get_transform() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), origin)


func is_owned(cell: Vector2i) -> bool:
	for lot: Rect2i in owned:
		if lot.has_point(cell):
			return true
	return false


func get_edge(level: int, edge: Vector3i) -> EdgeKind:
	if not Edges.is_valid(edge):
		return EdgeKind.NONE
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _find(level, cell)
	if chunk == null:
		return EdgeKind.NONE
	return chunk.edges[_index(cell) * 2 + edge.z] as EdgeKind


func get_floor(level: int, cell: Vector2i) -> FloorKind:
	var chunk: Chunk = _find(level, cell)
	if chunk == null:
		return FloorKind.NONE
	return chunk.floors[_index(cell)] as FloorKind


func get_object_at(level: int, cell: Vector2i) -> int:
	var chunk: Chunk = _find(level, cell)
	if chunk == null:
		return -1
	var found: int = chunk.objects[_index(cell)]
	return found if found > 0 else -1


func get_object(object_id: int) -> PlacedObject:
	return _objects.get(object_id)


## Objects whose footprint touches the area, in id order. The cost depends on the area's size, not
## on how many objects the grid holds.
func get_objects_in(level: int, area: Rect2i) -> Array[PlacedObject]:
	var result: Array[PlacedObject] = []
	if area.size.x <= 0 or area.size.y <= 0:
		return result
	var found: Dictionary[int, bool] = {}
	var first: Vector3i = _key(level, area.position)
	var last: Vector3i = _key(level, area.end - Vector2i.ONE)
	for chunk_y: int in range(first.y, last.y + 1):
		for chunk_x: int in range(first.x, last.x + 1):
			var chunk: Chunk = _chunks.get(Vector3i(chunk_x, chunk_y, level))
			if chunk == null:
				continue
			var part: Rect2i = area.intersection(Rect2i(chunk_x * CHUNK, chunk_y * CHUNK, CHUNK, CHUNK))
			for y: int in range(part.position.y, part.end.y):
				for x: int in range(part.position.x, part.end.x):
					var object_id: int = chunk.objects[_index(Vector2i(x, y))]
					if object_id > 0:
						found[object_id] = true
	var ids: Array[int] = []
	ids.assign(found.keys())
	ids.sort()
	for object_id: int in ids:
		result.append(_objects[object_id])
	return result


func floor_tick(level: int, cell: Vector2i) -> int:
	var chunk: Chunk = _find(level, cell)
	return 0 if chunk == null else chunk.floor_ticks[_index(cell)]


func wall_tick(level: int, edge: Vector3i) -> int:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _find(level, cell)
	return 0 if chunk == null else chunk.wall_ticks[_index(cell) * 2 + edge.z]


func opening_tick(level: int, edge: Vector3i) -> int:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _find(level, cell)
	return 0 if chunk == null else chunk.opening_ticks[_index(cell) * 2 + edge.z]


func write_floor(level: int, cell: Vector2i, kind: FloorKind, tick: int) -> void:
	var chunk: Chunk = _make(level, cell)
	chunk.floors[_index(cell)] = kind
	chunk.floor_ticks[_index(cell)] = tick


## Writes a new wall or removes one (NONE). Any opening there goes with it.
func write_wall(level: int, edge: Vector3i, kind: EdgeKind, tick: int) -> void:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _make(level, cell)
	var at: int = _index(cell) * 2 + edge.z
	chunk.edges[at] = kind
	chunk.wall_ticks[at] = tick
	chunk.opening_ticks[at] = tick


## Turns an existing wall into a door or window, keeping the wall's own age.
func write_opening(level: int, edge: Vector3i, kind: EdgeKind, tick: int) -> void:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _make(level, cell)
	var at: int = _index(cell) * 2 + edge.z
	chunk.edges[at] = kind
	chunk.opening_ticks[at] = tick


func write_object(object: PlacedObject) -> void:
	_objects[object.id] = object
	_mark(object, object.id)


func erase_object(object: PlacedObject) -> void:
	_mark(object, 0)
	_objects.erase(object.id)


func _mark(object: PlacedObject, value: int) -> void:
	var rect: Rect2i = object.footprint()
	for y: int in range(rect.position.y, rect.end.y):
		for x: int in range(rect.position.x, rect.end.x):
			var cell := Vector2i(x, y)
			_make(object.level, cell).objects[_index(cell)] = value


func _key(level: int, cell: Vector2i) -> Vector3i:
	@warning_ignore("integer_division")
	return Vector3i((cell.x - posmod(cell.x, CHUNK)) / CHUNK, (cell.y - posmod(cell.y, CHUNK)) / CHUNK, level)


func _index(cell: Vector2i) -> int:
	return posmod(cell.y, CHUNK) * CHUNK + posmod(cell.x, CHUNK)


func _find(level: int, cell: Vector2i) -> Chunk:
	return _chunks.get(_key(level, cell))


func _make(level: int, cell: Vector2i) -> Chunk:
	var key: Vector3i = _key(level, cell)
	var chunk: Chunk = _chunks.get(key)
	if chunk == null:
		chunk = Chunk.new()
		_chunks[key] = chunk
	return chunk
