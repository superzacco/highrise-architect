class_name PlayerColliders
extends Node3D
## Invisible solid shapes for what is near the player: ground, walls, door frames and furniture.
## Bodies are pooled and reused. Furniture bodies carry their grid id and object id for the crosshair.

## Layers: walls and solid furniture block the player and the crosshair ray.
const LAYER_SOLID: int = 1
## Anything the crosshair can pick.
const LAYER_TARGET: int = 2

const LEVEL_HEIGHT: float = BuildGrid.LEVEL_HEIGHT

## Meters around the player that are solid.
@export var radius: float = 5.0
@export var wall_thickness: float = 0.1
@export var door_height: float = 2.2
@export var floor_thickness: float = 0.2
## Height of the standing body. Every level it reaches into gets collision, plus the one below.
@export var body_height: float = 1.8

## The ground plane is finite, so it is moved along once the player is this far from its middle.
const GROUND_FOLLOW: float = 100.0

var _world: World
var _bodies: Array[StaticBody3D] = []
var _used: int = 0
var _ground: StaticBody3D
## Per grid: the local square meter (x, y) and the lowest and highest level built.
var _built: Array[Vector4i] = []
var _watched: int = 0
var _dirty: bool = true


func _ready() -> void:
	_ground = StaticBody3D.new()
	_ground.collision_layer = LAYER_SOLID
	_ground.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var plane: WorldBoundaryShape3D = WorldBoundaryShape3D.new()
	plane.plane = Plane(Vector3.UP, 0.0)
	shape.shape = plane
	_ground.add_child(shape)
	add_child(_ground)


func setup(world: World) -> void:
	_world = world
	_watch_grids()
	_dirty = true


## Rebuilds only when the player is in another square meter or level, or a grid was added or changed.
func update_around(position_at: Vector3) -> void:
	_follow_ground(position_at)
	if _world != null and _world.grids.size() != _watched:
		_watch_grids()
		_dirty = true
	if _dirty or _keys_at(position_at) != _built:
		refresh(position_at)


func refresh(position_at: Vector3) -> void:
	_follow_ground(position_at)
	_built = _keys_at(position_at)
	_dirty = false
	_used = 0
	if _world != null:
		for i: int in _world.grids.size():
			_build_grid(_world.grids[i], _built[i])
	for i: int in range(_used, _bodies.size()):
		_bodies[i].collision_layer = 0
		(_bodies[i].get_child(0) as CollisionShape3D).disabled = true


func _watch_grids() -> void:
	for grid: BuildGrid in _world.grids:
		if not grid.changed.is_connected(_on_grid_changed):
			grid.changed.connect(_on_grid_changed)
	_watched = _world.grids.size()


func _on_grid_changed(_level: int, _area: Rect2i) -> void:
	_dirty = true


## World ground is always at y = 0.
func _follow_ground(position_at: Vector3) -> void:
	var flat: Vector3 = Vector3(position_at.x, 0.0, position_at.z)
	if flat.distance_to(_ground.position) > GROUND_FOLLOW:
		_ground.position = flat


func _keys_at(position_at: Vector3) -> Array[Vector4i]:
	var keys: Array[Vector4i] = []
	if _world == null:
		return keys
	for grid: BuildGrid in _world.grids:
		var local: Vector3 = grid.get_transform().affine_inverse() * position_at
		var lowest: int = maxi(floori(local.y / LEVEL_HEIGHT) - 1, 0)
		var highest: int = floori((local.y + body_height) / LEVEL_HEIGHT)
		keys.append(Vector4i(floori(local.x), floori(local.z), lowest, highest))
	return keys


func _build_grid(grid: BuildGrid, key: Vector4i) -> void:
	var to_world: Transform3D = grid.get_transform()
	var centre: Vector2i = BuildGrid.cell_at(Vector2(key.x + 0.5, key.y + 0.5))
	var reach: int = ceili(radius / BuildGrid.CELL)
	var low: Vector2i = centre - Vector2i(reach, reach)
	var high: Vector2i = centre + Vector2i(reach, reach)
	for level: int in range(key.z, key.w + 1):
		_build_walls(grid, to_world, level, low, high)
		# A floor lying on the world ground needs no slab, and its edges would only be seams.
		if grid.origin.y + level * LEVEL_HEIGHT > 0.01:
			_build_floors(grid, to_world, level, low, high)
		_build_objects(grid, to_world, level, low, high)


## Side 0 edges run along X, side 1 along Z. Straight runs become one box, so there are no seams.
func _build_walls(grid: BuildGrid, to_world: Transform3D, level: int, low: Vector2i, high: Vector2i) -> void:
	for side: int in 2:
		var line_low: int = maxi(low.y if side == 0 else low.x, 0)
		var line_high: int = mini(high.y if side == 0 else high.x, grid.size.y if side == 0 else grid.size.x)
		var along_low: int = maxi(low.x if side == 0 else low.y, 0)
		var along_high: int = mini(high.x if side == 0 else high.y, (grid.size.x if side == 0 else grid.size.y) - 1)
		for line: int in range(line_low, line_high + 1):
			var start: int = along_low
			# Bottom and top of the current run; equal when there is nothing solid.
			var span: Vector2 = Vector2.ZERO
			for along: int in range(along_low, along_high + 2):
				var next: Vector2 = Vector2.ZERO
				if along <= along_high:
					var edge: Vector3i = Vector3i(along, line, 0) if side == 0 else Vector3i(line, along, 1)
					next = _solid_span(grid, level, edge)
				if next != span:
					if span.y > span.x:
						_add_wall(to_world, level, side, line, start, along, span.x, span.y)
					span = next
					start = along


## The heights an edge blocks: a doorway only above the door, a half wall only below its top.
func _solid_span(grid: BuildGrid, level: int, edge: Vector3i) -> Vector2:
	var kind: BuildGrid.EdgeKind = grid.get_edge(level, edge)
	if kind == BuildGrid.EdgeKind.NONE:
		return Vector2.ZERO
	var def: StructureDef = _world.structures.get(grid.get_wall_id(level, edge))
	var top: float = def.height if def != null and def.height > 0.0 else LEVEL_HEIGHT
	var bottom: float = door_height if kind == BuildGrid.EdgeKind.DOOR else 0.0
	return Vector2(bottom, top) if top > bottom else Vector2.ZERO


## Floored cells are joined into as few slabs as possible: runs along X, then equal runs along Z.
func _build_floors(grid: BuildGrid, to_world: Transform3D, level: int, low: Vector2i, high: Vector2i) -> void:
	var first: Vector2i = low.max(Vector2i.ZERO)
	var last: Vector2i = high.min(grid.size - Vector2i.ONE)
	# Slabs still growing, keyed by (start x, end x), holding the row they started on.
	var open: Dictionary[Vector2i, int] = {}
	for z: int in range(first.y, last.y + 2):
		var runs: Dictionary[Vector2i, int] = {}
		var start: int = -1
		for x: int in range(first.x, last.x + 2):
			var floored: bool = x <= last.x and z <= last.y \
					and grid.get_floor(level, Vector2i(x, z)) != BuildGrid.FloorKind.NONE
			if floored and start < 0:
				start = x
			elif not floored and start >= 0:
				var run: Vector2i = Vector2i(start, x)
				runs[run] = open.get(run, z)
				start = -1
		for run: Vector2i in open:
			if not runs.has(run):
				var slab: Rect2 = BuildGrid.rect_of(Rect2i(run.x, open[run], run.y - run.x, z - open[run]))
				var size: Vector3 = Vector3(slab.size.x, floor_thickness, slab.size.y)
				var centre_at: Vector3 = Vector3(slab.get_center().x,
						level * LEVEL_HEIGHT - floor_thickness * 0.5, slab.get_center().y)
				_take(to_world * Transform3D(Basis.IDENTITY, centre_at), size, LAYER_SOLID)
		open = runs


func _build_objects(grid: BuildGrid, to_world: Transform3D, level: int, low: Vector2i, high: Vector2i) -> void:
	var area: Rect2i = Rect2i(low, high - low + Vector2i.ONE)
	for object: PlacedObject in grid.get_objects_in(level, area):
		var def: ObjectDef = _world.defs.get(object.def_id)
		# Paint on the floor is walked over and looked past.
		if def == null or (not def.blocks_walking and def.height < 0.1):
			continue
		var footprint: Rect2 = BuildGrid.rect_of(object.footprint())
		var size: Vector3 = Vector3(footprint.size.x, def.height, footprint.size.y)
		var centre_at: Vector3 = Vector3(footprint.get_center().x, level * LEVEL_HEIGHT + def.height * 0.5,
				footprint.get_center().y)
		var layer: int = LAYER_TARGET
		if def.blocks_walking:
			layer |= LAYER_SOLID
		var body: StaticBody3D = _take(to_world * Transform3D(Basis.IDENTITY, centre_at), size, layer)
		body.set_meta(&"grid_id", object.grid_id)
		body.set_meta(&"object_id", object.id)


func _add_wall(to_world: Transform3D, level: int, side: int, line: int, start: int, end: int,
		bottom: float, top: float) -> void:
	var length: float = (end - start) * BuildGrid.CELL
	var middle: float = (start + end) * 0.5 * BuildGrid.CELL
	var across: float = line * BuildGrid.CELL
	var height: float = top - bottom
	var y: float = level * LEVEL_HEIGHT + bottom + height * 0.5
	var size: Vector3 = Vector3(length, height, wall_thickness)
	var centre_at: Vector3 = Vector3(middle, y, across)
	if side == 1:
		size = Vector3(wall_thickness, height, length)
		centre_at = Vector3(across, y, middle)
	_take(to_world * Transform3D(Basis.IDENTITY, centre_at), size, LAYER_SOLID)


func _take(at: Transform3D, size: Vector3, layer: int) -> StaticBody3D:
	if _used == _bodies.size():
		var created: StaticBody3D = StaticBody3D.new()
		created.collision_mask = 0
		var created_shape: CollisionShape3D = CollisionShape3D.new()
		created_shape.shape = BoxShape3D.new()
		created.add_child(created_shape)
		add_child(created)
		_bodies.append(created)
	var body: StaticBody3D = _bodies[_used]
	_used += 1
	var shape: CollisionShape3D = body.get_child(0) as CollisionShape3D
	(shape.shape as BoxShape3D).size = size
	shape.disabled = false
	body.global_transform = at
	body.collision_layer = layer
	body.remove_meta(&"grid_id")
	body.remove_meta(&"object_id")
	return body
