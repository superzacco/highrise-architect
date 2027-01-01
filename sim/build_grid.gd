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
## Meters per cell. Everything that turns cells into meters or back goes through this.
const CELL := 0.5
const LEVEL_HEIGHT := 2.75


class Chunk:
	extends RefCounted
	var floors := PackedByteArray()
	var floor_ticks := PackedInt32Array()
	## Type of each floor, wall and opening: 0 for none, else one more than its place in the type list.
	var floor_types := PackedByteArray()
	var wall_types := PackedByteArray()
	var opening_types := PackedByteArray()
	## How many edges each edge of an opening is from its first one.
	var opening_offsets := PackedByteArray()
	var edges := PackedByteArray()
	var wall_ticks := PackedInt32Array()
	var opening_ticks := PackedInt32Array()
	## Object id per cell, 0 for none.
	var objects := PackedInt32Array()

	func _init() -> void:
		floors.resize(CHUNK * CHUNK)
		floor_ticks.resize(CHUNK * CHUNK)
		edges.resize(CHUNK * CHUNK * 2)
		floor_types.resize(CHUNK * CHUNK)
		wall_types.resize(CHUNK * CHUNK * 2)
		opening_types.resize(CHUNK * CHUNK * 2)
		opening_offsets.resize(CHUNK * CHUNK * 2)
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
var _types: Array[StructureDef] = []
var _codes: Dictionary[StringName, int] = {}


func _init(grid_id: int, cell_size: Vector2i, grid_origin: Vector3 = Vector3.ZERO, grid_yaw: float = 0.0,
		structure_defs: Array[StructureDef] = []) -> void:
	_types = structure_defs if not structure_defs.is_empty() else StructureDef.load_all()
	assert(_types.size() < 256, "types are stored in a byte")
	for i: int in _types.size():
		_codes[_types[i].id] = i + 1
	id = grid_id
	size = cell_size
	origin = grid_origin
	yaw = grid_yaw


## The cell a point in grid space (meters) lies in.
static func cell_at(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


static func cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL


## The corner of a cell with the lowest x and y, in meters.
static func corner(cell: Vector2i) -> Vector2:
	return Vector2(cell) * CELL


## The area a rectangle of cells covers, in meters.
static func rect_of(cells: Rect2i) -> Rect2:
	return Rect2(corner(cells.position), Vector2(cells.size) * CELL)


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


## The wall's type, also under a door or window. &"" if there is no wall.
func get_wall_id(level: int, edge: Vector3i) -> StringName:
	if not Edges.is_valid(edge):
		return &""
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _find(level, cell)
	return &"" if chunk == null else _id_of(chunk.wall_types[_index(cell) * 2 + edge.z])


func get_floor_id(level: int, cell: Vector2i) -> StringName:
	var chunk: Chunk = _find(level, cell)
	return &"" if chunk == null else _id_of(chunk.floor_types[_index(cell)])


## The door or window covering this edge, or null.
func get_opening(level: int, edge: Vector3i) -> GridOpening:
	var def: StructureDef = _opening_def(level, edge)
	if def == null:
		return null
	var back: int = opening_offset(level, edge)
	var opening := GridOpening.new()
	opening.def_id = def.id
	opening.width = def.width
	opening.first = edge - (Vector3i(back, 0, 0) if edge.z == Edges.NORTH else Vector3i(0, back, 0))
	return opening


## How far this edge is from the first edge of its opening. Above 0, the corner the edge starts at
## lies inside a wide opening.
func opening_offset(level: int, edge: Vector3i) -> int:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _find(level, cell)
	return 0 if chunk == null else chunk.opening_offsets[_index(cell) * 2 + edge.z]


func is_staff_only(level: int, edge: Vector3i) -> bool:
	var def: StructureDef = _opening_def(level, edge)
	return def != null and def.staff_only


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


## NONE removes the floor. Without a type it is the default one.
func write_floor(level: int, cell: Vector2i, kind: FloorKind, tick: int, def_id: StringName = &"") -> void:
	var chunk: Chunk = _make(level, cell)
	var at: int = _index(cell)
	chunk.floors[at] = kind
	chunk.floor_types[at] = 0 if kind == FloorKind.NONE else _code(def_id, StructureDef.DEFAULT_FLOOR)
	chunk.floor_ticks[at] = tick


## Writes a new wall or removes one (NONE). Any opening there goes with it.
func write_wall(level: int, edge: Vector3i, kind: EdgeKind, tick: int, def_id: StringName = &"") -> void:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _make(level, cell)
	var at: int = _index(cell) * 2 + edge.z
	chunk.edges[at] = kind
	chunk.wall_types[at] = 0 if kind == EdgeKind.NONE else _code(def_id, StructureDef.DEFAULT_WALL)
	chunk.opening_types[at] = 0
	chunk.opening_offsets[at] = 0
	chunk.wall_ticks[at] = tick
	chunk.opening_ticks[at] = tick


## Changes the type of an existing wall, leaving any opening in it.
func write_wall_type(level: int, edge: Vector3i, def_id: StringName, tick: int) -> void:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _make(level, cell)
	var at: int = _index(cell) * 2 + edge.z
	chunk.wall_types[at] = _code(def_id, StructureDef.DEFAULT_WALL)
	chunk.wall_ticks[at] = tick


## Turns one edge of an existing wall into part of a door or window, or back into plain wall (WALL),
## keeping the wall's own age. offset counts edges from the opening's first one.
func write_opening(level: int, edge: Vector3i, kind: EdgeKind, tick: int, def_id: StringName = &"",
		offset: int = 0) -> void:
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _make(level, cell)
	var at: int = _index(cell) * 2 + edge.z
	chunk.edges[at] = kind
	var code: int = 0
	if kind == EdgeKind.DOOR:
		code = _code(def_id, &"door")
	elif kind == EdgeKind.WINDOW:
		code = _code(def_id, &"window")
	chunk.opening_types[at] = code
	chunk.opening_offsets[at] = offset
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


func _id_of(code: int) -> StringName:
	return &"" if code == 0 else _types[code - 1].id


func _code(def_id: StringName, fallback: StringName) -> int:
	var wanted: StringName = fallback if def_id == &"" else def_id
	assert(_codes.has(wanted), "unknown structure type")
	return _codes.get(wanted, 0)


func _opening_def(level: int, edge: Vector3i) -> StructureDef:
	if not Edges.is_valid(edge):
		return null
	var cell := Vector2i(edge.x, edge.y)
	var chunk: Chunk = _find(level, cell)
	if chunk == null:
		return null
	var code: int = chunk.opening_types[_index(cell) * 2 + edge.z]
	return null if code == 0 else _types[code - 1]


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
